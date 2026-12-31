#!/usr/bin/env python3
"""Generate docs/dashboard/status-dashboard.html directly from canonical repository documentation.

Scans:
1. docs/backlog/ (or docs/roadmap/): Parent EPIC-*.md plans and stories/STORY-*.md specifications
2. docs/product/: Product Requirements Documents (PRD-*.md)
3. docs/design-specs/: Feature and UX Design Specifications (*.md)
4. docs/adr/: Architecture Decision Records (*.md)

Fills __AS_OF_DATE__ and __DATA_JSON__ placeholders in docs/dashboard/status-dashboard.template.html
to produce docs/dashboard/status-dashboard.html.

Also detects drift against docs/STATUS.md and supports --sync to reconcile
docs/STATUS.md with the canonical story documents on disk.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import html
import json
import re
import subprocess
import sys
from pathlib import Path

import governance_stamp
from document_identity import DocumentIdentity, DocumentKind

from governance_paths import GovernancePaths, repository_root

REPO_ROOT = repository_root(Path(__file__))
PATHS = GovernancePaths.load(REPO_ROOT)
BACKLOG_DIR = PATHS.docs / "backlog"
ROADMAP_DIR = BACKLOG_DIR if BACKLOG_DIR.exists() else (PATHS.docs / "roadmap")
PRODUCT_DIR = PATHS.docs / "product"
IDEAS_DIR = PATHS.docs / "ideas"
DESIGN_SPECS_DIR = PATHS.docs / "design-specs"
ADR_DIR = PATHS.docs / "adr"
STATUS_MD = PATHS.docs / "STATUS.md"
TEMPLATES_DIR = PATHS.templates
TEMPLATE_HTML = PATHS.engine / "dashboard" / "status-dashboard.template.html"
OUTPUT_HTML = PATHS.docs / "dashboard" / "status-dashboard.html"

NOTE_MAX_LEN = 140
SUMMARY_MAX_LEN = 220


def _esc(text: str) -> str:
    """Minimal HTML-escaping for values the template inserts via innerHTML."""
    if not text:
        return ""
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def extract_frontmatter(content: str) -> dict[str, any]:
    if not content.startswith("---"):
        return {}
    parts = content.split("---", 2)
    if len(parts) < 3:
        return {}
    fm_text = parts[1]
    data: dict[str, any] = {}
    current_list_key = None
    for line in fm_text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("- ") and current_list_key:
            item = line[2:].strip().strip("\"'")
            if isinstance(data.get(current_list_key), list):
                data[current_list_key].append(item)
            else:
                data[current_list_key] = [item]
            continue
        if ":" in line:
            k, v = line.split(":", 1)
            k = k.strip()
            v = v.strip()
            if v and v[0] in "\"'" and v[0] in v[1:]:
                v = v[1:v.rindex(v[0])]  # quoted: a `#` inside or after the quotes is not part of the value
            else:
                v = re.split(r"\s+#", v, maxsplit=1)[0].strip()  # unquoted: drop a trailing comment
            if not v:
                current_list_key = k
                data[k] = []
            else:
                current_list_key = None
                data[k] = v
        else:
            current_list_key = None
    return data


def parse_epic_summary(content: str) -> str:
    m_sec1 = re.search(
        r"## 1\.\s+(?:Executive Summary\s*(?:&|and)\s*Goal|Goal|Executive Summary)\s*\n+(.*?)(?=\n##|\Z)",
        content,
        re.DOTALL,
    )
    if m_sec1:
        sec1_text = m_sec1.group(1).strip()
        paras = [
            p.strip()
            for p in sec1_text.split("\n\n")
            if p.strip() and not p.strip().startswith(">")
        ]
        if paras:
            first_p = re.sub(r"\s+", " ", paras[0])
            first_p = re.sub(r"\[(.*?)\]\(.*?\)", r"\1", first_p)
            first_p = first_p.replace("*", "").replace("`", "")
            if len(first_p) > NOTE_MAX_LEN:
                return first_p[:NOTE_MAX_LEN].rstrip() + "…"
            return first_p
    m_bq = re.search(r"^>\s+(.*?)$", content, re.MULTILINE)
    if m_bq:
        bq = m_bq.group(1).strip()
        if not bq.startswith("**Status") and not bq.startswith("Status:"):
            if len(bq) > NOTE_MAX_LEN:
                return bq[:NOTE_MAX_LEN].rstrip() + "…"
            return bq
    return ""


def normalize_story_ref(ref: str) -> str:
    """'STORY-1.30', 'Story 1.30' and '1.30' all name Story '1.30'."""
    try:
        identity = DocumentIdentity.parse(str(ref))
    except ValueError:
        return ""
    if identity.kind is not DocumentKind.STORY or identity.parent is None:
        return ""
    parts = f"{identity.parent.sequence}.{identity.sequence}"
    return f"{identity.effective_workspace_id}-{parts}" if identity.effective_workspace_id else parts


def parse_rank(fm: dict) -> float | None:
    """The Story's optional Kanban `rank:` (a number), or None when absent or not a number."""
    try:
        value = float(str(fm.get("rank", "")).strip().strip("\"'"))
    except ValueError:
        return None
    return value if value == value and abs(value) != float("inf") else None


def parse_depends_on(fm: dict) -> list[str]:
    """Predecessor Story ids from `depends_on:` frontmatter (list, or inline `[a, b]` / scalar)."""
    raw = fm.get("depends_on", [])
    items = raw if isinstance(raw, list) else re.split(r"[,\[\]]", str(raw))
    out: list[str] = []
    for item in items:
        ref = normalize_story_ref(item)
        if ref and ref not in out:
            out.append(ref)
    return out


def parse_surfaces(fm: dict) -> list[str]:
    """Surface names from `surfaces:` frontmatter (list, or inline `[a, b]` / scalar)."""
    raw = fm.get("surfaces", [])
    items = raw if isinstance(raw, list) else re.split(r"[,\[\]]", str(raw))
    return [s.strip().strip("\"'") for s in items if s.strip().strip("\"'")]


def _active_worktrees() -> list[dict[str, str]]:
    """Read linked checkout locations without changing Git state."""
    try:
        raw = subprocess.run(["git", "worktree", "list", "--porcelain"], cwd=REPO_ROOT,
                             text=True, capture_output=True, check=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return [{"path": str(REPO_ROOT), "branch": "", "available": "true"}]
    entries: list[dict[str, str]] = []
    current: dict[str, str] = {}
    for line in raw.splitlines() + [""]:
        if not line:
            if current.get("worktree"):
                available = "false" if "prunable" in current or not Path(current["worktree"]).is_dir() else "true"
                dirty = ""
                if available == "true":
                    try:
                        changes = subprocess.run(["git", "-C", current["worktree"], "status", "--porcelain"],
                                                 text=True, capture_output=True, check=True, timeout=5).stdout
                        dirty = str(sum(1 for line in changes.splitlines() if line.strip()))
                    except (OSError, subprocess.SubprocessError):
                        dirty = "unknown"
                entries.append({"path": current["worktree"], "branch": current.get("branch", "").removeprefix("refs/heads/"),
                                "available": available, "dirty_count": dirty})
            current = {}
        elif " " in line:
            key, value = line.split(" ", 1)
            current[key] = value
        else:
            current[line] = ""
    return entries or [{"path": str(REPO_ROOT), "branch": "", "available": "true"}]


def _story_tracking_sources(sf: Path, fm: dict, worktrees: list[dict[str, str]]) -> list[dict[str, str]]:
    sources = []
    relative = sf.relative_to(REPO_ROOT)
    for checkout in worktrees:
        root = Path(checkout["path"])
        source = {"checkout": str(root), "checkout_branch": checkout["branch"], "available": checkout["available"],
                  "branch": "", "target_branch": "", "review_url": ""}
        candidate = root / relative
        if source["available"] == "true" and candidate.is_file():
            try:
                data = extract_frontmatter(candidate.read_text(encoding="utf-8"))
            except (OSError, UnicodeError):
                source["available"] = "false"
            else:
                source.update({key: str(data.get(key, "") or "") for key in ("branch", "target_branch", "review_url", "status")})
        else:
            source["available"] = "false"
        if root.resolve() == REPO_ROOT.resolve():
            source.update({key: str(fm.get(key, "") or "") for key in ("branch", "target_branch", "review_url", "status")})
        source["dirty_count"] = checkout.get("dirty_count", "")
        sources.append(source)
    return sources


def _int_or_none(value) -> int | None:
    try:
        return int(str(value).strip())
    except (TypeError, ValueError):
        return None


def _doc_ref_matches(ref: str, doc: dict) -> bool:
    """True when a frontmatter path reference (full path, docs-relative link or bare file name) names `doc`."""
    ref = ref.strip()
    return bool(ref) and (
        doc["path"] == ref
        or doc["rel_link"] == ref
        or ref.endswith("/" + Path(doc["path"]).name)
        or ref == Path(doc["path"]).name
    )


def _related_doc_refs(value) -> list[str]:
    """Normalize optional `related_docs` frontmatter to ordered non-empty paths."""
    values = value if isinstance(value, list) else [value] if isinstance(value, str) else []
    return list(dict.fromkeys(item.strip() for item in values if isinstance(item, str) and item.strip()))


def resolve_related_docs(
    epics_data: list[dict],
    prds_data: list[dict],
    design_specs_data: list[dict],
    adrs_data: list[dict],
    ideas_data: list[dict] | None = None,
) -> None:
    """Attach ordered, resolved related-doc summaries to dashboard artifact records.

    `related_docs` is intentionally stricter than legacy typed references: it accepts
    repository-relative paths only, so ambiguous bare filenames cannot resolve to the
    wrong document. Unknown paths are ignored and duplicate paths retain their first
    occurrence.
    """
    records: list[tuple[dict, dict]] = []
    for epic in epics_data:
        records.append((epic, {"type": "epic", "type_label": "Epic", "id": f"EPIC-{epic['id']}",
                               "title": html.unescape(epic["name"]),
                               "status": epic["status"], "rel_link": epic["plan_rel_link"],
                               "path": epic["plan_path"], "content": epic["plan_content"]}))
        for story in epic.get("stories", []):
            records.append((story, {"type": "story", "type_label": "Story", "id": f"STORY-{story['id']}",
                                    "title": story["title"], "status": story["status"],
                                    "rel_link": story["rel_link"], "path": story["path"],
                                    "content": story["content"]}))
    for kind, label, docs in (("prd", "PRD", prds_data), ("design-spec", "Design Spec", design_specs_data),
                              ("adr", "ADR", adrs_data), ("idea", "Idea", ideas_data or [])):
        for doc in docs:
            records.append((doc, {"type": kind, "type_label": label, **_doc_summary(doc)}))

    by_path = {summary["path"]: summary for _, summary in records}
    for source, _ in records:
        resolved: list[dict] = []
        seen_paths: set[str] = set()
        for ref in _related_doc_refs(source.get("related_docs_refs", [])):
            path = Path(ref).as_posix()
            while path.startswith("./"):
                path = path[2:]
            if path.startswith(("/", "\\")) or re.match(r"^[A-Za-z]:[/\\]", path) or path == ".." or path.startswith("../") or "/../" in f"/{path}/":
                continue
            target = by_path.get(path)
            if target is None and path.startswith("docs/"):
                try:
                    physical = PATHS.destination(path).relative_to(REPO_ROOT).as_posix()
                except (ValueError, OSError):
                    physical = ""
                target = by_path.get(physical)
            if target is not None and target["path"] != source.get("path") and target["path"] not in seen_paths:
                resolved.append(target)
                seen_paths.add(target["path"])
        source["related_docs"] = resolved
        source.pop("related_docs_refs", None)


def _doc_summary(doc: dict) -> dict:
    return {k: doc[k] for k in ("id", "title", "status", "rel_link", "path", "content")}


def link_design_spec_prds(design_specs_data: list[dict], prds_data: list[dict]) -> None:
    """Resolve each Design Spec's `prd:` frontmatter into `prds` (the requirements it satisfies)."""
    for ds in design_specs_data:
        refs = ds.get("prd") or []
        refs = [refs] if isinstance(refs, str) else refs
        ds["prds"] = [
            _doc_summary(prd) for prd in prds_data if any(_doc_ref_matches(str(r), prd) for r in refs)
        ]


def parse_roadmap_documents(
    design_specs_data: list[dict] | None = None,
    adrs_data: list[dict] | None = None,
    prds_data: list[dict] | None = None,
) -> list[dict]:
    if not ROADMAP_DIR.exists():
        return []
    # Skip (with a warning, not a crash) any epic-* directory whose name has
    # no digit immediately after "epic-" -- e.g. a stray scaffold-repro
    # leftover like "epic-X-NAME" or a manually misnamed folder. Without
    # this guard, re.search(...).group(1) raises AttributeError on such a
    # directory and aborts the whole dashboard/sync-status run.
    numbered_dirs: list[tuple[int, Path]] = []
    for d in ROADMAP_DIR.iterdir():
        if not d.is_dir() or not d.name.startswith("epic-"):
            continue
        m = re.search(r"epic-(?:[0-9a-f]{6}-)?(\d+)", d.name, re.I)
        if not m:
            print(
                f"Warning: skipping malformed epic-* directory (no epic number found in name): {d.name}",
                file=sys.stderr,
            )
            continue
        numbered_dirs.append((int(m.group(1)), d))
    epic_dirs = [d for _, d in sorted(numbered_dirs, key=lambda t: (t[0], t[1].name))]

    epics_data: list[dict] = []
    worktrees = _active_worktrees()
    for ed in epic_dirs:
        m = re.search(r"epic-([0-9a-f]{6}-)?(\d+)", ed.name, re.I)
        if not m:
            continue
        epic_number = m.group(2)
        plan_files = list(ed.glob("EPIC-*.md"))
        if not plan_files:
            continue
        plan_file = plan_files[0]
        p_content = plan_file.read_text(encoding="utf-8")
        p_fm = extract_frontmatter(p_content)
        epic_id = str(p_fm.get("id") or f"EPIC-{epic_number}").removeprefix("EPIC-")

        title = p_fm.get("title")
        if not title:
            tm = re.search(r"^#\s+Epic\s+\d+\s+—\s+(.*?)$", p_content, re.MULTILINE)
            title = (
                tm.group(1).strip()
                if tm
                else ed.name.replace("epic-" + epic_id + "-", "")
                .replace("-", " ")
                .title()
            )

        note = parse_epic_summary(p_content)

        stories_dir = ed / "stories"
        story_files = []
        if stories_dir.exists():
            story_files = sorted(
                list(stories_dir.glob("STORY-*.md")),
                key=lambda f: [
                    int(x)
                    for x in re.search(r"STORY-(?:[0-9a-f]{6}-)?(\d+)\.(\d+)", f.name, re.I).groups()
                ]
                if re.search(r"STORY-(?:[0-9a-f]{6}-)?(\d+)\.(\d+)", f.name, re.I)
                else [999, 999],
            )

        stories_data: list[dict] = []
        for sf in story_files:
            s_content = sf.read_text(encoding="utf-8")
            s_fm = extract_frontmatter(s_content)
            s_title = s_fm.get("title")
            if not s_title:
                stm = re.search(
                    r"^#\s+Story\s+[0-9.]+\s+—\s+(.*?)$", s_content, re.MULTILINE
                )
                s_title = stm.group(1).strip() if stm else sf.stem

            s_status = s_fm.get("status", "planned").lower()
            done = s_status == "completed"
            s_type = str(s_fm.get("type", "story-spec"))

            s_id = str(s_fm.get("id") or "")
            s_id = s_id.removeprefix("STORY-") if s_id else ""
            if not s_id:
                s_id_m = re.search(r"STORY-([0-9a-f]{6}-)?([0-9.]+)", sf.name, re.I)
                s_id = (s_id_m.group(1) or "") + s_id_m.group(2) if s_id_m else ""
            s_id = normalize_story_ref("STORY-" + s_id)

            rel_link = sf.relative_to(PATHS.docs).as_posix()
            story_html = f'<code>Story {s_id}</code> <a href="{rel_link}" target="_blank" style="color:inherit;text-decoration:none;">{_esc(s_title)}</a>'
            stories_data.append(
                {
                    "id": s_id,
                    "title": s_title,
                    "type": s_type,
                    "status": s_status,
                    "done": done,
                    "depends_on": parse_depends_on(s_fm),
                    "surfaces": parse_surfaces(s_fm),
                    "design_spec": s_fm.get("design_spec", ""),
                    "related_docs_refs": _related_doc_refs(s_fm.get("related_docs", [])),
                    "release": (s_fm.get("release") or "").strip(),
                    "branch": str(s_fm.get("branch", "") or ""),
                    "target_branch": str(s_fm.get("target_branch", "") or ""),
                    "review_url": str(s_fm.get("review_url", "") or ""),
                    "tracking_sources": _story_tracking_sources(sf, s_fm, worktrees),
                    "rank": parse_rank(s_fm),
                    "t": story_html,
                    "rel_link": rel_link,
                    "file_path": sf,
                    "path": sf.relative_to(REPO_ROOT).as_posix(),
                    "content": s_content,
                    "verification": parse_verification_steps(s_content),
                }
            )

        p_status = p_fm.get("status", "").lower()
        derived_status = derive_epic_status(stories_data)
        if p_status in ("archived", "living"):
            calc_status = p_status
        elif derived_status:
            # Epic status follows its Stories. Keep an explicitly in-progress
            # Epic open when every Story is resolved so the operator can do
            # the Epic-level verification/sign-off; otherwise correct stale
            # planned/completed frontmatter in the dashboard view.
            if p_status == "in_progress" and derived_status == "completed":
                calc_status = "progress"
            else:
                calc_status = {
                    "planned": "planned",
                    "in_progress": "progress",
                    "completed": "done",
                }[derived_status]
        else:
            calc_status = "planned"

        # Cross-reference associated design specifications (every match, not
        # just the first) via either the epic's own design_spec: frontmatter
        # or a reverse epic_id: match declared on the spec itself. A single
        # pass over design_specs_data (already sorted by filename) gives a
        # stable, de-duplicated order for free.
        associated_design_specs: list[dict] = []
        ds_val = p_fm.get("design_spec")
        ds_clean = ds_val.strip() if ds_val and isinstance(ds_val, str) else ""
        if design_specs_data:
            for ds in design_specs_data:
                explicit_match = ds_clean and (
                    ds["path"] == ds_clean
                    or ds["rel_link"] == ds_clean
                    or ds_clean.endswith("/" + Path(ds["path"]).name)
                    or ds_clean == Path(ds["path"]).name
                )
                ds_epic = str(ds.get("epic_id", "")).strip().upper()
                epic_match = ds_epic in (f"EPIC-{epic_id}", epic_id, f"EPIC {epic_id}")
                if explicit_match or epic_match:
                    associated_design_specs.append(
                        {
                            "id": ds["id"],
                            "title": ds["title"],
                            "status": ds["status"],
                            "rel_link": ds["rel_link"],
                            "path": ds["path"],
                            "content": ds["content"],
                        }
                    )

        # Cross-reference associated ADRs
        associated_adrs = []
        if adrs_data:
            adr_list = p_fm.get("adrs", [])
            if isinstance(adr_list, str):
                adr_list = [adr_list]
            for adr_path in adr_list:
                adr_clean = str(adr_path).strip()
                for adr in adrs_data:
                    if (
                        adr["path"] == adr_clean
                        or adr["rel_link"] == adr_clean
                        or adr_clean.endswith("/" + Path(adr["path"]).name)
                        or adr_clean == Path(adr["path"]).name
                    ):
                        associated_adrs.append(
                            {
                                "id": adr["id"],
                                "number": adr["number"],
                                "title": adr["title"],
                                "status": adr["status"],
                                "rel_link": adr["rel_link"],
                                "path": adr["path"],
                                "content": adr["content"],
                            }
                        )
                        break
            for adr in adrs_data:
                adr_epic = str(adr.get("epic_id", "")).strip().upper()
                if adr_epic in (f"EPIC-{epic_id}", epic_id, f"EPIC {epic_id}"):
                    if not any(a["id"] == adr["id"] for a in associated_adrs):
                        associated_adrs.append(
                            {
                                "id": adr["id"],
                                "number": adr["number"],
                                "title": adr["title"],
                                "status": adr["status"],
                                "rel_link": adr["rel_link"],
                                "path": adr["path"],
                                "content": adr["content"],
                            }
                        )

        plan_rel = plan_file.relative_to(PATHS.docs).as_posix()
        plan_p = plan_file.relative_to(REPO_ROOT).as_posix()

        # Cross-reference the PRDs: the epic's own prd: frontmatter, or a PRD
        # whose target_epic: names this epic's plan.
        associated_prds: list[dict] = []
        prd_refs = p_fm.get("prd") or []
        prd_refs = [prd_refs] if isinstance(prd_refs, str) else prd_refs
        for prd in prds_data or []:
            target = str(prd.get("target_epic") or "").strip()
            if any(_doc_ref_matches(str(r), prd) for r in prd_refs) or (
                target and (target == plan_p or target == plan_file.name or target.endswith("/" + plan_file.name))
            ):
                associated_prds.append(_doc_summary(prd))

        # Back-link parent_epic onto every matched design spec and ADR record
        if associated_design_specs and design_specs_data:
            for assoc_ds in associated_design_specs:
                for ds in design_specs_data:
                    if ds["id"] == assoc_ds["id"]:
                        ds["parent_epic"] = {
                            "id": epic_id,
                            "name": title,
                            "status": calc_status,
                            "plan_rel_link": plan_rel,
                            "plan_path": plan_p,
                            "plan_content": p_content,
                            "prds": associated_prds,
                            "adrs": [
                                {
                                    "id": a["id"],
                                    "number": a["number"],
                                    "title": a["title"],
                                    "status": a["status"],
                                    "rel_link": a["rel_link"],
                                    "path": a["path"],
                                    "content": a["content"],
                                }
                                for a in associated_adrs
                            ],
                        }
        for a in associated_adrs:
            for adr in adrs_data:
                if adr["id"] == a["id"]:
                    adr["parent_epic"] = {
                        "id": epic_id,
                        "name": title,
                        "status": calc_status,
                        "plan_rel_link": plan_rel,
                        "plan_path": plan_p,
                        "plan_content": p_content,
                        "prds": associated_prds,
                        "design_specs": [
                            {
                                "id": ds["id"],
                                "title": ds["title"],
                                "status": ds["status"],
                                "rel_link": ds["rel_link"],
                                "path": ds["path"],
                                "content": ds["content"],
                            }
                            for ds in associated_design_specs
                        ],
                    }

        for a in associated_prds:
            for prd in prds_data or []:
                if prd["id"] == a["id"]:
                    prd["parent_epic"] = {
                        "id": epic_id,
                        "name": title,
                        "status": calc_status,
                        "plan_rel_link": plan_rel,
                        "plan_path": plan_p,
                        "plan_content": p_content,
                        "design_specs": associated_design_specs,
                        "adrs": associated_adrs,
                    }

        epics_data.append(
            {
                "id": epic_id,
                "name": _esc(title),
                "status": calc_status,
                "fm_status": p_status,
                "summary": (p_fm.get("summary") or "").strip(),
                "order": _int_or_none(p_fm.get("order")),
                "priority": (p_fm.get("priority") or "").strip(),
                "legacy_release": (p_fm.get("release") or "").strip(),
                "horizon": (p_fm.get("horizon") or "").strip().lower(),
                "note": _esc(note) if note else None,
                "stories": stories_data,
                "plan_rel_link": plan_rel,
                "path": plan_p,
                "plan_path": plan_p,
                "plan_content": p_content,
                "related_docs_refs": _related_doc_refs(p_fm.get("related_docs", [])),
                "prds": associated_prds,
                "design_specs": associated_design_specs,
                "adrs": associated_adrs,
            }
        )

    return epics_data


def parse_product_documents() -> list[dict]:
    if not PRODUCT_DIR.exists():
        return []
    prd_files = sorted(
        [f for f in PRODUCT_DIR.glob("*.md") if f.name != "README.md"],
        key=lambda f: f.name,
    )
    prds: list[dict] = []
    for pf in prd_files:
        content = pf.read_text(encoding="utf-8")
        fm = extract_frontmatter(content)

        num_m = re.search(r"^PRD-(?:[0-9a-f]{6}-)?(\d+)", pf.stem, re.I)
        num_str = num_m.group(1) if num_m else "0000"

        title = fm.get("title")
        if not title:
            m = re.search(
                r"^#\s+(?:Product Requirements Document \(PRD\)\s*—\s*|PRD\s*—\s*)?(.*?)$",
                content,
                re.MULTILINE,
            )
            title = m.group(1).strip() if m else pf.stem

        status = fm.get("status", "draft").lower()
        owner = fm.get("owner", "")
        target_epic = fm.get("target_epic", "")

        summary = ""
        m_sec = re.search(
            r"## 1\.\s+(?:Executive Summary\s*(?:&|and)\s*Problem Statement|Executive Summary|Problem Statement)\s*\n+(.*?)(?=\n##|\Z)",
            content,
            re.DOTALL,
        )
        if m_sec:
            paras = [
                p.strip()
                for p in m_sec.group(1).split("\n\n")
                if p.strip() and not p.strip().startswith(">") and not p.strip().startswith("#")
            ]
            if paras:
                summary = re.sub(r"\s+", " ", paras[0])
                summary = re.sub(r"\[(.*?)\]\(.*?\)", r"\1", summary).replace("*", "").replace("`", "")
                if len(summary) > SUMMARY_MAX_LEN:
                    summary = summary[:SUMMARY_MAX_LEN].rstrip() + "…"
        if not summary:
            m_bq = re.search(r"^>\s+(.*?)$", content, re.MULTILINE)
            if m_bq and not m_bq.group(1).strip().startswith("**Status"):
                summary = m_bq.group(1).strip()[:SUMMARY_MAX_LEN]

        prds.append(
            {
                "id": fm.get("id", pf.stem),
                "number": num_str,
                "title": title,
                "status": status,
                "owner": owner,
                "target_epic": target_epic,
                "related_docs_refs": _related_doc_refs(fm.get("related_docs", [])),
                "summary": summary,
                "rel_link": pf.relative_to(PATHS.docs).as_posix(),
                "path": pf.relative_to(REPO_ROOT).as_posix(),
                "content": content,
            }
        )
    return prds


def parse_idea_documents() -> list[dict]:
    if not IDEAS_DIR.exists():
        return []
    idea_files = sorted(
        [f for f in IDEAS_DIR.glob("*.md") if f.name != "README.md"],
        key=lambda f: f.name,
    )
    ideas: list[dict] = []
    for inf in idea_files:
        content = inf.read_text(encoding="utf-8")
        fm = extract_frontmatter(content)

        num_m = re.search(r"^IDEA-(?:[0-9a-f]{6}-)?(\d+)", inf.stem, re.I)
        num_str = num_m.group(1) if num_m else "0000"

        title = fm.get("title")
        if not title:
            m = re.search(
                r"^#\s+(?:Idea\s*—\s*)?(.*?)$",
                content,
                re.MULTILINE,
            )
            title = m.group(1).strip() if m else inf.stem

        status = str(fm.get("status", "draft")).lower()
        owner = fm.get("owner", "")

        summary = ""
        m_sec = re.search(
            r"## 1\.\s+(?:The Spark\s*(?:&|and)\s*Problem|Spark|Problem)\s*\n+(.*?)(?=\n##|\Z)",
            content,
            re.DOTALL,
        )
        if m_sec:
            paras = [
                p.strip()
                for p in m_sec.group(1).split("\n\n")
                if p.strip() and not p.strip().startswith(">") and not p.strip().startswith("#")
            ]
            if paras:
                summary = re.sub(r"\s+", " ", paras[0])
                summary = re.sub(r"\[(.*?)\]\(.*?\)", r"\1", summary).replace("*", "").replace("`", "")
                if len(summary) > SUMMARY_MAX_LEN:
                    summary = summary[:SUMMARY_MAX_LEN].rstrip() + "…"
        if not summary:
            m_bq = re.search(r"^>\s+(.*?)$", content, re.MULTILINE)
            if m_bq and not m_bq.group(1).strip().startswith("**Category"):
                summary = m_bq.group(1).strip()[:SUMMARY_MAX_LEN]

        ideas.append(
            {
                "id": fm.get("id", inf.stem),
                "number": num_str,
                "title": title,
                "status": status,
                "owner": owner,
                "related_docs_refs": _related_doc_refs(fm.get("related_docs", [])),
                "summary": summary,
                "rel_link": inf.relative_to(PATHS.docs).as_posix(),
                "path": inf.relative_to(REPO_ROOT).as_posix(),
                "content": content,
            }
        )
    return ideas


def parse_design_specs() -> list[dict]:
    if not DESIGN_SPECS_DIR.exists():
        return []
    spec_files = sorted(
        [f for f in DESIGN_SPECS_DIR.glob("*.md") if f.name != "README.md"],
        key=lambda f: f.name,
    )
    specs: list[dict] = []
    for sf in spec_files:
        content = sf.read_text(encoding="utf-8")
        fm = extract_frontmatter(content)
        title = fm.get("title")
        if not title:
            m = re.search(
                r"^#\s+(?:Feature Design Spec\s*—\s*|Technical Design Document\s*—\s*|Design Specification\s*—\s*)?(.*?)$",
                content,
                re.MULTILINE,
            )
            title = m.group(1).strip() if m else sf.stem.replace("-", " ").title()

        status = fm.get("status", "living").lower()
        category = fm.get("category", "Design Spec")
        surfaces = fm.get("surfaces", "")
        epic_id = fm.get("epic_id", "")

        summary = ""
        m_sec = re.search(
            r"## 1\.\s+(?:Executive Summary\s*(?:&|and)\s*Architecture|Executive Summary|Problem Framing)\s*\n+(.*?)(?=\n##|\Z)",
            content,
            re.DOTALL,
        )
        if m_sec:
            paras = [
                p.strip()
                for p in m_sec.group(1).split("\n\n")
                if p.strip() and not p.strip().startswith(">") and not p.strip().startswith("#") and not p.strip().startswith("```")
            ]
            if paras:
                summary = re.sub(r"\s+", " ", paras[0])
                summary = re.sub(r"\[(.*?)\]\(.*?\)", r"\1", summary).replace("*", "").replace("`", "")
                if len(summary) > SUMMARY_MAX_LEN:
                    summary = summary[:SUMMARY_MAX_LEN].rstrip() + "…"
        if not summary:
            paras = [
                p.strip()
                for p in content.split("\n\n")
                if p.strip() and not p.strip().startswith("#") and not p.strip().startswith(">") and not p.strip().startswith("---")
            ]
            if paras:
                first_clean = re.sub(r"\s+", " ", paras[0])
                first_clean = re.sub(r"\[(.*?)\]\(.*?\)", r"\1", first_clean).replace("*", "").replace("`", "")
                summary = first_clean[:SUMMARY_MAX_LEN].rstrip() + "…"

        specs.append(
            {
                "id": fm.get("id", sf.stem),
                "title": title,
                "status": status,
                "category": category,
                "surfaces": surfaces,
                "epic_id": epic_id,
                "prd": fm.get("prd", ""),
                "related_docs_refs": _related_doc_refs(fm.get("related_docs", [])),
                "summary": summary,
                "rel_link": sf.relative_to(PATHS.docs).as_posix(),
                "path": sf.relative_to(REPO_ROOT).as_posix(),
                "content": content,
            }
        )
    return specs


def parse_adr_documents() -> list[dict]:
    if not ADR_DIR.exists():
        return []
    adr_files = sorted(
        [f for f in ADR_DIR.glob("*.md") if f.name != "README.md"],
        key=lambda f: f.name,
    )
    adrs: list[dict] = []
    for af in adr_files:
        content = af.read_text(encoding="utf-8")
        fm = extract_frontmatter(content)

        num_m = re.search(r"^(?:ADR-)?(?:[0-9a-f]{6}-)?(\d+)", af.stem, re.I)
        num_str = num_m.group(1) if num_m else "0000"

        title = fm.get("title")
        if not title:
            m = re.search(r"^#\s+(?:ADR\s+\d+:\s*)?(.*?)$", content, re.MULTILINE)
            title = m.group(1).strip() if m else af.stem.replace("-", " ").title()

        raw_status = fm.get("status")
        if not raw_status:
            sm = re.search(r"^>\s+\*\*Status:\*\*\s*(.*?)$", content, re.MULTILINE)
            raw_status = sm.group(1).strip() if sm else "Accepted"

        status_lower = raw_status.lower()
        if "superse" in status_lower:
            status_clean = "Superseded"
        elif "deprecat" in status_lower:
            status_clean = "Deprecated"
        elif "propos" in status_lower:
            status_clean = "Proposed"
        elif "reject" in status_lower:
            status_clean = "Rejected"
        else:
            status_clean = "Accepted"

        date = fm.get("date")
        if not date:
            dm = re.search(r"^>\s+\*\*Date:\*\*\s*(.*?)$", content, re.MULTILINE)
            date = dm.group(1).strip() if dm else ""

        summary = ""
        m_ctx = re.search(r"##\s+Context\s*\n+(.*?)(?=\n##|\Z)", content, re.DOTALL)
        if m_ctx:
            paras = [
                p.strip()
                for p in m_ctx.group(1).split("\n\n")
                if p.strip() and not p.strip().startswith(">") and not p.strip().startswith("#")
            ]
            if paras:
                summary = re.sub(r"\s+", " ", paras[0])
                summary = re.sub(r"\[(.*?)\]\(.*?\)", r"\1", summary).replace("*", "").replace("`", "")
                if len(summary) > SUMMARY_MAX_LEN:
                    summary = summary[:SUMMARY_MAX_LEN].rstrip() + "…"

        adrs.append(
            {
                "id": f"ADR-{num_str}",
                "number": num_str,
                "title": title,
                "status": status_clean,
                "raw_status": raw_status,
                "epic_id": fm.get("epic_id", ""),
                "related_docs_refs": _related_doc_refs(fm.get("related_docs", [])),
                "date": date,
                "summary": summary,
                "rel_link": af.relative_to(PATHS.docs).as_posix(),
                "path": af.relative_to(REPO_ROOT).as_posix(),
                "content": content,
            }
        )
    return adrs


# Epic-level status is derived from the epic's stories, not typed by hand.
# Rollup row / header emoji / plan frontmatter must be consistent with it.
EPIC_STATUS_LABELS = {
    "planned": ("⬜", "Planned"),
    "in_progress": ("🟨", "In progress"),
    "completed": ("✅", "Complete"),
    "archived": ("📦", "Archived"),
    "living": ("🟢", "Living"),
}


def derive_epic_status(stories: list[dict]) -> str | None:
    """planned / in_progress / completed (all stories resolved) from story statuses."""
    if not stories:
        return None
    statuses = [s["status"] for s in stories]
    if all(x == "completed" for x in statuses):
        return "completed"
    if any(x in ("completed", "in_progress", "in_review", "closing") for x in statuses):
        return "in_progress"
    return "planned"


def _epic_number(epic_id: str) -> int:
    match = re.search(r"(\d+)$", str(epic_id))
    return int(match.group(1)) if match else 0


def classify_rollup_status(text: str) -> str:
    if any(w in text for w in ("📦", "Promoted", "Archived")):
        return "archived"
    if any(w in text for w in ("Done", "Complete", "✅")):
        return "completed"
    if any(w in text for w in ("In progress", "In Progress", "🟨", "Living", "Active")):
        return "in_progress"
    return "planned"


def epic_status_consistent(recorded: str, derived: str | None) -> bool:
    """A recorded epic status contradicts its stories when:
    - completed but not every story is completed
    - planned but a story has started or finished
    - in progress but no story has started (all-done is allowed: an epic can
      stay open for operator verification after its stories close)."""
    if derived is None or recorded == "archived":
        return True
    if recorded == "completed":
        return derived == "completed"
    if recorded == "planned":
        return derived == "planned"
    if recorded == "in_progress":
        return derived in ("in_progress", "completed")
    return True


def expected_checklist_lines(ep: dict) -> list[str]:
    """STATUS.md checklist for an Epic: per-Story, or one line once complete."""
    stories = ep.get("stories", [])
    if _effective_epic_status(ep) == "completed":
        n = len(stories)
        plan = f"./{ep['plan_rel_link']}"
        return [f"- ✅ **Epic {ep['id']} complete** ({n} {'Story' if n == 1 else 'Stories'}): [Epic plan]({plan})"]
    lines = []
    for s in stories:
        kind = {"story-issue": "Issue", "story-bug": "Bug"}.get(s.get("type"), "")
        label = f"Story {s['id']} ({kind})" if kind else f"Story {s['id']}"
        lines.append(f"- {'[x]' if s['done'] else '[ ]'} [**{label}**](./{s['rel_link']}): {s['title']}")
    return lines


# ---------------------------------------------------------------------------
# Derived views (ADR 0016): the BACKLOG.md epic status lines and the
# docs/backlog/README.md status/count columns. Only contradicting values are
# rewritten. docs/STATUS.md is different: it is generated wholesale (below).
# ---------------------------------------------------------------------------
BACKLOG_MD = ROADMAP_DIR / "BACKLOG.md"
BACKLOG_README = ROADMAP_DIR / "README.md"

_BACKLOG_EPIC_RE = re.compile(r"^##\s+Epic\s+(\d+)(?![\.\d])")
_BACKLOG_STATUS_RE = re.compile(r"^(?:>\s*)?\*\*Status\b")
_README_ROW_RE = re.compile(r"^(\|\s*\[`epic-(\d+)-[^`]*`\]\([^)]*\)\s*\|)(.*)$")



def _story_count_label(n: int) -> str:
    return f"{n} story" if n == 1 else f"{n} stories"


def _effective_epic_status(ep: dict) -> str | None:
    """Derived status; explicit archived/living overrides are left alone."""
    if ep.get("fm_status") in ("archived", "living"):
        return None
    return derive_epic_status(ep.get("stories", []))


def _swap_status_token(text: str, derived: str) -> str:
    """Replace the first status emoji (and adjacent status word) in a status line."""
    emoji, word = EPIC_STATUS_LABELS[derived]
    m = re.search(
        r"[✅🟨⬜]\s*(?:In progress|In Progress|Implementation complete|Complete|Completed|Done|Planned|Active)?",
        text,
    )
    if not m:
        return text
    return text[: m.start()] + f"{emoji} {word}" + text[m.end():]


def _backlog_md_status_lines(content: str) -> list[tuple[int, str, str]]:
    """(line_index, epic_id, line) for each epic section's status line."""
    found: list[tuple[int, str, str]] = []
    current: str | None = None
    seen = False
    for i, line in enumerate(content.splitlines()):
        hm = _BACKLOG_EPIC_RE.match(line)
        if hm:
            current, seen = hm.group(1), False
            continue
        if line.startswith("## "):
            current = None
            continue
        if current and not seen and _BACKLOG_STATUS_RE.match(line):
            found.append((i, current, line))
            seen = True
    return found


def _readme_rows(content: str) -> list[tuple[int, str, str]]:
    rows = []
    for i, line in enumerate(content.splitlines()):
        m = _README_ROW_RE.match(line)
        if m:
            rows.append((i, m.group(2), line))
    return rows


def _readme_cells(line: str) -> list[str]:
    return [c.strip() for c in line.strip().strip("|").split("|")]


_BACKLOG_BLOCK_RE = re.compile(r"^##\s+Epic\s+(\d+(?:\.\d+)?)\b")
_PRIORITY_RANK = {"critical": 0, "high": 1, "medium": 2, "low": 3}


def _epic_sort_key(ep: dict) -> tuple:
    """Priority rank (unset last), then explicit `order`, then Epic number."""
    return (
        _PRIORITY_RANK.get((ep.get("priority") or "").lower(), 9),
        ep["order"] if ep.get("order") is not None else _epic_number(ep["id"]),
        _epic_number(ep["id"]),
    )


def _backlog_epic_blocks(lines: list[str]) -> tuple[list[tuple[int, int, str]], list[str]]:
    """Split BACKLOG.md into `## Epic N` blocks: ([(start, end, epic_id)], lines)."""
    heads = [i for i, l in enumerate(lines) if l.startswith("## ")]
    blocks = []
    for n, start in enumerate(heads):
        end = heads[n + 1] if n + 1 < len(heads) else len(lines)
        m = _BACKLOG_BLOCK_RE.match(lines[start])
        if m:
            blocks.append((start, end, m.group(1)))
    return blocks, lines


def _backlog_block_key(eid: str, by_id: dict[str, dict]) -> tuple:
    ep = by_id.get(eid)
    if ep:
        return (ep["order"] if ep.get("order") is not None else float(eid), float(eid))
    return (float(eid), float(eid))


def _backlog_reordered(content: str, by_id: dict[str, dict]) -> str:
    """Epic sections reordered by Epic frontmatter `order` (default: Epic number).

    Sections keep their slots among the epic sections; non-epic sections do not move.
    """
    lines = content.splitlines(keepends=True)
    blocks, _ = _backlog_epic_blocks(lines)
    ordered = sorted(blocks, key=lambda b: _backlog_block_key(b[2], by_id))
    if [b[2] for b in ordered] == [b[2] for b in blocks]:
        return content
    out: list[str] = []
    cursor = 0
    for slot, src in zip(blocks, ordered):
        out.extend(lines[cursor:slot[0]])
        chunk = lines[src[0]:src[1]]
        if chunk and not chunk[-1].endswith("\n"):
            chunk[-1] += "\n"
        out.extend(chunk)
        cursor = slot[1]
    out.extend(lines[cursor:])
    return "".join(out)


def render_active_work(epics_data: list[dict]) -> str:
    import html as _html

    active = [ep for ep in epics_data if _effective_epic_status(ep) == "in_progress"]
    active.sort(key=_epic_sort_key)
    lines = ["## Active work", ""]
    if not active:
        lines.append("- No Epics are in progress.")
    for ep in active:
        stories = ep["stories"]
        done = sum(1 for s in stories if s["done"])
        lines.append(
            f"- 🟨 **Epic {ep['id']}** — {_html.unescape(ep['name'])} ({done}/{len(stories)} Stories complete)"
            + (f" — priority: {ep['priority']}" if ep.get("priority") else "")
        )
        for s in stories:
            kind = {"story-issue": "Issue", "story-bug": "Bug"}.get(s.get("type"), "")
            label = f"Story {s['id']} ({kind})" if kind else f"Story {s['id']}"
            if s["status"] == "in_progress":
                lines.append(f"  - 🟨 **{label}**: {s['title']}")
            elif s["status"] == "in_review":
                lines.append(f"  - 🟧 **{label}** (awaiting verification): {s['title']}")
            elif s["status"] == "closing":
                lines.append(f"  - 🟨 **{label}** (close-out; integration pending): {s['title']}")
        nxt = next((s for s in stories if s["status"] == "planned"), None)
        if nxt:
            lines.append(f"  - Next: **Story {nxt['id']}** — {nxt['title']}")
    return "\n".join(lines)


def _display_epic_status(ep: dict) -> str:
    """Status shown in STATUS.md: archived/living overrides and a consistent
    hand-set frontmatter status (e.g. in_progress with every Story completed,
    pending operator verification) win; otherwise the status derived from Stories."""
    fm = ep.get("fm_status")
    derived = derive_epic_status(ep.get("stories", []))
    if fm in ("archived", "living"):
        return fm
    if fm in EPIC_STATUS_LABELS and derived and epic_status_consistent(fm, derived):
        return fm
    return derived or (fm if fm in EPIC_STATUS_LABELS else "planned")


def render_status_md(epics_data: list[dict], project_name: str) -> str:
    """The whole of docs/STATUS.md, generated from the Story specs (ADR 0016).

    Nothing in it is hand-written: judgment lives in Epic frontmatter
    (`summary`, `order`, `priority`, `status` override) and Story `status`."""
    import html as _html

    out = [
        f"# {project_name} — Epic & Story Status Tracker",
        "",
        "> **Generated file — do not edit.** Run `./govern.py sync-status` to regenerate it from the Story specs in `docs/backlog/`.",
        "> A Story spec's `status:` is the only hand-edited status value; Epic `summary:`, `order:` and `priority:` in Epic frontmatter shape this view.",
        "> Detailed narratives, audits, and commit records belong in `docs/history/handoffs/`.",
        "",
        render_active_work(epics_data),
        "",
        "## Rollup",
        "",
        "| Epic | Name | Status |",
        "|---|---|---|",
    ]
    ordered = sorted(epics_data, key=lambda e: _epic_number(e["id"]))
    for ep in ordered:
        emoji, word = EPIC_STATUS_LABELS[_display_epic_status(ep)]
        text = f"{emoji} {word}" + (f" — {ep['summary']}" if ep.get("summary") else "")
        out.append(f"| {ep['id']} | {_html.unescape(ep['name'])} | {text} |")
    for ep in ordered:
        emoji, _ = EPIC_STATUS_LABELS[_display_epic_status(ep)]
        out += ["", f"## Epic {ep['id']} — {_html.unescape(ep['name'])} {emoji}", ""]
        if ep.get("plan_rel_link"):
            plan = ep["plan_rel_link"]
            out += [f"> Canonical Plan: [`{Path(plan).name}`](./{plan}).", ""]
        out += expected_checklist_lines(ep) if ep.get("stories") else ["- No Stories yet."]
    return "\n".join(out) + "\n"


def detect_drift(epics_data: list[dict], status_text: str) -> list[str]:
    discrepancies: list[str] = []
    for ep in epics_data:
        derived = derive_epic_status(ep.get("stories", []))
        value = ep.get("fm_status") or None
        if value and not epic_status_consistent(value, derived):
            done = sum(1 for s in ep["stories"] if s["done"])
            discrepancies.append(
                f"Epic {ep['id']} status mismatch: epic plan frontmatter says {value}, "
                f"but its stories imply {derived} ({done}/{len(ep['stories'])} resolved)"
            )
    if status_text:
        name = detect_project_name()
        if status_text != render_status_md(epics_data, name):
            discrepancies.append(
                "docs/STATUS.md is not the generated view of the Story specs (it is fully generated; do not hand-edit); run './govern.py sync-status'"
            )
    return discrepancies


def sync_status_md(epics_data: list[dict]) -> None:
    """Write docs/STATUS.md wholesale from the Story specs (creating it if absent)."""
    current = STATUS_MD.read_text(encoding="utf-8") if STATUS_MD.exists() else ""
    name = detect_project_name()
    new = render_status_md(epics_data, name)
    if new != current:
        STATUS_MD.write_text(new, encoding="utf-8")
    print(f"Synchronized {STATUS_MD.relative_to(REPO_ROOT)} with disk specifications.")


def detect_view_drift(
    epics_data: list[dict],
    backlog_text: str,
    readme_text: str,
) -> list[str]:
    """Drift in the BACKLOG.md and backlog README views."""
    out: list[str] = []
    by_id = {ep["id"]: ep for ep in epics_data}

    for _, eid, line in _backlog_md_status_lines(backlog_text):
        ep = by_id.get(eid)
        derived = _effective_epic_status(ep) if ep else None
        if derived and not epic_status_consistent(classify_rollup_status(line), derived):
            out.append(
                f"Epic {eid} status mismatch: docs/backlog/BACKLOG.md says "
                f"{classify_rollup_status(line)}, but its stories imply {derived}"
            )

    if backlog_text and _backlog_reordered(backlog_text, by_id) != backlog_text:
        out.append(
            "docs/backlog/BACKLOG.md epic sections are out of order; expected order comes from Epic frontmatter `order` (run './govern.py sync-status')"
        )

    for _, eid, line in _readme_rows(readme_text):
        ep = by_id.get(eid)
        if not ep:
            continue
        cells = _readme_cells(line)
        if len(cells) >= 5:
            want = _story_count_label(len(ep["stories"]))
            if cells[2] != want:
                out.append(
                    f"Epic {eid} story count mismatch: docs/backlog/README.md says "
                    f"'{cells[2]}', disk has '{want}'"
                )
            derived = _effective_epic_status(ep)
            if derived and not epic_status_consistent(classify_rollup_status(cells[4]), derived):
                out.append(
                    f"Epic {eid} status mismatch: docs/backlog/README.md says "
                    f"{classify_rollup_status(cells[4])}, but its stories imply {derived}"
                )

    return out


# Paths a commit may change and still be "planning only" (Story 1.32). A Story filed ahead of its
# implementation carries the `Story: X.Y` trailer without that being proof it was implemented.
# Everything outside this set (scripts, tests, templates, user guides, the Makefile ...) is delivery.
PLANNING_PATHS = (
    "docs/backlog/",
    "docs/history/handoffs/",
    "docs/ideas/",
    "docs/product/",
    "docs/design-specs/",
    "docs/adr/",
    "docs/STATUS.md",
    "docs/dashboard/status-dashboard.html",
    "docs/status-dashboard.html",  # Historical generated output for commit classification only.
)


def classify_commit(paths: list[str]) -> str:
    """'planning' when every changed path is in the planning set (or the commit changed none), else 'delivery'."""
    # Git history retains canonical paths after files move; classify both identities.
    prefixes = PLANNING_PATHS + tuple(PATHS.docs.relative_to(REPO_ROOT).as_posix() + p[4:] for p in PLANNING_PATHS)
    return "planning" if all(p.startswith(prefixes) for p in paths) else "delivery"


def _parse_commit_file_changes(files: str) -> list[tuple[str, str]]:
    """Parse `git log --name-status` lines into (status, path) pairs."""
    changes: list[tuple[str, str]] = []
    for line in files.splitlines():
        if not line.strip():
            continue
        status, separator, path = line.partition("\t")
        if not separator or len(status) != 1:
            continue
        changes.append((status, path))
    return changes


def _added_story_specs(changes: list[tuple[str, str]]) -> set[str]:
    """Return normalized Story IDs whose spec files were added in this commit."""
    refs: set[str] = set()
    for status, path in changes:
        if status != "A":
            continue
        spec_path = Path(path)
        if spec_path.parent.name != "stories" or spec_path.suffix.lower() != ".md":
            continue
        ref = normalize_story_ref(spec_path.stem)
        if ref:
            refs.add(ref)
    return refs


def _story_spec_body(text: str) -> str | None:
    """Return the Story's substantive spec from Section 1 onward."""
    section = re.search(r"(?m)^## 1\.\s", text)
    return text[section.start():] if section else None


def _story_spec_status(text: str) -> str | None:
    """Read the current Story status from a spec's YAML frontmatter."""
    if not text.startswith("---"):
        return None
    closing = re.search(r"(?m)^---\s*$", text[3:])
    if not closing:
        return None
    frontmatter = text[3:3 + closing.start()]
    match = re.search(r"(?m)^status\s*:\s*[\"']?([^\"'\r\n]+)", frontmatter)
    return match.group(1).strip() if match else None


def _metadata_only_story_specs(commit: str, changes: list[tuple[str, str]]) -> dict[str, str | None]:
    """Return Story ids whose spec changed only before its substantive Section 1.

    Frontmatter and the title/status/link header carry planning metadata. They must
    not become implementation evidence for that Story just because the same commit
    also changed code or generated files for another Story. The resulting status is
    retained so a reset to `planned` can retire older delivery evidence for that Story.
    """
    refs: dict[str, str | None] = {}
    for status, path in changes:
        if status != "M":
            continue
        spec_path = Path(path)
        if spec_path.parent.name != "stories" or spec_path.suffix.lower() != ".md":
            continue
        ref = normalize_story_ref(spec_path.stem)
        if not ref:
            continue
        try:
            before = subprocess.run(
                ["git", "show", f"{commit}^:{path}"], cwd=REPO_ROOT,
                capture_output=True, text=True, check=True,
            ).stdout
            after = subprocess.run(
                ["git", "show", f"{commit}:{path}"], cwd=REPO_ROOT,
                capture_output=True, text=True, check=True,
            ).stdout
        except (OSError, subprocess.CalledProcessError):
            continue
        old_body = _story_spec_body(before)
        new_body = _story_spec_body(after)
        if before != after and old_body and old_body == new_body:
            refs[ref] = _story_spec_status(after)
    return refs


def parse_story_commit_refs() -> dict[str, list[tuple[str, str]]] | None:
    """Story id -> [(short hash, 'planning' | 'delivery')] for `Story:` references.

    The commit's paths establish a default kind. If a mixed commit adds a Story
    specification, that Story's own reference is planning evidence; unrelated
    implementation paths in that commit apply to its other Story references.
    A referenced Story whose spec changes only in frontmatter or its title/status/link
    header is planning evidence for that Story, even when the commit includes delivery
    paths for others.
    None when git history is unavailable (e.g. an exported kit).
    """
    try:
        res = subprocess.run(
            ["git", "-c", "core.quotepath=off", "log", "--name-status", "--no-renames", "--format=%x1e%h%x1f%B%x1f"],
            cwd=REPO_ROOT, capture_output=True, text=True, check=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return None
    refs: dict[str, list[tuple[str, str]]] = {}
    reset_to_planned: set[str] = set()
    for rec in res.stdout.split("\x1e"):
        parts = rec.split("\x1f")
        if len(parts) < 3:
            continue
        sha, body, files = parts[0].strip(), parts[1], parts[2]
        changes = _parse_commit_file_changes(files)
        kind = classify_commit([path for _, path in changes])
        added_story_specs = _added_story_specs(changes)
        story_refs = [
            normalize_story_ref(sid)
            for match in re.finditer(
                r"^Story:\s*((?:STORY-)?(?:[0-9a-f]{6}-)?[0-9.]+(?:\s*,\s*(?:STORY-)?(?:[0-9a-f]{6}-)?[0-9.]+)*)\s*$",
                body, re.MULTILINE | re.I,
            )
            for sid in re.split(r"\s*,\s*", match.group(1))
        ]
        metadata_only_story_specs = _metadata_only_story_specs(sha, changes)
        for story_ref in story_refs:
            if story_ref in reset_to_planned:
                continue
            story_kind = (
                "planning"
                if kind == "delivery" and story_ref in (added_story_specs | set(metadata_only_story_specs))
                else kind
            )
            refs.setdefault(story_ref, []).append((sha, story_kind))
        reset_to_planned.update(
            story_ref for story_ref, status in metadata_only_story_specs.items() if status == "planned"
        )
    return refs


def detect_commit_drift(epics_data: list[dict], refs: dict[str, list[tuple[str, str]]] | None) -> list[str]:
    """Commit-evidence checks (ADR 0016 invariant 5, amended by Story 1.32).

    Only delivery commits count as proof of implementation; a commit that changes
    nothing outside the planning set (PLANNING_PATHS) is silent.
    - A Story referenced by a delivery commit but still `planned`.
    - A `completed` Story that carries a Delivery & Evidence section but has no
      referencing commit of either kind (a Story whose deliverable is itself
      planning documents is closed by planning commits). The check is opt-in via
      the section so Stories that predate the trailer convention are not flagged.
    """
    if refs is None:
        return []
    out: list[str] = []
    for ep in epics_data:
        for s in ep["stories"]:
            commits = refs.get(s["id"], [])
            shas = [sha for sha, kind in commits if kind == "delivery"]
            if shas and s["status"] == "planned":
                out.append(
                    f"Story {s['id']} is referenced by commit {shas[0]} but its spec is still planned"
                )
            if (
                s["status"] == "completed"
                and not commits
                and "## 6. Delivery & Evidence" in s["content"]
            ):
                out.append(
                    f"Story {s['id']} is completed with Delivery & Evidence but no commit carries 'Story: {s['id']}'"
                )
    return out


def sync_derived_views(epics_data: list[dict]) -> None:
    by_id = {ep["id"]: ep for ep in epics_data}

    if BACKLOG_MD.exists():
        content = BACKLOG_MD.read_text(encoding="utf-8")
        lines = content.splitlines(keepends=True)
        for i, eid, line in _backlog_md_status_lines(content):
            ep = by_id.get(eid)
            derived = _effective_epic_status(ep) if ep else None
            if derived and not epic_status_consistent(classify_rollup_status(line), derived):
                body = lines[i].rstrip("\n")
                lines[i] = _swap_status_token(body, derived) + lines[i][len(body):]
        new = _backlog_reordered("".join(lines), by_id)
        if new != content:
            BACKLOG_MD.write_text(new, encoding="utf-8")
            print(f"Synchronized {BACKLOG_MD.relative_to(REPO_ROOT)} epic status lines.")

    if BACKLOG_README.exists():
        content = BACKLOG_README.read_text(encoding="utf-8")
        lines = content.splitlines(keepends=True)
        for i, eid, line in _readme_rows(content):
            ep = by_id.get(eid)
            cells = _readme_cells(line)
            if not ep or len(cells) < 5:
                continue
            cells[2] = _story_count_label(len(ep["stories"]))
            derived = _effective_epic_status(ep)
            if derived and not epic_status_consistent(classify_rollup_status(cells[4]), derived):
                emoji, word = EPIC_STATUS_LABELS[derived]
                cells[4] = f"{emoji} {'Completed' if derived == 'completed' else word}"
            body = lines[i].rstrip("\n")
            lines[i] = "| " + " | ".join(cells) + " |" + lines[i][len(body):]
        new = "".join(lines)
        if new != content:
            BACKLOG_README.write_text(new, encoding="utf-8")
            print(f"Synchronized {BACKLOG_README.relative_to(REPO_ROOT)} status and story counts.")


# ---------------------------------------------------------------------------
# Roadmap (Story 1.28, revised by Story 1.66): ordered release definitions and
# target settings live in project-owned releases.json. Story frontmatter carries
# `release:`, Epic frontmatter `horizon:`; all Markdown is a generated view.
# ---------------------------------------------------------------------------
ROADMAP_MD = ROADMAP_DIR / "ROADMAP.md"
RELEASE_CONFIG = ROADMAP_DIR / "releases.json"
ROADMAP_MARKER = "<!-- roadmap:generated -->"
HORIZONS = ("now", "near", "far", "past")  # past = historical: every completed Epic
_HORIZON_LABELS = {"now": "Now", "near": "Near", "far": "Far", "past": "Past"}
_RELEASE_ID_RE = re.compile(r"^R\d+$")

ROADMAP_STARTER_HEAD = """# Roadmap

> Generated from `releases.json`, Story `release:` assignments and Epic `horizon:` values.
> Configure releases with `./govern.py set-release` and `./govern.py set-release-settings`;
> run `./govern.py sync-status` to refresh this view. Do not edit this file.
"""

# Default placement when a project adopts the Roadmap (`--init-roadmap`): in-progress Epics are
# in the current Release (R1) and `now`; completed Epics are `past` in R0; planned Epics are
# `far` with no Release. New Epics (`./govern.py new-epic`) start as planned: `far`, no Release.
ROADMAP_DEFAULTS = {"in_progress": ("R1", "now"), "completed": ("R0", "past")}
ROADMAP_PLANNED_DEFAULT = ("", "far")


def validate_release_config(config: object) -> dict:
    """Validate the project-owned, versioned release catalog."""
    if not isinstance(config, dict) or set(config) != {"schema_version", "active_release", "default_target_branch", "releases"}:
        raise ValueError("release configuration must contain schema_version, active_release, default_target_branch and releases")
    if type(config["schema_version"]) is not int or config["schema_version"] != 1:
        raise ValueError("release configuration schema_version must be 1")
    active = config["active_release"]
    default = config["default_target_branch"]
    releases = config["releases"]
    if not isinstance(active, str) or not isinstance(default, str) or not isinstance(releases, list):
        raise ValueError("active_release and default_target_branch must be strings, and releases must be an array")
    seen: set[str] = set()
    normalized = []
    for release in releases:
        if not isinstance(release, dict) or set(release) - {"id", "name", "timeframe", "goal", "target_branch"} or not {"id", "name", "timeframe", "goal"} <= set(release):
            raise ValueError("each release must contain id, name, timeframe and goal, with optional target_branch")
        rid = release["id"]
        if not isinstance(rid, str) or not _RELEASE_ID_RE.fullmatch(rid):
            raise ValueError("release id must look like R1")
        if rid in seen:
            raise ValueError(f"duplicate release id '{rid}'")
        seen.add(rid)
        if any(not isinstance(release[k], str) for k in ("name", "timeframe", "goal")):
            raise ValueError(f"release {rid} fields name, timeframe and goal must be strings")
        target = release.get("target_branch", "")
        if not isinstance(target, str):
            raise ValueError(f"release {rid} target_branch must be a string")
        _validate_config_branch(target, f"Release {rid} target branch")
        normalized.append({"id": rid, "name": release["name"], "timeframe": release["timeframe"], "goal": release["goal"], "target_branch": target})
    _validate_config_branch(default, "Default target branch")
    if active and active not in seen:
        raise ValueError(f"active_release '{active}' is not a configured Release")
    return {"schema_version": 1, "active_release": active, "default_target_branch": default, "releases": normalized}


def _validate_config_branch(value: str, label: str) -> None:
    if not value:
        return
    try:
        check = subprocess.run(["git", "check-ref-format", "--branch", value], cwd=REPO_ROOT, capture_output=True, text=True, timeout=3)
    except (OSError, subprocess.SubprocessError):
        check = None
    if check is None or check.returncode != 0:
        raise ValueError(f"{label} is not a valid Git branch name")


def default_release_config() -> dict:
    return {"schema_version": 1, "active_release": "R1", "default_target_branch": "", "releases": [
        {"id": "R0", "name": "Foundation", "timeframe": "Done", "goal": "Work completed before the Roadmap was adopted", "target_branch": ""},
        {"id": "R1", "name": "First Release", "timeframe": "TBD", "goal": "Work in progress now; describe the outcome this Release delivers", "target_branch": ""},
    ]}


def load_release_config(path: Path | None = None) -> dict:
    path = path or RELEASE_CONFIG
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {"schema_version": 1, "active_release": "", "default_target_branch": "", "releases": []}
    except (json.JSONDecodeError, UnicodeDecodeError) as exc:
        raise ValueError(f"invalid release configuration JSON: {exc}") from exc
    return validate_release_config(raw)


def parse_release_catalog() -> list[dict]:
    """Return ordered releases from the canonical JSON file. Markdown is never parsed."""
    return load_release_config()["releases"]


def resolve_target_branch(story: dict, config: dict | None = None) -> tuple[str, str]:
    config = config or load_release_config()
    if story.get("target_branch"):
        return story["target_branch"], "Story override"
    rel = next((r for r in config["releases"] if r["id"] == story.get("release")), None)
    if rel and rel.get("target_branch"):
        return rel["target_branch"], f"Release {rel['id']}"
    if config["default_target_branch"]:
        return config["default_target_branch"], "Project default"
    return "", "Not configured"


def _epic_effort_order(ep: dict) -> int:
    return ep["order"] if ep.get("order") is not None else _epic_number(ep["id"])


def effective_horizon(ep: dict) -> str:
    """A completed Epic is always `past` (derived, like status); otherwise its own tag, or ''."""
    if _display_epic_status(ep) == "completed":
        return "past"
    h = ep.get("horizon")
    return h if h in HORIZONS and h != "past" else ""


def _roadmap_sort_key(ep: dict) -> tuple:
    h = HORIZONS.index(effective_horizon(ep)) if effective_horizon(ep) else len(HORIZONS)
    return (h, _epic_effort_order(ep), _epic_number(ep["id"]))


def roadmap_enabled(epics_data: list[dict], text: str) -> bool:
    """The Roadmap exists when its canonical JSON, generated view, or Story assignments do."""
    return bool(text) or RELEASE_CONFIG.exists() or any(s.get("release") for ep in epics_data for s in ep.get("stories", []))


def release_slice(ep: dict, release_id: str, known: set[str]) -> dict | None:
    """The part of an Epic targeted at one Release: a copy of the Epic holding only those Stories.
    release_id '' means the Stories no Release targets (blank, or naming a Release not in the table);
    an Epic with no Stories at all counts as unscheduled. None when the Epic has nothing there."""
    stories = ep.get("stories", [])
    if release_id:
        mine = [s for s in stories if s.get("release") == release_id]
        return {**ep, "stories": mine} if mine else None
    loose = [s for s in stories if s.get("release") not in known]
    return {**ep, "stories": loose} if loose or not stories else None


def epic_releases(ep: dict, known: set[str] | None = None) -> list[str]:
    """Release ids the Epic's Stories target (sorted); only ids in `known` when given."""
    ids = {s["release"] for s in ep.get("stories", []) if s.get("release")}
    return sorted(ids if known is None else ids & known, key=lambda r: int(r[1:]) if r[1:].isdigit() else 0)


def _roadmap_epic_lines(ep: dict) -> list[str]:
    import html as _html

    status = _display_epic_status(ep)
    emoji = EPIC_STATUS_LABELS[status][0]
    stories = ep.get("stories", [])
    done = sum(1 for s in stories if s["done"])
    count = f"{done}/{len(stories)} {'Story' if len(stories) == 1 else 'Stories'}"
    line = f"- {emoji} **Epic {ep['id']}** — {_html.unescape(ep['name'])}"
    if stories:
        line += f" — {count}"
    out = [line]
    if status != "completed":
        for s in stories:
            if not s["done"]:
                mark = {"in_progress": "🟨", "in_review": "🟧", "closing": "🟨"}.get(s["status"], "⬜")
                out.append(f"  - {mark} Story {s['id']} — {s['title']}")
    return out


def _roadmap_lane_lines(epics: list[dict]) -> list[str]:
    """Epics of one lane: by horizon (now, near, far, none), then the Past ones."""
    out: list[str] = []
    open_epics = [e for e in epics if _display_epic_status(e) != "completed"]
    done_epics = [e for e in epics if _display_epic_status(e) == "completed"]
    for horizon in (*HORIZONS, ""):
        group = [e for e in open_epics if effective_horizon(e) == horizon]
        if not group:
            continue
        out += [f"### {_HORIZON_LABELS.get(horizon, 'No horizon')}", ""]
        for e in sorted(group, key=_roadmap_sort_key):
            out += _roadmap_epic_lines(e)
        out.append("")
    if done_epics:
        out += ["### Past", ""]
        for e in sorted(done_epics, key=_roadmap_sort_key):
            out += _roadmap_epic_lines(e)
        out.append("")
    return out


def render_roadmap_generated(epics_data: list[dict], config: dict | None = None) -> str:
    """Everything from ROADMAP_MARKER down."""
    config = config or load_release_config()
    releases = config["releases"]
    known = {r["id"] for r in releases}
    out = [
        ROADMAP_MARKER,
        "",
        "> **Generated from `releases.json` and Story/Epic records — do not edit.** Run `./govern.py sync-status` to regenerate.",
        "",
        "## Release plan",
        "",
        f"**Active Release:** {config['active_release'] or 'None configured'}",
        f"**Default target branch:** {config['default_target_branch'] or 'Not configured'}",
        "",
    ]
    for r in releases:
        active = " · **Active**" if r["id"] == config["active_release"] else ""
        title = f"### {r['id']} — {r['name']}" + (f" · {r['timeframe']}" if r["timeframe"] else "") + active
        out += [title, ""]
        out += [f"Target branch: {r.get('target_branch') or 'Not configured'}", ""]
        if r["goal"]:
            out += [f"> {r['goal']}", ""]
        lane = [s for s in (release_slice(e, r["id"], known) for e in epics_data) if s]
        out += _roadmap_lane_lines(lane) if lane else ["_No Stories targeted at this Release yet._", ""]
    unscheduled = [s for s in (release_slice(e, "", known) for e in epics_data) if s]
    out += ["## Unscheduled", ""]
    out += _roadmap_lane_lines(unscheduled) if unscheduled else ["_Every Story is targeted at a Release._", ""]
    return "\n".join(out).rstrip("\n") + "\n"


def render_roadmap_md(current: str, epics_data: list[dict]) -> str:
    """Render the complete Markdown view from project-owned JSON and governed records."""
    return ROADMAP_STARTER_HEAD.rstrip("\n") + "\n\n" + render_roadmap_generated(epics_data, load_release_config())


def detect_roadmap_drift(epics_data: list[dict], text: str) -> list[str]:
    if not roadmap_enabled(epics_data, text):
        return []
    out: list[str] = []
    try:
        config = load_release_config()
    except ValueError as exc:
        return [f"{RELEASE_CONFIG.relative_to(REPO_ROOT)}: {exc}"]
    known = {r["id"] for r in config["releases"]}
    for ep in epics_data:
        hor = ep.get("horizon")
        if ep.get("legacy_release"):
            out.append(f"Epic {ep['id']} still has release '{ep['legacy_release']}': a Release is now set per Story; run 'python3 scripts/generate_status_dashboard.py --migrate-epic-releases'")
        for s in ep.get("stories", []):
            rel = s.get("release")
            if rel and text and rel not in known:
                out.append(f"Story {s['id']} release '{rel}' is not configured in releases.json")
        if hor and hor not in HORIZONS:
            out.append(f"Epic {ep['id']} horizon '{hor}' is not one of: {', '.join(HORIZONS)}")
        elif hor == "past" and _display_epic_status(ep) != "completed":
            out.append(f"Epic {ep['id']} has horizon past but is not completed (past is for completed Epics)")
        if epic_releases(ep) and not hor and _display_epic_status(ep) != "completed":
            out.append(f"Epic {ep['id']} has Stories targeted at a Release but no horizon (now, near or far)")
    if not text:
        out.append("docs/backlog/ROADMAP.md is missing but Stories name a release; run './govern.py sync-status'")
    elif text != render_roadmap_md(text, epics_data):
        out.append("docs/backlog/ROADMAP.md is not the generated Roadmap; run './govern.py sync-status'")
    return out


def sync_roadmap_md(epics_data: list[dict]) -> None:
    current = ROADMAP_MD.read_text(encoding="utf-8") if ROADMAP_MD.exists() else ""
    if not roadmap_enabled(epics_data, current):
        return
    new = render_roadmap_md(current, epics_data)
    if new != current:
        ROADMAP_MD.write_text(new, encoding="utf-8")
    print(f"Synchronized {ROADMAP_MD.relative_to(REPO_ROOT)} with Story releases and Epic horizons.")


def _set_frontmatter_scalar(text: str, key: str, value: str) -> str:
    """Set `key: "value"` in the frontmatter, replacing an existing line or appending at the end
    (where the reconciler keeps fields it does not own)."""
    if not text.startswith("---\n"):
        return text
    end = text.index("\n---", 4)
    fm, rest = text[:end], text[end:]
    line = f'{key}: "{value}"'
    if re.search(rf"^{key}:.*$", fm, flags=re.M):
        fm = re.sub(rf"^{key}:.*$", lambda _: line, fm, count=1, flags=re.M)
    else:
        fm += "\n" + line
    return fm + rest


def _set_story_release(story: dict, release: str) -> None:
    path = story["file_path"]
    text = path.read_text(encoding="utf-8")
    new = _set_frontmatter_scalar(text, "release", release)
    if new != text:
        path.write_text(new, encoding="utf-8")
    story["release"] = release


def backfill_roadmap_tags(epics_data: list[dict]) -> list[str]:
    """Give every Epic with no horizon and no targeted Story its default placement: the horizon on
    the Epic and the default release on each of its Stories. Idempotent. Returns the Epic ids changed."""
    changed: list[str] = []
    for ep in epics_data:
        if ep.get("horizon") or epic_releases(ep) or ep.get("legacy_release"):
            continue
        status = _display_epic_status(ep)
        if status in ("archived", "living"):
            continue
        release, horizon = ROADMAP_DEFAULTS.get(status, ROADMAP_PLANNED_DEFAULT)
        path = REPO_ROOT / ep["plan_path"]
        text = path.read_text(encoding="utf-8")
        new = _set_frontmatter_scalar(text, "horizon", horizon)
        if new != text:
            path.write_text(new, encoding="utf-8")
        ep["horizon"] = horizon
        if release:
            for s in ep.get("stories", []):
                _set_story_release(s, release)
        changed.append(ep["id"])
    return changed


def migrate_epic_releases(epics_data: list[dict]) -> list[str]:
    """One-shot: a Release used to be an Epic's `release:`. Copy it onto each of the Epic's Stories
    that has none, then remove it from the Epic. Idempotent. Returns the Epic ids changed."""
    changed: list[str] = []
    for ep in epics_data:
        rel = ep.get("legacy_release")
        if not rel:
            continue
        for s in ep.get("stories", []):
            if not s.get("release"):
                _set_story_release(s, rel)
        path = REPO_ROOT / ep["plan_path"]
        text = path.read_text(encoding="utf-8")
        new = re.sub(r"^release:[^\n]*\n", "", text, count=1, flags=re.M)
        if new != text:
            path.write_text(new, encoding="utf-8")
        ep["legacy_release"] = ""
        changed.append(ep["id"])
    return changed


def roadmap_payload() -> dict:
    config = load_release_config()
    return {**config, "horizons": list(HORIZONS)}


def detect_dependency_drift(epics_data: list[dict]) -> list[str]:
    """`depends_on:` entries must name another Story that exists."""
    known = {s["id"] for ep in epics_data for s in ep.get("stories", [])}
    out: list[str] = []
    for ep in epics_data:
        for s in ep.get("stories", []):
            for dep in s.get("depends_on", []):
                if dep == s["id"]:
                    out.append(f"Story {s['id']} lists itself in depends_on")
                elif dep not in known:
                    out.append(f"Story {s['id']} depends_on {dep}, which is not a Story in this repository")
    return out


VERIFICATION_HEADING = "## 5. Human Verification Procedure"


def verification_section(text: str) -> str:
    """The body of a Story's section 5, up to the next top-level section."""
    m = re.search(rf"^{re.escape(VERIFICATION_HEADING)}", text, re.M)  # a line, not an inline mention
    if not m:
        return ""
    section = text[m.end():]
    return re.split(r"^## ", section, maxsplit=1, flags=re.M)[0]


def parse_verification_steps(text: str) -> dict:
    """Section 5 as data for the dashboard: `{"prereqs": [...], "steps": [{"title", "action", "outcome"}]}`.
    Template placeholders (bracketed values) are dropped, so a Story with none yields empty lists (Story 3.4)."""
    section = verification_section(text)
    pre = re.split(r"^### ", section, flags=re.M)
    prereqs: list[str] = []
    for block in pre[1:]:
        head, _, body = block.partition("\n")
        if head.strip().lower().startswith("prerequisites"):
            prereqs = [m.strip() for m in re.findall(r"^[ \t]*[-*][ \t]+(.+)$", body, re.M) if not m.strip().startswith("[")]
    steps: list[dict] = []
    for m in re.finditer(r"^\d+\.[ \t]+(.*?)(?=^\d+\.[ \t]|^### |\Z)", section, re.M | re.S):
        body = m.group(1)
        title = body.split("\n", 1)[0].strip().rstrip(":").replace("**", "").strip()
        got = {}
        for label in ("Action", "Expected Outcome"):
            v = re.search(rf"\*\*{label}\*\*:[ \t]*(.+)$", body, re.M)
            got[label] = v.group(1).strip() if v else ""
        if got["Action"].startswith("[") or got["Expected Outcome"].startswith("["):
            continue
        if got["Action"] or got["Expected Outcome"]:
            steps.append({"title": title, "action": got["Action"], "outcome": got["Expected Outcome"]})
    return {"prereqs": prereqs, "steps": steps}


def has_verification_steps(text: str) -> bool:
    """True when section 5 holds at least one step with a concrete Action and Expected Outcome
    (a bracketed template placeholder does not count)."""
    section = verification_section(text)
    for label in ("Action", "Expected Outcome"):
        values = re.findall(rf"\*\*{label}\*\*:[ \t]*(.+)$", section, re.M)
        if not any(not v.strip().startswith("[") for v in values):
            return False
    return True


def detect_verification_drift(epics_data: list[dict]) -> list[str]:
    """An `in_review` Story is waiting for a person, so it must say how to verify it (Story 1.39)."""
    return [
        f"Story {s['id']} is in_review but '{VERIFICATION_HEADING}' has no concrete steps"
        for ep in epics_data
        for s in ep["stories"]
        if s["status"] == "in_review" and not has_verification_steps(s["content"])
    ]


def _show_at(sha: str, path: str) -> str | None:
    try:
        res = subprocess.run(["git", "show", f"{sha}^:{path}"], cwd=REPO_ROOT, capture_output=True, text=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    return res.stdout


def detect_stale_verification_hints(
    epics_data: list[dict], refs: dict[str, list[tuple[str, str]]] | None, show=_show_at
) -> list[str]:
    """Report-only (Story 1.42): an `in_review` Story whose section 5 is unchanged since its first
    delivery commit and whose section 6 does not say "No changes" may describe a plan the
    implementation has outgrown. Skipped when git history is unavailable."""
    if refs is None:
        return []
    out: list[str] = []
    for ep in epics_data:
        for s in ep["stories"]:
            if s["status"] != "in_review":
                continue
            delivery = [sha for sha, kind in refs.get(s["id"], []) if kind == "delivery"]
            evidence = re.split(r"^## 6\. Delivery & Evidence", s["content"], maxsplit=1, flags=re.M)[-1]
            if not delivery or re.search(r"no changes", evidence, re.I):
                continue
            before = show(delivery[-1], s["path"])  # refs are newest first
            if before is not None and verification_section(before).strip() == verification_section(s["content"]).strip():
                out.append(
                    f"Story {s['id']} is in_review but '{VERIFICATION_HEADING}' is unchanged since its delivery commits "
                    "and 'Test plan vs actual' does not say \"No changes\": re-check the steps against what shipped"
                )
    return out


def collect_all_drift(epics_data: list[dict]) -> list[str]:
    def read(p: Path) -> str:
        return p.read_text(encoding="utf-8") if p.exists() else ""

    status_text = read(STATUS_MD)
    out = detect_drift(epics_data, status_text) if status_text else []
    out += detect_view_drift(epics_data, read(BACKLOG_MD), read(BACKLOG_README))
    out += detect_roadmap_drift(epics_data, read(ROADMAP_MD))
    out += detect_commit_drift(epics_data, parse_story_commit_refs())
    out += detect_dependency_drift(epics_data)
    out += detect_verification_drift(epics_data)
    return out


def status_md_as_of_date() -> str:
    try:
        result = subprocess.run(
            ["git", "log", "-1", "--format=%cd", "--date=short", "--", str(ROADMAP_DIR)],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        date = result.stdout.strip()
        if date:
            return date
    except Exception:
        pass
    return datetime.date.today().isoformat()


def parse_templates() -> dict[str, str]:
    if not TEMPLATES_DIR.exists():
        return {}
    templates: dict[str, str] = {}
    for tf in TEMPLATES_DIR.glob("*.md"):
        if tf.name != "README.md":
            templates[tf.name] = tf.read_text(encoding="utf-8")
    return templates


def detect_project_name() -> str:
    """The `name` in .governance, seeded from the git folder name. Never read from STATUS.md."""
    return governance_stamp.project_name(REPO_ROOT)


def generate(
    epics_data: list[dict],
    prds_data: list[dict],
    design_specs_data: list[dict],
    adrs_data: list[dict],
    templates_data: dict[str, str] | None = None,
    project_name: str | None = None,
    ideas_data: list[dict] | None = None,
) -> str:
    template = TEMPLATE_HTML.read_text(encoding="utf-8")
    template = template.replace("docs/", PATHS.docs.relative_to(REPO_ROOT).as_posix() + "/")
    as_of_date = status_md_as_of_date()
    p_name = project_name or detect_project_name()
    release_config = load_release_config()

    clean_epics = []
    for ep in epics_data:
        item: dict = {
            "id": ep["id"],
            "name": ep["name"],
            "status": ep["status"],
            "plan_rel_link": ep["plan_rel_link"],
            "plan_path": ep["plan_path"],
            "plan_content": ep["plan_content"],
        }
        if ep.get("related_docs"):
            item["related_docs"] = ep["related_docs"]
        if ep.get("note"):
            item["note"] = ep["note"]
        if ep.get("prds"):
            item["prds"] = ep["prds"]
        if ep.get("design_specs"):
            item["design_specs"] = ep["design_specs"]
        if ep.get("adrs"):
            item["adrs"] = ep["adrs"]
        if ep.get("stories"):
            item["stories"] = []
            for s in ep["stories"]:
                effective_target, target_source = resolve_target_branch(s, release_config)
                item["stories"].append({
                    "id": s["id"],
                    "title": s["title"],
                    "type": s.get("type", "story-spec"),
                    "status": s["status"],
                    "done": s["done"],
                    "depends_on": s.get("depends_on", []),
                    "surfaces": s.get("surfaces", []),
                    "design_spec": s.get("design_spec", ""),
                    "release": s.get("release", ""),
                    "branch": s.get("branch", ""),
                    "target_branch": s.get("target_branch", ""),
                    "effective_target_branch": effective_target,
                    "target_branch_source": target_source,
                    "review_url": s.get("review_url", ""),
                    "tracking_sources": s.get("tracking_sources", []),
                    "rank": s.get("rank"),
                    "t": s["t"],
                    "rel_link": s["rel_link"],
                    "path": s["path"],
                    "content": s["content"],
                    "related_docs": s.get("related_docs", []),
                    "verification": s.get("verification") or parse_verification_steps(s["content"]),
                })
        item["horizon"] = effective_horizon(ep)
        item["override"] = ep.get("fm_status") if ep.get("fm_status") in ("archived", "living") else ""
        item["roadmap_status"] = _display_epic_status(ep)
        item["order"] = _epic_effort_order(ep)
        clean_epics.append(item)

    payload = {
        "roadmap": roadmap_payload(),
        "epics": clean_epics,
        "ideas": ideas_data if ideas_data is not None else [],
        "prds": prds_data,
        "design_specs": design_specs_data,
        "adrs": adrs_data,
        "templates": templates_data or {},
        "governance": governance_stamp.governance_info(REPO_ROOT),
        "has_design_md": (REPO_ROOT / "DESIGN.md").exists(),
        "ui_surfaces": governance_stamp.ui_surfaces(REPO_ROOT),
        "source_checkout": str(REPO_ROOT),
    }

    data_json = json.dumps(payload, sort_keys=False, ensure_ascii=False)
    repo_path = str(REPO_ROOT)
    html = (
        template.replace("__AS_OF_DATE__", as_of_date)
        .replace("__PROJECT_NAME__", p_name)
        .replace("__REPO_PATH__", repo_path)
        .replace("__PROJECT_KEY__", project_storage_key(p_name, repo_path))
        .replace("__DATA_JSON__", data_json)
    )
    return html


def project_storage_key(project_name: str, repo_path: str) -> str:
    """Stable per-project token that namespaces the dashboard's browser storage (Story 1.34).

    Name alone is not enough (two checkouts can share a name), so the repository path is mixed in.
    """
    return hashlib.sha1(f"{project_name}\0{repo_path}".encode("utf-8")).hexdigest()[:12]


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Generate docs/dashboard/status-dashboard.html from repository documents and reconcile docs/STATUS.md."
    )
    parser.add_argument(
        "--sync",
        action="store_true",
        help="Reconcile docs/STATUS.md with the canonical story documents on disk.",
    )
    parser.add_argument(
        "--check-only",
        action="store_true",
        help="Only check for drift between disk and docs/STATUS.md, returning non-zero if drift exists.",
    )
    parser.add_argument(
        "--seed-roadmap",
        action="store_true",
        help="Create docs/backlog/ROADMAP.md (starter Releases table and its generated region) if it does not exist. Used by `update-governance`; tags no Epics (see --init-roadmap).",
    )
    parser.add_argument(
        "--init-roadmap",
        action="store_true",
        help="Adopt the Roadmap: create docs/backlog/ROADMAP.md with a starter Releases table if it does not exist, and give every Epic with no horizon or targeted Story its default (in progress: Stories R1, horizon now; completed: Stories R0, past; planned: far, no release).",
    )
    parser.add_argument(
        "--migrate-epic-releases",
        action="store_true",
        help="One-shot: move each Epic's old `release:` onto its Stories (a Release is now set per Story) and remove it from the Epic.",
    )
    parser.add_argument(
        "--name",
        type=str,
        default=None,
        help="Project name for the dashboard header and title (defaults to `name` in .governance, else the git folder name).",
    )
    args = parser.parse_args()

    seeded_roadmap = False
    if (args.init_roadmap or args.seed_roadmap) and not RELEASE_CONFIG.exists():
        RELEASE_CONFIG.parent.mkdir(parents=True, exist_ok=True)
        RELEASE_CONFIG.write_text(json.dumps(default_release_config(), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        seeded_roadmap = True
        print(f"Created {RELEASE_CONFIG.relative_to(REPO_ROOT)} with starter releases.")
    if (args.init_roadmap or args.seed_roadmap) and not ROADMAP_MD.exists():
        ROADMAP_MD.write_text(ROADMAP_STARTER_HEAD, encoding="utf-8")
        seeded_roadmap = True
        print(f"Created {ROADMAP_MD.relative_to(REPO_ROOT)} as a generated view.")

    design_specs_data = parse_design_specs()
    adrs_data = parse_adr_documents()
    prds_data = parse_product_documents()
    ideas_data = parse_idea_documents()
    link_design_spec_prds(design_specs_data, prds_data)
    epics_data = parse_roadmap_documents(design_specs_data, adrs_data, prds_data)
    if seeded_roadmap:
        sync_roadmap_md(epics_data)
    if args.migrate_epic_releases:
        moved = migrate_epic_releases(epics_data)
        print(f"Moved the release of {len(moved)} Epics onto their Stories: {', '.join(moved) or 'none'}.")
        epics_data = parse_roadmap_documents(design_specs_data, adrs_data, prds_data)
    if args.init_roadmap:
        tagged = backfill_roadmap_tags(epics_data)
        if tagged:
            print(f"Set default horizon and Story releases on {len(tagged)} Epics: {', '.join(tagged)}.")
    resolve_related_docs(epics_data, prds_data, design_specs_data, adrs_data, ideas_data)
    templates_data = parse_templates()

    discrepancies = collect_all_drift(epics_data)

    if args.check_only:
        for h in detect_stale_verification_hints(epics_data, parse_story_commit_refs()):
            print(f"Warning: {h}")
        if discrepancies:
            print(f"Drift detected ({len(discrepancies)} discrepancies):")
            for d in discrepancies:
                print(f"  - {d}")
            return 1
        print("Zero drift detected: STATUS.md, BACKLOG.md, and README views match Story specs.")
        return 0

    if args.sync:
        sync_status_md(epics_data)
        sync_derived_views(epics_data)
        sync_roadmap_md(epics_data)
        discrepancies = collect_all_drift(epics_data)

    html = generate(
        epics_data,
        prds_data,
        design_specs_data,
        adrs_data,
        templates_data,
        project_name=args.name,
        ideas_data=ideas_data,
    )
    OUTPUT_HTML.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_HTML.write_text(html, encoding="utf-8")

    total_stories = sum(len(ep["stories"]) for ep in epics_data)
    done_stories = sum(
        sum(1 for s in ep["stories"] if s["done"]) for ep in epics_data
    )
    print(
        f"Wrote {OUTPUT_HTML.relative_to(REPO_ROOT)} from {len(epics_data)} epics ({total_stories} stories), {len(ideas_data)} ideas, {len(prds_data)} PRDs, {len(design_specs_data)} design specs, and {len(adrs_data)} ADRs."
    )

    if discrepancies and not args.sync:
        print(
            f"Notice: {len(discrepancies)} discrepancies between disk and {STATUS_MD.relative_to(REPO_ROOT)}. Run './govern.py sync-status' to synchronize."
        )

    return 0


if __name__ == "__main__":
    sys.exit(main())
