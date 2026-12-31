"""Plan and transactionally apply legacy governance document ID migrations."""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import posixpath
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True

from document_identity import DocumentIdentity, DocumentKind
from document_ids import AllocationError, next_document_id
from governance_paths import GovernancePaths, repository_root
from migrate_directories import execute, rewrite, validate_staged
from workspace_ids import get_workspace_id, new_workspace_id

JOURNAL = ".governance-document-ids-transaction.json"
TYPE_KIND = {
    "epic-plan": DocumentKind.EPIC,
    "story-spec": DocumentKind.STORY,
    "story-issue": DocumentKind.STORY,
    "story-bug": DocumentKind.STORY,
    "adr": DocumentKind.ADR,
    "prd": DocumentKind.PRD,
    "design-spec": DocumentKind.SPEC,
    "ux-design": DocumentKind.UX,
    "handoff": DocumentKind.HANDOFF,
    "pr-report": DocumentKind.PR,
    "idea": DocumentKind.IDEA,
}
NAMESPACED = set(DocumentKind)
ID_PREFIX = {
    DocumentKind.EPIC: "EPIC",
    DocumentKind.STORY: "STORY",
    DocumentKind.ADR: "ADR",
    DocumentKind.PRD: "PRD",
    DocumentKind.SPEC: "SPEC",
    DocumentKind.UX: "UX",
    DocumentKind.HANDOFF: "HANDOFF",
    DocumentKind.PR: "PR",
    DocumentKind.IDEA: "IDEA",
}
GENERATED = {"STATUS.md", "ROADMAP.md", "status-dashboard.html"}
PROTECTED = {"templates", "architecture", "user-guides"}
FRONTMATTER = re.compile(r"\A---\s*\n(?P<yaml>.*?)\n---(?:\n|\Z)", re.S)


def _frontmatter(text: str) -> tuple[dict[str, str], str]:
    match = FRONTMATTER.match(text)
    if not match:
        return {}, ""
    values: dict[str, str] = {}
    for line in match.group("yaml").splitlines():
        field = re.match(r"^([A-Za-z_][A-Za-z0-9_-]*):\s*(.*?)\s*$", line)
        if field:
            values[field.group(1)] = field.group(2).strip().strip("\"'")
    return values, match.group(0)


def _workspace(root: Path, proposed: str | None = None) -> tuple[str, str | None]:
    try:
        existing = get_workspace_id(root)
    except (OSError, subprocess.CalledProcessError) as error:
        raise ValueError("Document ID migration requires a readable Git repository and workspace ID file") from error
    if existing is not None:
        if proposed is not None and proposed != existing:
            raise ValueError(
                f"Reviewed migration report is stale: workspace ID changed from {proposed} to {existing}; preview again"
            )
        return existing, existing
    if proposed is not None and not re.fullmatch(r"[0-9a-f]{6}", proposed):
        raise ValueError("Reviewed migration report has an invalid proposed workspace ID")
    return proposed or new_workspace_id(), None


def _slug(value: str) -> str:
    value = value.casefold().strip()
    value = re.sub(r"[^a-z0-9]+", "-", value).strip("-")
    if not value:
        raise ValueError("Cannot derive a safe lowercase slug")
    return value


def _sequence_from_legacy(kind: DocumentKind, value: str) -> tuple[int | None, str | None, str]:
    """Return sequence, workspace token, and slug from an identity or legacy stem."""
    raw = Path(value).name
    if raw.lower().endswith(".md"):
        raw = raw[:-3]
    if kind is DocumentKind.HANDOFF and (m := re.fullmatch(r"HANDOFF-EPIC-(?:([0-9a-f]{6})-)?(\d+)(?:-(.*))?", raw, re.I)):
        seq = int(m.group(2))
        return seq, m.group(1).lower() if m.group(1) else None, _slug(m.group(3) or f"epic-{seq}")
    try:
        identity = DocumentIdentity.parse(raw)
        if identity.kind is kind:
            if kind is DocumentKind.STORY:
                return identity.sequence, identity.effective_workspace_id, identity.slug or ""
            return identity.sequence, identity.workspace_id, identity.slug or ""
    except ValueError:
        pass
    prefix = ID_PREFIX[kind]
    if kind is DocumentKind.ADR and (m := re.fullmatch(r"(\d+)(?:-(.*))?", raw)):
        return int(m.group(1)), None, _slug(m.group(2) or f"adr-{m.group(1)}")
    if raw.upper().startswith(prefix + "-"):
        suffix = raw[len(prefix) + 1:]
        # Historic unnumbered SPEC/UX/HANDOFF/PR/IDEA names have no sequence to preserve.
        if kind in {DocumentKind.SPEC, DocumentKind.UX, DocumentKind.HANDOFF, DocumentKind.PR, DocumentKind.IDEA}:
            return None, None, _slug(suffix)
    return None, None, ""


def _record(root: Path, file: Path, workspace: str) -> dict:
    text = file.read_text(encoding="utf-8")
    fm, _ = _frontmatter(text)
    kind = TYPE_KIND.get(fm.get("type", "").casefold())
    if kind is None:
        raise ValueError(f"Unsupported governed document type in {file.relative_to(root)}")
    stem = file.stem
    parsed_seq, parsed_ws, parsed_slug = _sequence_from_legacy(kind, stem)
    id_seq, id_ws, id_slug = _sequence_from_legacy(kind, fm.get("id", "")) if fm.get("id") else (None, None, "")
    if parsed_seq is not None and id_seq is not None and parsed_seq != id_seq:
        raise ValueError(f"Filename/frontmatter sequence mismatch: {file.relative_to(root)}")
    sequence = parsed_seq if parsed_seq is not None else id_seq
    if sequence is None and kind is DocumentKind.STORY:
        # Story ID often carries only the Epic/Story pair and is parsed above.
        raise ValueError(f"Story identity has no numeric sequence: {file.relative_to(root)}")
    slug = parsed_slug or id_slug or _slug(stem)
    current_ws = parsed_ws or id_ws
    if kind is DocumentKind.STORY:
        identity = DocumentIdentity.parse(fm.get("id", stem), slug=slug)
        parent_num = identity.parent.sequence if identity.parent else None
        epic_id = fm.get("epic_id", "")
        epic_workspace = None
        if epic_id:
            try:
                epic_identity = DocumentIdentity.parse(epic_id)
            except ValueError:
                raise ValueError(f"Unresolved Story epic_id {epic_id!r} in {file.relative_to(root)}") from None
            if epic_identity.kind is not DocumentKind.EPIC or epic_identity.sequence != parent_num:
                raise ValueError(f"Story Epic relationship is inconsistent in {file.relative_to(root)}")
            epic_workspace = epic_identity.workspace_id
        shared_padded = current_ws is None and _is_shared_padded_story(file)
        identity_workspace = current_ws if current_ws is not None or shared_padded else epic_workspace
        current_ws = current_ws if current_ws is not None or shared_padded else epic_workspace
        identity = DocumentIdentity(DocumentKind.STORY, sequence, slug,
                                    parent=DocumentIdentity(DocumentKind.EPIC, parent_num, "", workspace_id=epic_workspace or identity_workspace),
                                    workspace_id=identity_workspace,
                                    origin_workspace_id=fm.get("origin_workspace_id") or None)
    elif sequence is not None:
        identity = DocumentIdentity(kind, sequence, slug, workspace_id=current_ws,
                                    origin_workspace_id=fm.get("origin_workspace_id") or None)
    else:
        identity = None
    return {"source": file, "fm": fm, "text": text, "kind": kind,
            "identity": identity, "sequence": sequence, "workspace": current_ws,
            "slug": slug, "id": fm.get("id", "")}


def _is_shared_padded_story(file: Path) -> bool:
    return bool(re.fullmatch(r"STORY-\d{4}\.\d{4}-.+", file.stem, re.I))


def _canonical_filename(record: dict, workspace: str, epic_workspace: str | None = None,
                        reset_workspace: bool = False) -> tuple[str, str]:
    kind: DocumentKind = record["kind"]
    identity: DocumentIdentity | None = record["identity"]
    if identity is None:
        raise ValueError(f"No sequence allocated for {record['source']}")
    if kind in NAMESPACED:
        if kind is DocumentKind.STORY:
            ws = workspace if reset_workspace and not _is_shared_padded_story(record["source"]) else identity.workspace_id
            if ws is None and not _is_shared_padded_story(record["source"]):
                ws = epic_workspace or workspace
            parent = DocumentIdentity(DocumentKind.EPIC, identity.parent.sequence, "", workspace_id=ws)
            identity = DocumentIdentity(kind, identity.sequence, record["slug"], parent=parent,
                                        workspace_id=ws, origin_workspace_id=identity.origin_workspace_id)
            target_id = identity.to_workspace_id(ws) if ws else identity.to_shared_id()
            target_name = identity.to_filename(workspace=bool(ws))
        else:
            ws = workspace if reset_workspace else identity.workspace_id or workspace
            identity = DocumentIdentity(kind, identity.sequence, record["slug"], workspace_id=ws,
                                        origin_workspace_id=identity.origin_workspace_id)
            target_id = identity.to_workspace_id(ws)
            target_name = identity.to_filename(workspace=True)
    else:
        target_id = identity.to_shared_id()
        target_name = identity.to_filename(workspace=False)
    return target_id, target_name


def _discover(root: Path, paths: GovernancePaths) -> list[Path]:
    found = []
    for file in paths.docs.rglob("*.md"):
        rel = file.relative_to(paths.docs)
        if file.name in GENERATED or any(part in PROTECTED for part in rel.parts):
            continue
        if rel.parts and rel.parts[0] == "dashboard":
            continue
        text = file.read_text(encoding="utf-8")
        fm, _ = _frontmatter(text)
        if fm.get("type", "").casefold() in TYPE_KIND:
            found.append(file)
    return sorted(found, key=lambda path: path.relative_to(root).as_posix().casefold())


def _canonical(record: dict, target_path: Path, target_id: str) -> bool:
    source = record["source"]
    if source != target_path or record["id"] != target_id:
        return False
    return True


def _replace_id_values(text: str, aliases: dict[str, str]) -> str:
    for old in sorted(aliases, key=len, reverse=True):
        new = aliases[old]
        if old == new:
            continue
        pattern = re.compile(rf"(?<![A-Za-z0-9_.-]){re.escape(old)}(?![A-Za-z0-9_.-])", re.I)
        text = pattern.sub(lambda _: new, text)
    return text


def _replace_filename_token(text: str, source_name: str, destination_name: str) -> str:
    """Replace a filename as a whole token, never as another filename's suffix."""
    pattern = re.compile(
        rf"(?<![A-Za-z0-9_.-]){re.escape(source_name)}(?![A-Za-z0-9_.-])"
    )
    return pattern.sub(destination_name, text)


def _deduplicate_index_rows(text: str, index_file: Path) -> str:
    seen: set[str] = set()
    result = []
    for line in text.splitlines(keepends=True):
        link = re.search(r"\]\(([^)#?]+)(?:[#?][^)]*)?\)", line)
        if line.lstrip().startswith("|") and link:
            target = link.group(1).strip("<>")
            normalized = posixpath.normpath(posixpath.join(index_file.parent.as_posix(), target))
            if normalized in seen:
                continue
            seen.add(normalized)
        result.append(line)
    return "".join(result)


def _coordinate(identity: DocumentIdentity) -> tuple[str, int, int | None]:
    return (identity.kind.value, identity.parent.sequence if identity.parent else identity.sequence,
            identity.sequence if identity.kind is DocumentKind.STORY else None)


def _ambiguous_short_references(records: list[dict], indexes: list[Path], root: Path) -> list[str]:
    candidates: dict[tuple[str, int, int | None], set[str]] = {}
    for record in records:
        identity = record.get("identity")
        if identity is not None:
            candidates.setdefault(_coordinate(identity), set()).add(record.get("new_id", ""))
    patterns = (
        (re.compile(r"\bStory\s+((?:[0-9a-f]{6}-)?\d+\.\d+)\b", re.I), lambda value: "STORY-" + value),
        (re.compile(r"\bEpic-((?:[0-9a-f]{6}-)?\d+)\b", re.I), lambda value: "EPIC-" + value),
        (re.compile(r"\bADR-((?:[0-9a-f]{6}-)?\d+)\b", re.I), lambda value: "ADR-" + value),
    )
    unresolved = []
    files = [record["source"] for record in records] + indexes
    for file in files:
        text = file.read_text(encoding="utf-8")
        for pattern, render in patterns:
            for match in pattern.finditer(text):
                raw = render(match.group(1))
                try:
                    identity = DocumentIdentity.parse(raw)
                except ValueError:
                    continue
                matches = candidates.get(_coordinate(identity), set())
                if len(matches) > 1:
                    unresolved.append(
                        f"Ambiguous shorthand reference {match.group(0)!r} in {file.relative_to(root)} resolves to {', '.join(sorted(matches))}"
                    )
    return unresolved


def _frontmatter_updates(text: str, target_id: str, epic_id: str | None,
                         kind: DocumentKind, title: str) -> str:
    match = FRONTMATTER.match(text)
    if not match:
        return text
    header = match.group(0)
    header = re.sub(r"(?m)^id:\s*.*$", f'id: "{target_id}"', header, count=1)
    identity = DocumentIdentity.parse(target_id)
    origin = re.search(r"(?m)^origin_workspace_id:\s*.*$", header)
    if identity.effective_workspace_id:
        if not origin:
            header = header.replace("\n---", f'\norigin_workspace_id: "{identity.effective_workspace_id}"\n---', 1)
    if epic_id:
        header = re.sub(r"(?m)^epic_id:\s*.*$", f'epic_id: "{epic_id}"', header, count=1)
    text = header + text[match.end():]
    if kind in {DocumentKind.EPIC, DocumentKind.STORY}:
        workspace = identity.effective_workspace_id
        if kind is DocumentKind.EPIC:
            label = f"{workspace + '-' if workspace else ''}{identity.sequence:04d}"
            text = re.sub(r"(?m)^# Epic .*?$", lambda _: f"# Epic {label} — {title}", text, count=1)
        else:
            label = f"{workspace + '-' if workspace else ''}{identity.parent.sequence:04d}.{identity.sequence:04d}"
            epic_label = f"{workspace + '-' if workspace else ''}{identity.parent.sequence:04d}"
            text = re.sub(r"(?m)^# Story .*?$", lambda _: f"# Story {label} — {title}", text, count=1)
            text = re.sub(r"(?m)^(> \*\*Parent Epic:\*\* \[Epic )[^ —]+",
                          lambda match: match.group(1) + epic_label, text, count=1)
    return text


def plan(root: Path, proposed_workspace_id: str | None = None,
         workspace_was_initialized: bool | None = None) -> dict:
    root = root.resolve()
    paths = GovernancePaths.load(root)
    workspace, existing_workspace = _workspace(root, proposed_workspace_id)
    planned_workspace_initialized = (
        existing_workspace is not None if workspace_was_initialized is None else workspace_was_initialized
    )
    reset_workspace = not planned_workspace_initialized
    records = [_record(root, file, workspace) for file in _discover(root, paths)]
    unresolved: list[str] = []

    # Allocate sequences deterministically for historical prefix-only IDs that never had a number.
    for kind in (DocumentKind.SPEC, DocumentKind.UX, DocumentKind.HANDOFF, DocumentKind.PR, DocumentKind.IDEA):
        missing = [record for record in records if record["kind"] is kind and record["identity"] is None]
        if missing:
            try:
                sequence = next_document_id(root, paths.docs, ID_PREFIX[kind])
            except AllocationError as error:
                unresolved.append(str(error))
                continue
            for record in missing:
                record["sequence"] = sequence
                sequence += 1
                record["identity"] = DocumentIdentity(kind, record["sequence"], record["slug"])

    epic_records = [record for record in records if record["kind"] is DocumentKind.EPIC]
    for record in epic_records:
        if record["identity"] is None:
            unresolved.append(f"Epic has no numeric identity: {record['source'].relative_to(root)}")
            continue
        record["new_id"], record["new_name"] = _canonical_filename(
            record, workspace, reset_workspace=reset_workspace
        )
        old_dir = record["source"].parent
        slug = record["slug"]
        epic_workspace = workspace if reset_workspace else record["workspace"] or workspace
        new_dir = old_dir.parent / f"epic-{epic_workspace}-{record['sequence']:04d}-{_slug(slug)}"
        record["new_dir"] = new_dir
        record["destination"] = new_dir / record["new_name"]
        if new_dir.exists() and new_dir != old_dir:
            unresolved.append(f"Destination Epic directory already exists: {new_dir.relative_to(root)}")

    epic_by_seq: dict[tuple[int, str | None], list[dict]] = {}
    for epic in epic_records:
        if epic.get("identity"):
            epic_by_seq.setdefault((epic["sequence"], epic["workspace"]), []).append(epic)
            epic_by_seq.setdefault((epic["sequence"], None), []).append(epic)

    for record in records:
        if record["kind"] is DocumentKind.EPIC:
            continue
        if record["identity"] is None:
            unresolved.append(f"Document has no numeric identity: {record['source'].relative_to(root)}")
            continue
        epic_workspace = None
        if record["kind"] is DocumentKind.STORY:
            parent_seq = record["identity"].parent.sequence
            candidates = [epic for epic in epic_records if epic.get("sequence") == parent_seq and
                          (record["workspace"] is None or epic.get("workspace") in {None, record["workspace"]})]
            parent_dir_candidates = [epic for epic in epic_records if record["source"].is_relative_to(epic["source"].parent)]
            if len(parent_dir_candidates) == 1:
                candidates = parent_dir_candidates
            if len(candidates) != 1:
                unresolved.append(f"Story parent Epic is ambiguous or missing: {record['source'].relative_to(root)}")
                continue
            epic_workspace = candidates[0]["new_id"].split("-")[1]
        record["new_id"], record["new_name"] = _canonical_filename(
            record, workspace, epic_workspace, reset_workspace
        )
        destination_parent = record["source"].parent
        for epic in epic_records:
            if epic.get("new_dir") and record["source"].is_relative_to(epic["source"].parent):
                destination_parent = epic["new_dir"] / record["source"].parent.relative_to(epic["source"].parent)
                break
        record["destination"] = destination_parent / record["new_name"]

    path_moves: dict[Path, Path] = {}
    id_aliases: dict[str, set[str]] = {}
    id_map: dict[str, str] = {}
    for record in records:
        if "destination" not in record:
            continue
        if record["source"] != record["destination"]:
            path_moves[record["source"]] = record["destination"]
        if record["kind"] is DocumentKind.EPIC and record["source"].parent != record["new_dir"]:
            path_moves[record["source"].parent] = record["new_dir"]
        aliases = {record["id"]}
        if record["identity"]:
            aliases.add(record["identity"].to_shared_id())
            if record["identity"].effective_workspace_id:
                aliases.add(record["identity"].to_workspace_id())
        for alias in filter(None, aliases):
            id_aliases.setdefault(alias, set()).add(record["new_id"])
    for alias, targets in id_aliases.items():
        if len(targets) > 1:
            unresolved.append(f"Ambiguous document ID reference {alias!r} maps to {', '.join(sorted(targets))}")
        else:
            id_map[alias] = next(iter(targets))
    unresolved.extend(_ambiguous_short_references(records, [], root))

    destinations: dict[Path, Path] = {}
    id_destinations: dict[tuple[str, str], Path] = {}
    for record in records:
        destination = record.get("destination")
        if destination is None:
            continue
        if destination in destinations and destinations[destination] != record["source"]:
            unresolved.append(f"Destination path collision: {destination.relative_to(root)}")
        destinations[destination] = record["source"]
        key = (record["kind"].value, record["new_id"])
        if key in id_destinations and id_destinations[key] != record["source"]:
            message = f"Destination ID collision: {record['new_id']}"
            if record["kind"] is DocumentKind.HANDOFF:
                message += (". Give each archived handoff a unique numeric HANDOFF identity in both its filename and frontmatter "
                            "(for example HANDOFF-0001-<slug>), then rerun the preview; no files were changed.")
            unresolved.append(message)
        id_destinations[key] = record["source"]
        if destination.exists() and destination != record["source"]:
            unresolved.append(f"Destination already exists: {destination.relative_to(root)}")

    # Index pages carry links and visible filenames but are not numbered documents themselves.
    index_files = []
    for file in paths.docs.rglob("README.md"):
        if any(part in PROTECTED for part in file.relative_to(paths.docs).parts):
            continue
        text = file.read_text(encoding="utf-8")
        if "Index Level:" in text or file.parent == paths.docs:
            index_files.append(file)

    index_destinations: dict[Path, Path] = {}
    for source in index_files:
        destination = source
        for epic in epic_records:
            if epic.get("new_dir") and source.is_relative_to(epic["source"].parent):
                destination = epic["new_dir"] / source.relative_to(epic["source"].parent)
                break
        index_destinations[source] = destination
        if destination != source:
            path_moves[source] = destination

    unresolved.extend(_ambiguous_short_references(records, index_files, root))
    unresolved = sorted(set(unresolved))

    operations = []
    for record in records:
        source = record["source"]
        if "destination" not in record:
            continue
        destination = record["destination"]
        target_epic_id = None
        if record["kind"] is DocumentKind.STORY:
            parent_seq = record["identity"].parent.sequence
            parent = next((epic for epic in epic_records if epic.get("sequence") == parent_seq and
                           (record["workspace"] is None or epic.get("workspace") in {None, record["workspace"]}) and
                           source.is_relative_to(epic["source"].parent)), None)
            if parent is None:
                parent = next((epic for epic in epic_records if epic.get("sequence") == parent_seq), None)
            if parent:
                target_epic_id = parent["new_id"]
        text = record["text"]
        text = rewrite(text, source, destination, path_moves, root)
        text = _replace_id_values(text, id_map)
        # A design spec can be the suffix of another document filename; match
        # complete filename tokens so links to that other document stay intact.
        text = _replace_filename_token(text, source.name, destination.name)
        text = _frontmatter_updates(text, record["new_id"], target_epic_id,
                                    record["kind"], record["fm"].get("title", ""))
        after = text.encode("utf-8")
        before = source.read_bytes()
        if source != destination or before != after:
            operations.append({"source": source.relative_to(root).as_posix(),
                               "destination": destination.relative_to(root).as_posix(),
                               "before": base64.b64encode(before).decode(),
                               "after": base64.b64encode(after).decode(),
                               "ownership": "document identity migration"})

    for source in index_files:
        destination = index_destinations[source]
        text = source.read_text(encoding="utf-8")
        changed = rewrite(text, source, destination, path_moves, root)
        changed = _replace_id_values(changed, id_map)
        for record in records:
            changed = _replace_filename_token(
                changed, record["source"].name, record.get("new_name", record["source"].name)
            )
        changed = _deduplicate_index_rows(changed, destination)
        if changed != text or destination != source:
            operations.append({"source": source.relative_to(root).as_posix(),
                               "destination": destination.relative_to(root).as_posix(),
                               "before": base64.b64encode(source.read_bytes()).decode(),
                               "after": base64.b64encode(changed.encode()).decode(),
                               "ownership": "document identity index references"})

    mappings = [{"source_path": record["source"].relative_to(root).as_posix(),
                 "source_id": record["id"],
                 "destination_path": record.get("destination", record["source"]).relative_to(root).as_posix(),
                 "destination_id": record.get("new_id", record["id"]),
                 "type": record["kind"].value}
                for record in records]
    return {"state": "planned", "workspace_id": workspace,
            "workspace_identity": {"before": existing_workspace, "value": workspace,
                                   "planned_before": planned_workspace_initialized,
                                   "state": "pending" if existing_workspace is None else "present"},
            "mappings": mappings, "unresolved_references": sorted(set(unresolved)),
            "operations": operations, "ambiguous": sorted(set(unresolved)), "done": []}


def _public_report(transaction: dict, outcome: str) -> dict:
    return {"state": outcome, "workspace_id": transaction.get("workspace_id"),
            "workspace_id_was_initialized": transaction.get("workspace_identity", {}).get("planned_before"),
            "mappings": transaction.get("mappings", []),
            "unresolved_references": transaction.get("unresolved_references", []),
            "operations": [{"source": op["source"], "destination": op["destination"],
                            "sha256_before": hashlib.sha256(base64.b64decode(op["before"])).hexdigest(),
                            "sha256_after": hashlib.sha256(base64.b64decode(op["after"])).hexdigest(),
                            "ownership": op.get("ownership", "document identity migration")}
                           for op in transaction.get("operations", [])]}


def _write_report(path: str, report: dict, root: Path) -> None:
    output = Path(path)
    if not output.is_absolute():
        output = root / output
    output.parent.mkdir(parents=True, exist_ok=True)
    temp = output.with_name("." + output.name + ".tmp")
    temp.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    os.replace(temp, output)


def _post_migration_checks(root: Path) -> None:
    for command in (["sync-docs", "--status", "all"], ["sync-status"], ["dashboard"], ["lint-docs"]):
        result = subprocess.run([sys.executable, str(root / "govern.py"), *command],
                                cwd=root, text=True, capture_output=True)
        if result.returncode:
            raise RuntimeError(f"Post-migration {command[0]} failed: {result.stdout}{result.stderr}")


def _refresh_generated_views(root: Path) -> None:
    for command in (["sync-status"], ["dashboard"]):
        result = subprocess.run([sys.executable, str(root / "govern.py"), *command],
                                cwd=root, text=True, capture_output=True)
        if result.returncode:
            raise RuntimeError(f"Migration rollback view refresh {command[0]} failed: {result.stdout}{result.stderr}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Preview or transactionally migrate governed document IDs.")
    parser.add_argument("--apply", action="store_true", help="Apply the reviewed migration plan")
    parser.add_argument("--report", help="Write the mapping and outcome as JSON")
    recovery = parser.add_mutually_exclusive_group()
    recovery.add_argument("--resume", action="store_true", help="Resume an interrupted migration")
    recovery.add_argument("--rollback", action="store_true", help="Roll back an interrupted migration")
    args = parser.parse_args(argv)
    root = repository_root(Path(__file__))
    journal = root / JOURNAL
    try:
        if args.resume or args.rollback:
            if not args.apply:
                raise ValueError("Recovery requires --apply")
            transaction = json.loads(journal.read_text(encoding="utf-8"))
            execute(root, transaction, args.rollback, JOURNAL)
            if not args.rollback:
                try:
                    _post_migration_checks(root)
                except RuntimeError:
                    execute(root, transaction, True, JOURNAL)
                    journal.unlink(missing_ok=True)
                    _refresh_generated_views(root)
                    raise
            journal.unlink(missing_ok=True)
            print("Migration recovery completed" if args.resume else "Migration rolled back")
            return 0

        report_path = None
        reviewed = None
        proposed_workspace_id = None
        if args.apply and args.report:
            report_path = Path(args.report)
            if not report_path.is_absolute():
                report_path = root / report_path
            if report_path.is_symlink():
                raise ValueError("Migration report must not be a symlink")
            if report_path.exists():
                reviewed = json.loads(report_path.read_text(encoding="utf-8"))
                if (reviewed.get("state") != "planned" or
                    not isinstance(reviewed.get("workspace_id_was_initialized"), bool) or not re.fullmatch(
                    r"[0-9a-f]{6}", str(reviewed.get("workspace_id", ""))
                )):
                    raise ValueError("Reviewed report is stale or has no valid proposed workspace ID")
                proposed_workspace_id = reviewed["workspace_id"]
                current_workspace_id = get_workspace_id(root)
                if current_workspace_id is not None and current_workspace_id != proposed_workspace_id:
                    raise ValueError(
                        f"Reviewed migration report is stale: workspace ID changed from {proposed_workspace_id} "
                        f"to {current_workspace_id}; preview again"
                    )

        transaction = plan(
            root,
            proposed_workspace_id=proposed_workspace_id,
            workspace_was_initialized=(reviewed.get("workspace_id_was_initialized") if reviewed else None),
        )
        if not transaction["unresolved_references"]:
            validate_staged(root, transaction, lint=True)
        report = _public_report(transaction, "planned")
        if args.apply and args.report:
            if reviewed is not None:
                if reviewed != report:
                    raise ValueError("Reviewed report is stale or does not match the current plan; no files were changed")
            else:
                _write_report(args.report, report, root)
        elif args.report:
            _write_report(args.report, report, root)
        print(json.dumps(report, indent=2, sort_keys=True))
        if transaction["unresolved_references"]:
            if args.apply:
                raise ValueError("Resolve every ambiguity before applying; no files were changed")
            return 0
        workspace_identity = transaction.get("workspace_identity", {})
        if args.apply and (transaction["operations"] or workspace_identity.get("before") is None):
            if journal.exists():
                raise ValueError(f"Existing transaction {JOURNAL}; use --resume or --rollback with --apply")
            execute(root, transaction, journal_name=JOURNAL)
            try:
                _post_migration_checks(root)
            except RuntimeError:
                execute(root, transaction, True, JOURNAL)
                journal.unlink(missing_ok=True)
                _refresh_generated_views(root)
                raise
            journal.unlink(missing_ok=True)
            report["state"] = "applied"
            if args.report:
                _write_report(args.report, report, root)
        elif args.apply:
            report["state"] = "no_changes"
            if args.report:
                _write_report(args.report, report, root)
        return 0
    except (ValueError, OSError, RuntimeError, json.JSONDecodeError) as error:
        print(f"Document ID migration refused: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
