#!/usr/bin/env python3
"""The single writer for governed facts (Story 1.29, ADR 0018).

Each function validates its input, writes the one source line (frontmatter, a Releases-table row
or the .governance stamp), brings the document's header line (and an ADR's README row) in line,
then regenerates the status views and the dashboard. It returns a one-line summary. Re-running
with the same values changes nothing. Nothing here commits or pushes.

Used by the `govern.py set-*` commands and by dashboard_server.py.
Standard library only.
"""
from __future__ import annotations

import argparse
import contextlib
import datetime
import io
import json
import re
import shlex
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit
from pathlib import Path

import generate_status_dashboard as gsd
import governance_stamp
import reconcile_docs as rd
from document_identity import DocumentIdentity, DocumentKind

# `completed` is reachable only through verify_story (Story 1.39), so it is not an assignable STATUS.
STORY_STATUSES = ("planned", "in_progress", "in_review")
VERIFY_OUTCOMES = ("pass", "revise")
EPIC_OVERRIDES = ("archived", "living")
SPEC_STATUSES = ("draft", "living", "accepted", "superseded")
ADR_STATUSES = ("proposed", "accepted", "rejected", "superseded")
IDEA_STATUSES = ("draft", "exploring", "graduated", "parked", "discarded")
HORIZON_VALUES = gsd.HORIZONS
_RELEASE_ID = re.compile(r"^R\d+$")
_EVIDENCE_HEADING = "## 6. Delivery & Evidence"
_VERIFICATION_HEADING = gsd.VERIFICATION_HEADING


class EditError(Exception):
    """A refused edit. The message is shown to the person or agent verbatim."""


# ---------------------------------------------------------------------------
# File helpers
# ---------------------------------------------------------------------------
def _write_if_changed(path: Path, new: str) -> bool:
    old = path.read_text(encoding="utf-8")
    if new == old:
        return False
    path.write_text(new, encoding="utf-8")
    return True


def _frontmatter_bounds(text: str) -> tuple[int, int]:
    if not text.startswith("---\n"):
        raise EditError("document has no frontmatter")
    return 4, text.index("\n---", 4)


def _set_scalar(text: str, key: str, value: str) -> str:
    """Set a frontmatter scalar, keeping the line's quoting style and any trailing comment.
    A key the file lacks is appended, quoted when the file's `id:` is."""
    start, end = _frontmatter_bounds(text)
    fm = text[start:end]
    m = re.search(rf"^{re.escape(key)}:[ \t]*(?P<val>\"[^\"\n]*\"|'[^'\n]*'|[^#\n]*?)(?P<tail>[ \t]+#.*)?[ \t]*$", fm, re.M)
    if m:
        quoted = m.group("val")[:1] in ("\"", "'")
        new_line = f"{key}: " + (f'"{value}"' if quoted or value == "" else value) + (m.group("tail") or "")
        fm = fm[: m.start()] + new_line + fm[m.end():]
    else:
        id_m = re.search(r"^id:[ \t]*(.)", fm, re.M)
        quoted = bool(id_m) and id_m.group(1) in ("\"", "'")
        fm += "\n" + f"{key}: " + (f'"{value}"' if quoted or value == "" else value)
    return text[:start] + fm + text[end:]


def _get_scalar(text: str, key: str) -> str:
    start, end = _frontmatter_bounds(text)
    m = re.search(rf"^{re.escape(key)}:[ \t]*(.*?)[ \t]*(?:[ \t]+#.*)?$", text[start:end], re.M)
    return m.group(1).strip("\"'").strip() if m else ""


def _sync_header(text: str, pill: str) -> str:
    """Rewrite the `> **Status:** ...` header line, keeping its trailing markdown line break."""
    def swap(m: re.Match) -> str:
        return f"> **Status:** {pill}" + m.group("tail")

    new, n = re.subn(r"^>\s*\*\*Status:?\*\*:?[ \t]*[^\n]*?(?P<tail>[ \t]*)$", swap, text, count=1, flags=re.M)
    return new if n else text


def _reconcile_epic_plan(plan: Path) -> bool:
    """Bring an Epic plan in line with its Stories (derived status, counts, Story table), as
    `./govern.py sync-docs --epic n` would."""
    new, changed = rd.reconcile_epic(plan, sorted((plan.parent / "stories").glob("STORY-*.md")))
    if changed:
        plan.write_text(new, encoding="utf-8")
    return changed


def _find_one(pattern_dir: Path, glob: str, what: str) -> Path:
    hits = sorted(pattern_dir.glob(glob)) if pattern_dir.exists() else []
    if not hits:
        raise EditError(f"{what} not found")
    return hits[0]


def _epic_plan(epic_id: str) -> Path:
    try:
        requested = DocumentIdentity.parse(str(epic_id))
    except ValueError:
        raise EditError(f"Invalid Epic id '{epic_id}'")
    if requested.kind is not DocumentKind.EPIC:
        raise EditError(f"Invalid Epic id '{epic_id}'")
    hits = []
    for d in sorted(gsd.ROADMAP_DIR.glob("epic-*-*")):
        plans = sorted(d.glob("EPIC-*.md"))
        if plans:
            try:
                candidate = DocumentIdentity.parse(plans[0].name)
            except ValueError:
                continue
            if candidate.kind is not DocumentKind.EPIC or candidate.sequence != requested.sequence:
                continue
            if requested.workspace_id and candidate.workspace_id not in {None, requested.workspace_id}:
                continue
            hits.append((plans[0], candidate.workspace_id))
    if requested.workspace_id:
        exact = [item for item in hits if item[1] == requested.workspace_id]
        if exact:
            hits = exact
    if len(hits) > 1:
        raise EditError(f"Epic '{epic_id}' is ambiguous; use EPIC-<workspace>-<number>")
    if hits:
        return hits[0][0]
    raise EditError(f"Epic {epic_id} not found")


def _epic_data(epic_id: str) -> dict:
    plan = _epic_plan(epic_id)
    for ep in gsd.parse_roadmap_documents():
        if ep["path"] == plan.relative_to(gsd.REPO_ROOT).as_posix():
            return ep
    raise EditError(f"Epic {epic_id} not found")


def _check_choice(value: str, allowed, what: str) -> str:
    if value not in allowed:
        raise EditError(f"{what} must be one of: {', '.join(allowed)} (got '{value}')")
    return value


def _check_text(value: str, what: str, allow_empty: bool = False) -> str:
    value = (value or "").strip()
    if not value and not allow_empty:
        raise EditError(f"{what} must not be empty")
    if any(c in value for c in "|\n\r"):
        raise EditError(f"{what} must not contain '|' or line breaks")
    return value


# ---------------------------------------------------------------------------
# Regeneration
# ---------------------------------------------------------------------------
def rebuild() -> None:
    """Regenerate every view derived from the documents, then the dashboard HTML (quietly: the
    caller prints a single summary line)."""
    with contextlib.redirect_stdout(io.StringIO()):
        _rebuild()


def _rebuild() -> None:
    design_specs = gsd.parse_design_specs()
    adrs = gsd.parse_adr_documents()
    prds = gsd.parse_product_documents()
    ideas = gsd.parse_idea_documents()
    gsd.link_design_spec_prds(design_specs, prds)
    epics = gsd.parse_roadmap_documents(design_specs, adrs, prds)
    gsd.resolve_related_docs(epics, prds, design_specs, adrs, ideas)
    gsd.sync_status_md(epics)
    gsd.sync_derived_views(epics)
    gsd.sync_roadmap_md(epics)
    html = gsd.generate(epics, prds, design_specs, adrs, gsd.parse_templates(), ideas_data=ideas)
    gsd.OUTPUT_HTML.write_text(html, encoding="utf-8")


def _done(changed: bool, summary: str, regenerate: bool = True) -> str:
    if changed and regenerate:
        rebuild()
    return summary if changed else f"{summary} (no change)"


# ---------------------------------------------------------------------------
# Story status
# ---------------------------------------------------------------------------
def _evidence_section(text: str) -> str | None:
    m = re.search(rf"^{re.escape(_EVIDENCE_HEADING)}", text, re.M)  # a line, not an inline mention
    return text[m.end():] if m else None


def _has_evidence(text: str) -> bool:
    section = _evidence_section(text)
    if section is None:
        return False
    m = re.search(r"^- \*\*What shipped\*\*:[ \t]*(.+)$", section, re.M)
    return bool(m) and not m.group(1).strip().startswith("[")


def _has_plan_vs_actual(text: str) -> bool:
    section = _evidence_section(text)
    if section is None:
        return False
    m = re.search(r"^- \*\*Test plan vs actual\*\*:[ \t]*(.+)$", section, re.M)
    return bool(m) and not m.group(1).strip().startswith("[")


def _story_path(story: str) -> tuple[Path, re.Match]:
    try:
        requested = DocumentIdentity.parse(story or "")
    except ValueError:
        raise EditError(f"Story must look like 31.2 or a Story ID, got '{story}'") from None
    if requested.kind is not DocumentKind.STORY:
        raise EditError(f"Expected a Story ID, got '{story}'")
    matches = []
    for d in sorted(gsd.ROADMAP_DIR.glob("epic-*-*")):
        if not d.is_dir():
            continue
        for path in sorted((d / "stories").glob("STORY-*.md")):
            try:
                candidate = DocumentIdentity.parse(path.stem)
            except ValueError:
                continue
            if not candidate.same_shared_number(requested):
                continue
            if requested.effective_workspace_id and candidate.effective_workspace_id != requested.effective_workspace_id:
                continue
            file_match = re.fullmatch(
                rf"STORY-(?:[0-9a-f]{{6}}-)?0*{requested.parent.sequence}\.0*{requested.sequence}-.+",
                path.stem, re.I,
            )
            if file_match:
                matches.append((path, file_match))
    if len(matches) > 1:
        raise EditError(f"Story reference '{story}' is ambiguous; use a workspace-qualified Story ID")
    if matches:
        return matches[0]
    raise EditError(f"Story {story} not found")


def _set_status(path: Path, m: re.Match, story: str, status: str, text: str, note: str = "") -> str:
    new = _sync_header(_set_scalar(text, "status", status), rd.STATUS_PILLS[status])
    changed = _write_if_changed(path, new)
    reconciled, story_changed = rd.reconcile_story(path, rd.load_epic_metadata_lookup())
    if story_changed:
        path.write_text(reconciled, encoding="utf-8")
        changed = True
    plans = sorted((path.parent.parent).glob("EPIC-*.md"))
    if plans:
        changed = _reconcile_epic_plan(plans[0]) or changed
    return _done(changed, f"Story {story}: status {status}{note}")


def set_story_status(story: str, status: str) -> str:
    path, m = _story_path(story)
    if status == "completed":
        raise EditError(
            f"Story {story} cannot be set to completed directly. Operator verification moves it to Close-out; "
            f"integrated checks and separate merge authorization are required via './govern.py complete-story'."
        )
    _check_choice(status, STORY_STATUSES, "STATUS")
    text = path.read_text(encoding="utf-8")
    if status == "in_review":
        if not _has_evidence(text):
            raise EditError(
                f"Story {story} cannot go to in_review without a '{_EVIDENCE_HEADING}' section whose "
                "'What shipped' line is filled in (ADR 0016). Write it, then set the status."
            )
        if not _has_plan_vs_actual(text):
            raise EditError(
                f"Story {story} cannot go to in_review without a 'Test plan vs actual' line in '{_EVIDENCE_HEADING}' (Story 1.42). "
                f"Re-check '{_VERIFICATION_HEADING}' against what shipped, correct every step that changed, then list each "
                "changed step and why on that line, or write \"No changes\"."
            )
        if not gsd.has_verification_steps(text):
            raise EditError(
                f"Story {story} cannot go to in_review without concrete steps in '{_VERIFICATION_HEADING}': "
                "at least one step with an Action and an Expected Outcome that are not template placeholders."
            )
    return _set_status(path, m, story, status, text)


def verify_story(story: str, by: str, outcome: str = "pass") -> str:
    """Operator verification enters Close-out; requesting changes returns the Story to work."""
    path, m = _story_path(story)
    by = _check_text(by, "BY")
    outcome = _check_choice(outcome or "pass", VERIFY_OUTCOMES, "OUTCOME")
    text = path.read_text(encoding="utf-8")
    current = (re.search(r"^status:[ \t]*[\"']?([a-z_]+)", text, re.M) or [None, ""])[1]
    if current != "in_review":
        raise EditError(f"Story {story} is {current or 'unknown'}, not in_review: only a Story an agent has put in review can be verified.")
    if not gsd.has_verification_steps(text):
        raise EditError(f"Story {story} has no concrete steps in '{_VERIFICATION_HEADING}', so there is nothing to verify against.")
    if not _has_evidence(text):
        raise EditError(f"Story {story} has no filled '{_EVIDENCE_HEADING}' section.")
    label, new_status = ("Pass", "closing") if outcome == "pass" else ("Needs Revision", "in_progress")
    today = datetime.date.today().isoformat()
    section = gsd.verification_section(text)
    signed = section
    for key, value in (("Human Verification Verified By", by), ("Verification Date", today), ("Outcome", label)):
        signed = re.sub(rf"^- \[[ x]\] \*\*{key}\*\*:.*$", lambda _m, k=key, v=value: f"- [x] **{k}**: `{v}`" if k != "Outcome" else f"- [x] **{k}**: {v}", signed, count=1, flags=re.M)
    if signed == section:
        raise EditError(f"Story {story}: '{_VERIFICATION_HEADING}' has no Operator Sign-Off block to fill in.")
    reviewed = subprocess.run(["git", "rev-parse", "HEAD"], cwd=gsd.REPO_ROOT, text=True, capture_output=True)
    revision = reviewed.stdout.strip() if reviewed.returncode == 0 else "unavailable"
    evidence = _evidence_section(text)
    if evidence is not None:
        evidence = re.sub(r"(?m)^- \*\*Reviewed (?:revision|content digest)\*\*:.*\n?", "", evidence)
        text = text.replace(_evidence_section(text), evidence + f"\n- **Reviewed revision**: `{revision}`\n", 1)
    text = text.replace(section, signed, 1)
    return _set_status(path, m, story, new_status, text, f" (verified by {by}: {label})")


def complete_story(story: str, integration_commit: str, checks: str, merge_authorized_by: str,
                   integration_mode: str = "ancestry", integration_evidence: str = "") -> str:
    """Complete a verified Story only when the integration commit is on its effective target."""
    path, m = _story_path(story)
    text = path.read_text(encoding="utf-8")
    current = _get_scalar(text, "status")
    if current != "closing":
        raise EditError(f"Story {story} must be in Close-out before completion (current status: {current or 'unknown'}).")
    target, target_source = gsd.resolve_target_branch({
        "target_branch": _get_scalar(text, "target_branch"),
        "release": _get_scalar(text, "release"),
    })
    if not target:
        raise EditError(
            f"Story {story} has no effective integration target; configure a Story override, "
            "its assigned Release target, or the project default before completion."
        )
    checks = _check_text(checks, "CHECKS")
    check_argv = shlex.split(checks)
    if not check_argv:
        raise EditError("At least one integrated check command is required.")
    merge_authorized_by = _check_text(merge_authorized_by, "MERGE AUTHORIZED BY")
    integration_mode = _check_choice(integration_mode or "ancestry", ("ancestry", "squash", "rebase"), "INTEGRATION MODE")
    if not re.fullmatch(r"[0-9a-fA-F]{7,40}", integration_commit or ""):
        raise EditError("Integration commit must be a full or abbreviated hexadecimal Git commit id.")
    root = gsd.REPO_ROOT
    def git(*args: str) -> str:
        p = subprocess.run(["git", *args], cwd=root, text=True, capture_output=True)
        if p.returncode:
            raise EditError(p.stderr.strip() or "Git could not verify integration evidence.")
        return p.stdout.strip()
    try:
        commit = git("rev-parse", "--verify", f"{integration_commit}^{{commit}}")
        try:
            target_ref = git("rev-parse", "--verify", f"refs/heads/{target}")
        except EditError:
            target_ref = git("rev-parse", "--verify", f"refs/remotes/{target}")
        git("merge-base", "--is-ancestor", commit, target_ref)
        reviewed = re.search(r"^- \*\*Reviewed revision\*\*: `([^`]+)`", _evidence_section(text) or "", re.M)
        if not reviewed or reviewed.group(1) == "unavailable":
            raise EditError("Story has no usable reviewed revision; re-record verification from a Git checkout.")
        if integration_mode == "ancestry":
            git("merge-base", "--is-ancestor", reviewed.group(1), commit)
        elif not _check_text(integration_evidence, "INTEGRATION EVIDENCE"):
            raise EditError("Squash and rebase completion require explicit integration evidence describing how the reviewed revision maps to the target commit.")
        with tempfile.TemporaryDirectory(prefix="governance-closeout-") as temp:
            checkout = Path(temp) / "integrated"
            added = subprocess.run(["git", "worktree", "add", "--detach", str(checkout), commit], cwd=root,
                                   text=True, capture_output=True)
            if added.returncode:
                raise EditError(f"Could not prepare an isolated checkout of the integration commit: {added.stderr.strip()}")
            try:
                result = subprocess.run(check_argv, cwd=checkout, text=True, capture_output=True)
            finally:
                subprocess.run(["git", "worktree", "remove", "--force", str(checkout)], cwd=root,
                               text=True, capture_output=True)
            if result.returncode:
                detail = (result.stderr or result.stdout).strip()[-1200:]
                raise EditError(f"Integrated check failed ({result.returncode}): {checks}" + (f"\n{detail}" if detail else ""))
        check_result = "passed" + (": " + (result.stdout or result.stderr).strip()[-1200:] if (result.stdout or result.stderr).strip() else "")
    except EditError as e:
        raise EditError(f"Integration evidence refused: {e}") from None
    signoff = gsd.verification_section(text)
    if not signoff or not re.search(r"^- \[x\] \*\*Human Verification Verified By\*\*: `[^`]+`", signoff, re.M):
        raise EditError("Story has no recorded operator verification.")
    # Preserve durable completion evidence in the Story body; it is intentionally outside frontmatter.
    marker = "### Integration Evidence"
    evidence = f"\n\n{marker}\n- Reviewed revision: `{reviewed.group(1)}`\n- Integration mode: `{integration_mode}`\n- Integration commit: `{commit}` on `{target}` (target resolved from {target_source})\n- Integration evidence: {integration_evidence or 'Reviewed revision is an ancestor of the integration commit.'}\n- Final checks: `{checks}` — {check_result}\n- Merge authorization: {merge_authorized_by}\n"
    if marker in text:
        text = re.sub(r"(?m)^### Integration Evidence\n.*?(?=\n### |\Z)", evidence.strip(), text, count=1, flags=re.S)
    else:
        text = text.rstrip() + evidence
    return _set_status(path, m, story, "completed", text, f" (integrated at {commit[:12]}; checks recorded)")


# ---------------------------------------------------------------------------
# Story dependencies (Story 1.31)
# ---------------------------------------------------------------------------
def _set_depends_on(text: str, deps: list[str]) -> str:
    """Replace the `depends_on:` key (block list, inline list or scalar) with a block list at the
    end of the frontmatter, or remove it when `deps` is empty. Block form because the reconciler
    rewrites inline lists as quoted strings."""
    start, end = _frontmatter_bounds(text)
    fm = text[start:end]
    fm = re.sub(r"^depends_on:[^\n]*\n(?:[ \t]+-[^\n]*\n?)*", "", fm, flags=re.M).rstrip("\n")
    if deps:
        fm += "\ndepends_on:\n" + "\n".join(f"  - STORY-{d}" for d in deps)
    return text[:start] + fm + text[end:]


def set_story_deps(story: str, depends_on: str | None) -> str:
    """Set a Story's predecessors. `depends_on` is a comma-separated list of Story ids (31.2 or
    STORY-31.2); empty or `none` clears it. Refuses unknown Stories, itself, and cycles."""
    path, m = _story_path(story)
    story = gsd.normalize_story_ref(path.stem)
    raw = (depends_on or "").strip()
    refs = [] if raw.lower() in ("", "none") else [r for r in re.split(r"[,\s]+", raw) if r]
    deps: list[str] = []
    for r in refs:
        d = gsd.normalize_story_ref(r)
        if not d or "." not in d:
            raise EditError(f"DEPENDS_ON entries must look like 31.2, got '{r}'")
        if d not in deps:
            deps.append(d)
    graph: dict[str, list[str]] = {}
    for ep in gsd.parse_roadmap_documents():
        for st in ep.get("stories", []):
            graph[st["id"]] = list(st.get("depends_on", []))
    resolved_deps: list[str] = []
    for d in deps:
        requested = DocumentIdentity.parse("STORY-" + d)
        candidates = []
        for graph_id in graph:
            candidate = DocumentIdentity.parse("STORY-" + graph_id)
            if not candidate.same_shared_number(requested):
                continue
            if (requested.effective_workspace_id
                    and candidate.effective_workspace_id != requested.effective_workspace_id):
                continue
            candidates.append(graph_id)
        if len(candidates) > 1:
            raise EditError(f"Story reference '{d}' is ambiguous; use a workspace-qualified Story ID")
        resolved_deps.append(candidates[0] if candidates else d)
    deps = resolved_deps
    for d in deps:
        if d == story:
            raise EditError(f"Story {story} cannot depend on itself")
        if d not in graph:
            raise EditError(f"Story {d} not found")
    graph[story] = deps
    seen: set[str] = set()
    stack = list(deps)
    while stack:
        cur = stack.pop()
        if cur == story:
            raise EditError(f"Story {story} depending on {', '.join(deps)} would create a dependency cycle")
        if cur in seen:
            continue
        seen.add(cur)
        stack.extend(graph.get(cur, []))
    text = path.read_text(encoding="utf-8")
    changed = _write_if_changed(path, _set_depends_on(text, deps))
    label = ", ".join(deps) if deps else "none"
    return _done(changed, f"Story {story}: depends on {label}")


# Story rank (Story 3.6)
# ---------------------------------------------------------------------------
_RANK = re.compile(r"-?\d{1,9}(?:\.\d{1,3})?")


def set_story_rank(story: str, rank: str | None) -> str:
    """Set a Story's Kanban rank, the tie-break the board uses among Stories whose predecessors are
    done (lower sorts first; `none` removes it). Dependencies still win: a rank never moves a Story
    ahead of a predecessor."""
    path, m = _story_path(story)
    story = gsd.normalize_story_ref(path.stem)
    raw = (rank if rank is not None else "").strip()
    clear = raw.lower() in ("", "none")
    if not clear and not _RANK.fullmatch(raw):
        raise EditError(f"RANK must be a number with at most 3 decimals (or 'none'), got '{rank}'")
    text = path.read_text(encoding="utf-8")
    if clear:
        start, end = _frontmatter_bounds(text)
        fm = re.sub(r"^rank:[^\n]*\n?", "", text[start:end] + "\n", flags=re.M).rstrip("\n")
        new = text[:start] + fm + text[end:]
    else:
        new = _set_scalar(text, "rank", raw)
    return _done(_write_if_changed(path, new), f"Story {story}: rank {'none' if clear else raw}")


_BRANCH_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._/-]*$")


def _tracking_branch(value: str, label: str) -> str:
    value = (value or "").strip()
    if not value:
        return ""
    if not _BRANCH_NAME.fullmatch(value) or "@{" in value:
        raise EditError(f"{label} is not a valid Git branch name")
    try:
        checked = subprocess.run(["git", "check-ref-format", "--branch", value], capture_output=True,
                                 text=True, check=False, timeout=3)
    except (OSError, subprocess.SubprocessError):
        checked = None
    if checked is None or checked.returncode != 0:
        raise EditError(f"{label} is not a valid Git branch name")
    return value


def set_story_tracking(story: str, branch: str, target_branch: str, review_url: str) -> str:
    """Set optional branch, integration target and review URL together."""
    branch = _tracking_branch(branch, "Branch")
    target_branch = _tracking_branch(target_branch, "Target branch")
    review_url = (review_url or "").strip()
    if review_url:
        parsed = urlsplit(review_url)
        if (any(ch.isspace() or ord(ch) < 32 for ch in review_url) or any(ch in review_url for ch in "\"'\\")
                or parsed.scheme not in {"http", "https"} or not parsed.netloc or parsed.username or parsed.password):
            raise EditError("Review URL must be an http(s) URL without credentials, quotes or whitespace, or blank")
    path, _ = _story_path(story)
    text = path.read_text(encoding="utf-8")
    for key, value in (("branch", branch), ("target_branch", target_branch), ("review_url", review_url)):
        text = _set_scalar(text, key, value)
    return _done(_write_if_changed(path, text), f"Story {story}: integration tracking saved")


# Story release, Epic horizon and override
# ---------------------------------------------------------------------------
def _known_releases() -> set[str]:
    try:
        return {r["id"] for r in gsd.load_release_config()["releases"]}
    except ValueError as exc:
        raise EditError(str(exc)) from exc


def set_story_release(story: str, release: str) -> str:
    """Target a Story at a Release (an id from the Releases table), or `none` to leave it unscheduled."""
    path, m = _story_path(story)
    story = gsd.normalize_story_ref(path.stem)
    rel = "" if (release or "").lower() in ("", "none") else release
    if rel:
        if not _RELEASE_ID.match(rel):
            raise EditError(f"RELEASE must look like R1, got '{release}' (or 'none')")
        if rel not in _known_releases():
            raise EditError(f"RELEASE '{rel}' is not configured in releases.json (add it with set-release)")
    text = path.read_text(encoding="utf-8")
    return _done(_write_if_changed(path, _set_scalar(text, "release", rel)), f"Story {story}: release {rel or 'none'}")


def set_epic(epic: str, horizon: str | None = None) -> str:
    if horizon is None:
        raise EditError("give HORIZON (a Release is set per Story: use set-story-release)")
    path = _epic_plan(epic)
    ep = _epic_data(epic)
    text = path.read_text(encoding="utf-8")
    _check_choice(horizon, HORIZON_VALUES, "HORIZON")
    completed = gsd._display_epic_status(ep) == "completed"
    if horizon == "past" and not completed:
        raise EditError(f"Epic {epic} is not completed, so its horizon cannot be past")
    if completed and horizon != "past":
        raise EditError(
            f"Epic {epic} is completed, so its horizon is always past and '{horizon}' would be ignored "
            "(reopen a Story first if the work is not finished)"
        )
    text = _set_scalar(text, "horizon", horizon)
    return _done(_write_if_changed(path, text), f"Epic {epic}: horizon {horizon}")


def set_epic_override(epic: str, status: str) -> str:
    _check_choice(status, (*EPIC_OVERRIDES, "none"), "STATUS")
    path = _epic_plan(epic)
    ep = _epic_data(epic)
    if status == "none":
        status = gsd.derive_epic_status(ep.get("stories", [])) or "planned"
    text = path.read_text(encoding="utf-8")
    new = _sync_header(_set_scalar(text, "status", status), rd.STATUS_PILLS[status])
    changed = _write_if_changed(path, new)
    changed = _reconcile_epic_plan(path) or changed
    label = "derived" if status not in EPIC_OVERRIDES else status
    return _done(changed, f"Epic {epic}: status override {label} ({status})")


# ---------------------------------------------------------------------------
# Design spec and ADR status
# ---------------------------------------------------------------------------
def set_spec_status(spec: str, status: str) -> str:
    _check_choice(status, SPEC_STATUSES, "STATUS")
    name = spec[:-3] if spec.endswith(".md") else spec
    path = gsd.DESIGN_SPECS_DIR / f"{name}.md"
    if not path.exists() or name == "README":
        raise EditError(f"design spec '{spec}' not found")
    text = path.read_text(encoding="utf-8")
    new = _sync_header(_set_scalar(text, "status", status), rd.STATUS_PILLS[status])
    return _done(_write_if_changed(path, new), f"Design spec {name}: status {status}")


def _adr_pill(status: str) -> str:
    return {"accepted": "✅ Accepted", "proposed": "🟦 Proposed"}.get(status, f"📦 {status.title()}")


def _adr_path(adr: str) -> tuple[Path, int]:
    raw = str(adr or "").strip()
    try:
        requested = DocumentIdentity.parse(raw if raw.upper().startswith("ADR-") else f"ADR-{raw}")
    except ValueError:
        raise EditError(f"ADR must be a number or ADR ID, got '{adr}'") from None
    if requested.kind is not DocumentKind.ADR:
        raise EditError(f"Expected an ADR ID, got '{adr}'")
    hits: list[Path] = []
    for path in sorted(gsd.ADR_DIR.glob("ADR-*.md")):
        try:
            candidate = DocumentIdentity.parse(path.stem)
        except ValueError:
            continue
        if candidate.kind is not DocumentKind.ADR or candidate.sequence != requested.sequence:
            continue
        if requested.workspace_id and candidate.workspace_id != requested.workspace_id:
            continue
        hits.append(path)
    if len(hits) > 1:
        raise EditError(f"ADR '{adr}' is ambiguous; use a workspace-qualified ADR ID")
    if not hits:
        raise EditError(f"ADR {adr} not found")
    return hits[0], requested.sequence


def set_adr_status(adr: str, status: str) -> str:
    _check_choice(status, ADR_STATUSES, "STATUS")
    path, sequence = _adr_path(adr)
    text = path.read_text(encoding="utf-8")
    new = _sync_header(_set_scalar(text, "status", status), _adr_pill(status))
    changed = _write_if_changed(path, new)
    readme = gsd.ADR_DIR / "README.md"
    if readme.exists():
        lines = readme.read_text(encoding="utf-8").split("\n")
        for i, line in enumerate(lines):
            if f"({'./' + path.name})" in line and line.lstrip().startswith("|"):
                cells = line.rstrip().rstrip("|").split("|")
                cells[-1] = f" {status.title()} "
                lines[i] = "|".join(cells) + "|"
                break
        changed = _write_if_changed(readme, "\n".join(lines)) or changed
    return _done(changed, f"ADR {sequence:04d}: status {status}")


def _idea_path(idea: str) -> tuple[Path, str]:
    raw = str(idea or "").strip()
    if not raw or raw in {"README", "README.md"}:
        raise EditError(f"Idea '{idea}' not found")
    name = raw[:-3] if raw.endswith(".md") else raw
    direct = gsd.IDEAS_DIR / f"{name}.md"
    if direct.is_file():
        m = re.match(r"^IDEA-(?:([0-9a-f]{6})-)?(\d+)", name, re.I)
        label = f"{m.group(1).lower() + '-' if m and m.group(1) else ''}{m.group(2).zfill(4)}" if m else name
        return direct, label
    try:
        requested = DocumentIdentity.parse(name if name.upper().startswith("IDEA-") else f"IDEA-{name}")
    except ValueError:
        raise EditError(f"Idea '{idea}' not found") from None
    if requested.kind is not DocumentKind.IDEA:
        raise EditError(f"Expected an Idea ID, got '{idea}'")
    hits: list[Path] = []
    if gsd.IDEAS_DIR.exists():
        for path in sorted(gsd.IDEAS_DIR.glob("IDEA-*.md")):
            try:
                candidate = DocumentIdentity.parse(path.stem)
            except ValueError:
                continue
            if candidate.kind is not DocumentKind.IDEA or candidate.sequence != requested.sequence:
                continue
            if requested.workspace_id and candidate.workspace_id != requested.workspace_id:
                continue
            hits.append(path)
    if len(hits) > 1:
        raise EditError(f"Idea '{idea}' is ambiguous; use IDEA-<workspace>-<number>")
    if not hits:
        raise EditError(f"Idea {idea} not found")
    return hits[0], f"{requested.sequence:04d}"


def set_idea_status(idea: str, status: str) -> str:
    _check_choice(status, IDEA_STATUSES, "STATUS")
    path, label = _idea_path(idea)
    text = path.read_text(encoding="utf-8")
    new = _sync_header(_set_scalar(text, "status", status), rd.STATUS_PILLS[status])
    changed = _write_if_changed(path, new)
    readme = gsd.IDEAS_DIR / "README.md"
    if readme.exists():
        lines = readme.read_text(encoding="utf-8").split("\n")
        for i, line in enumerate(lines):
            if (f"({'./' + path.name})" in line or f"({path.name})" in line) and line.lstrip().startswith("|"):
                cells = line.rstrip().rstrip("|").split("|")
                cells[-1] = f" {rd.STATUS_PILLS[status]} "
                lines[i] = "|".join(cells) + "|"
                break
        changed = _write_if_changed(readme, "\n".join(lines)) or changed
    return _done(changed, f"Idea {label}: status {status}")


# ---------------------------------------------------------------------------
# Releases table and project name
# ---------------------------------------------------------------------------
def _save_release_config(config: dict) -> bool:
    try:
        normalized = gsd.validate_release_config(config)
    except ValueError as exc:
        raise EditError(str(exc)) from exc
    payload = json.dumps(normalized, indent=2, ensure_ascii=False) + "\n"
    old = gsd.RELEASE_CONFIG.read_text(encoding="utf-8") if gsd.RELEASE_CONFIG.exists() else ""
    if payload == old:
        return False
    gsd.RELEASE_CONFIG.parent.mkdir(parents=True, exist_ok=True)
    gsd.RELEASE_CONFIG.write_text(payload, encoding="utf-8")
    return True


def set_release(release_id: str, name: str | None = None, timeframe: str | None = None, goal: str | None = None, target_branch: str | None = None) -> str:
    if not _RELEASE_ID.match(release_id or ""):
        raise EditError(f"ID must look like R1, got '{release_id}'")
    fields = {"name": name, "timeframe": timeframe, "goal": goal, "target_branch": target_branch}
    for key, val in fields.items():
        if val is not None:
            fields[key] = _check_text(val, key.upper(), allow_empty=key != "name")
    try:
        config = gsd.load_release_config()
    except ValueError as exc:
        raise EditError(str(exc)) from exc
    releases = config["releases"]
    existing = next((r for r in releases if r["id"] == release_id), None)
    if existing is None and not fields["name"]:
        raise EditError(f"{release_id} is new: NAME is required")
    record = existing or {"id": release_id, "name": "", "timeframe": "", "goal": "", "target_branch": ""}
    for key, value in fields.items():
        if value is not None:
            record[key] = value
    if existing is None:
        releases.append(record)
    changed = _save_release_config(config)
    return _done(changed, f"Release {release_id}: " + ("updated" if existing else "added"))


def set_release_settings(active_release: str, default_target_branch: str) -> str:
    try:
        config = gsd.load_release_config()
    except ValueError as exc:
        raise EditError(str(exc)) from exc
    active = (active_release or "").strip()
    if active.lower() == "none":
        active = ""
    default = (default_target_branch or "").strip()
    if default.lower() == "none":
        default = ""
    if active and not _RELEASE_ID.fullmatch(active):
        raise EditError("Active Release must look like R1, or be 'none'")
    config["active_release"] = active
    config["default_target_branch"] = default
    changed = _save_release_config(config)
    return _done(changed, f"Release settings: active {active or 'none'}, default target {default or 'none'}")


def set_project_name(name: str) -> str:
    name = _check_text(name, "NAME")
    root = gsd.REPO_ROOT
    stamp = governance_stamp.read_stamp(root)
    if stamp.get("name") == name:
        return f"Project name: {name} (no change)"
    stamp["name"] = name
    governance_stamp.write_stamp(root, stamp)
    rebuild()
    return f"Project name: {name}"


def set_feature_branches(enabled: str) -> str:
    enabled = (enabled or "").strip().lower()
    if enabled not in {"true", "false"}:
        raise EditError("ENABLED must be true or false")
    root = gsd.REPO_ROOT
    stamp = governance_stamp.read_stamp(root)
    previous = stamp.get("use_feature_branches", "true").strip().lower()
    if previous == enabled:
        state = "enabled" if enabled == "true" else "disabled"
        return f"Feature branches in Story prompts: {state} (no change)"
    stamp["use_feature_branches"] = enabled
    governance_stamp.write_stamp(root, stamp)
    rebuild()
    state = "enabled" if enabled == "true" else "disabled"
    return f"Feature branches in Story prompts: {state}"


def set_lifecycle_phase(phase: str) -> str:
    phase = (phase or "").strip()
    if phase not in governance_stamp.LIFECYCLE_PHASES:
        raise EditError(f"PHASE must be one of {', '.join(governance_stamp.LIFECYCLE_PHASES)}; got '{phase}'")
    root = gsd.REPO_ROOT
    stamp = governance_stamp.read_stamp(root)
    previous = stamp.get("lifecycle_phase")
    if previous == phase:
        return f"Lifecycle phase: {phase} (no change)"
    stamp["lifecycle_phase"] = phase
    governance_stamp.write_stamp(root, stamp)
    rebuild()
    out = f"Lifecycle phase: {phase}"
    if phase == "live" or previous == "live":
        out += "\nReminder: moving to or from `live` is a decision to record. Write an ADR (`./govern.py new-adr`) and note it in the release notes."
    return out


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Edit governed facts (status, Story release, Epic horizon, release names, project name, lifecycle phase).")
    sub = ap.add_subparsers(dest="verb", required=True)
    p = sub.add_parser("story-status"); p.add_argument("--story", required=True); p.add_argument("--status", required=True)
    p = sub.add_parser("story-verify"); p.add_argument("--story", required=True); p.add_argument("--by", required=True); p.add_argument("--outcome", default="pass")
    p = sub.add_parser("story-complete"); p.add_argument("--story", required=True); p.add_argument("--integration-commit", required=True); p.add_argument("--checks", required=True); p.add_argument("--merge-authorized-by", required=True); p.add_argument("--integration-mode", choices=("ancestry", "squash", "rebase"), default="ancestry"); p.add_argument("--integration-evidence", default="")
    p = sub.add_parser("story-deps"); p.add_argument("--story", required=True); p.add_argument("--depends-on", default="")
    p = sub.add_parser("story-rank"); p.add_argument("--story", required=True); p.add_argument("--rank", required=True)
    p = sub.add_parser("story-tracking"); p.add_argument("--story", required=True); p.add_argument("--branch", default=""); p.add_argument("--target-branch", default=""); p.add_argument("--review-url", default="")
    p = sub.add_parser("epic"); p.add_argument("--epic", required=True); p.add_argument("--horizon")
    p = sub.add_parser("story-release"); p.add_argument("--story", required=True); p.add_argument("--release", required=True)
    p = sub.add_parser("epic-override"); p.add_argument("--epic", required=True); p.add_argument("--status", required=True)
    p = sub.add_parser("spec-status"); p.add_argument("--spec", required=True); p.add_argument("--status", required=True)
    p = sub.add_parser("adr-status"); p.add_argument("--adr", required=True); p.add_argument("--status", required=True)
    p = sub.add_parser("idea-status"); p.add_argument("--idea", required=True); p.add_argument("--status", required=True)
    p = sub.add_parser("release"); p.add_argument("--id", required=True)
    p.add_argument("--name"); p.add_argument("--timeframe"); p.add_argument("--goal"); p.add_argument("--target-branch")
    p = sub.add_parser("release-settings"); p.add_argument("--active-release", required=True); p.add_argument("--default-target-branch", required=True)
    p = sub.add_parser("project-name"); p.add_argument("--name", required=True)
    p = sub.add_parser("lifecycle-phase"); p.add_argument("--phase", required=True)
    p = sub.add_parser("feature-branches"); p.add_argument("--enabled", required=True)
    a = ap.parse_args(argv)
    try:
        if a.verb == "story-status":
            out = set_story_status(a.story, a.status)
        elif a.verb == "story-verify":
            out = verify_story(a.story, a.by, a.outcome)
        elif a.verb == "story-complete":
            out = complete_story(a.story, a.integration_commit, a.checks, a.merge_authorized_by, a.integration_mode, a.integration_evidence)
        elif a.verb == "story-deps":
            out = set_story_deps(a.story, a.depends_on)
        elif a.verb == "story-release":
            out = set_story_release(a.story, a.release)
        elif a.verb == "story-rank":
            out = set_story_rank(a.story, a.rank)
        elif a.verb == "story-tracking":
            out = set_story_tracking(a.story, a.branch, a.target_branch, a.review_url)
        elif a.verb == "epic":
            out = set_epic(a.epic, a.horizon)
        elif a.verb == "epic-override":
            out = set_epic_override(a.epic, a.status)
        elif a.verb == "spec-status":
            out = set_spec_status(a.spec, a.status)
        elif a.verb == "adr-status":
            out = set_adr_status(a.adr, a.status)
        elif a.verb == "idea-status":
            out = set_idea_status(a.idea, a.status)
        elif a.verb == "release":
            out = set_release(a.id, a.name, a.timeframe, a.goal, a.target_branch)
        elif a.verb == "release-settings":
            out = set_release_settings(a.active_release, a.default_target_branch)
        elif a.verb == "lifecycle-phase":
            out = set_lifecycle_phase(a.phase)
        elif a.verb == "feature-branches":
            out = set_feature_branches(a.enabled)
        else:
            out = set_project_name(a.name)
    except EditError as e:
        print(f"Error: {e}", file=sys.stderr)
        return 1
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
