"""Resolve proven numbered document ID collisions after shared documents arrive."""
from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

from document_identity import DocumentIdentity, DocumentKind, IdentityMatch, resolve_document_collision
from document_ids import next_document_id


@dataclass(frozen=True)
class ResolutionEvent:
    outcome: str
    message: str


PREFIX = {kind: kind.value for kind in DocumentKind}


def _origin(text: str) -> str | None:
    match = re.search(r"(?m)^origin_workspace_id:\s*[\"']?([0-9a-f]{6})[\"']?\s*$", text, re.I)
    return match.group(1).lower() if match else None


def _set_id(text: str, old: str, new: str) -> str:
    return re.sub(r"(?m)^id:\s*[\"']?" + re.escape(old) + r"[\"']?\s*$", f'id: "{new}"', text, count=1)


def _replace_reference(text: str, old: str, new: str) -> str:
    return re.sub(re.escape(old) + r"(?![A-Za-z0-9.])", lambda _m: new, text)


def _identity(path: Path, content: str) -> DocumentIdentity | None:
    if not re.match(r"^(EPIC|STORY|ADR|PRD|SPEC|UX|HANDOFF|PR|IDEA)-", path.name, re.I):
        return None
    fm_id = re.search(r"(?m)^id:\s*[\"']?([^\"'\s]+)[\"']?\s*$", content)
    try:
        parsed = DocumentIdentity.parse(fm_id.group(1) if fm_id else path.name,
                                        origin_workspace_id=_origin(content))
    except ValueError:
        return None
    # The filename is the authoritative local/shared form; frontmatter IDs can
    # contain a shared reference while a working copy is workspace-qualified.
    try:
        filename_identity = DocumentIdentity.parse(path.name, origin_workspace_id=_origin(content))
    except ValueError:
        filename_identity = None
    if filename_identity and filename_identity.kind is not parsed.kind:
        raise ValueError(f"Filename/frontmatter document types differ: {path.name}")
    if filename_identity:
        return DocumentIdentity(parsed.kind, parsed.sequence, parsed.slug or filename_identity.slug,
                                parsed.parent, filename_identity.workspace_id,
                                parsed.origin_workspace_id or filename_identity.origin_workspace_id)
    return parsed


def _reference_forms(identity: DocumentIdentity) -> set[str]:
    shared = identity.to_shared_id()
    forms = {shared}
    if identity.effective_workspace_id:
        forms.add(identity.to_workspace_id())
    if identity.kind is DocumentKind.STORY:
        forms.update({f"STORY-{identity.parent.sequence}.{identity.sequence}",
                      f"STORY-{identity.parent.sequence:04d}.{identity.sequence:04d}",
                      f"STORY-{identity.effective_workspace_id}-{identity.parent.sequence}.{identity.sequence}",
                      f"STORY-{identity.effective_workspace_id}-{identity.parent.sequence:04d}.{identity.sequence:04d}"})
    return forms


def _reference_form_target(old: str, before: DocumentIdentity,
                           after: DocumentIdentity, new_id: str) -> str:
    if old in {before.to_shared_id(), before.to_workspace_id()}:
        return new_id
    if before.kind is DocumentKind.STORY:
        ws_prefix = f"STORY-{before.effective_workspace_id}-"
        if old.startswith(ws_prefix):
            middle = old[len(ws_prefix):]
            if "." in middle:
                epic, _sequence = middle.split(".", 1)
                return f"STORY-{after.effective_workspace_id}-{epic}.{after.sequence:04d}" if len(_sequence) == 4 else f"STORY-{after.effective_workspace_id}-{epic}.{after.sequence}"
        if old.startswith("STORY-"):
            middle = old[len("STORY-"):]
            if "." in middle:
                epic, sequence = middle.split(".", 1)
                return f"STORY-{epic}.{after.sequence:04d}" if len(sequence) == 4 else f"STORY-{epic}.{after.sequence}"
    return old.replace(before.to_shared_id(), after.to_shared_id())


def resolve_document_collisions(root: Path, docs_root: Path) -> list[ResolutionEvent]:
    """Resolve only same-kind, same-coordinate pairs with sufficient provenance.

    All writes are planned before application and the original bytes are restored
    if any file operation fails.
    """
    root, docs_root = root.resolve(), docs_root.resolve()
    files: list[tuple[Path, DocumentIdentity, str]] = []
    all_markdown = [path for path in sorted(docs_root.rglob("*.md"))
                    if path.is_file() and not path.is_symlink()]
    contents: dict[Path, str] = {}
    for path in all_markdown:
        content = path.read_text(encoding="utf-8")
        contents[path] = content
        identity = _identity(path, content)
        if identity:
            match = re.search(r"(?m)^id:\s*[\"']?([^\"'\s]+)[\"']?\s*$", content)
            if match:
                frontmatter_identity = DocumentIdentity.parse(match.group(1), origin_workspace_id=_origin(content))
                filename_identity = DocumentIdentity.parse(path.name, origin_workspace_id=_origin(content))
                if (frontmatter_identity.kind is filename_identity.kind
                        and not frontmatter_identity.same_shared_number(filename_identity)):
                    raise ValueError(f"Filename/frontmatter identity mismatch: {path.relative_to(root)}")
            files.append((path, identity, content))
        elif (path.parent.name != "templates" and "TEMPLATE" not in path.name.upper()
              and re.match(r"^(EPIC|STORY|ADR|PRD|SPEC|UX|HANDOFF|PR|IDEA)-", path.name, re.I)):
            raise ValueError(f"Malformed numbered document identity: {path.relative_to(root)}")

    events: list[ResolutionEvent] = []
    operations: dict[Path, str | None] = {}
    occupied: dict[tuple[DocumentKind, int], set[int]] = {}
    current_ids: dict[tuple[DocumentKind, int, int | None], Path] = {}
    for _, identity, _ in files:
        occupied.setdefault((identity.kind, identity.parent.sequence if identity.parent else 0), set()).add(identity.sequence)
    for path, identity, _ in files:
        workspace = identity.workspace_id
        key = (identity.kind, identity.sequence, identity.parent.sequence if identity.parent else None)
        duplicate_key = (*key, workspace)
        previous = current_ids.get(duplicate_key)
        if previous:
            raise ValueError(
                f"Duplicate {identity.kind.value} identity at {previous.relative_to(root)} and {path.relative_to(root)}"
            )
        current_ids[duplicate_key] = path

    handled: set[Path] = set()
    for shared_path, shared, shared_content in files:
        if shared.workspace_id is not None or shared_path in handled:
            continue
        locals_ = [(p, i, c) for p, i, c in files if p not in handled and i.workspace_id is not None
                   and i.kind is shared.kind and i.same_shared_number(shared)]
        for local_path, local, local_content in locals_:
            match = local.compare(shared)
            if match is IdentityMatch.SAME_WORKSPACE_ID:
                local_id, shared_id = local.to_workspace_id(), shared.to_shared_id()
                normalized = _replace_reference(_set_id(shared_content, shared_id, local_id), shared_id, local_id)
                if normalized == local_content:
                    operations[shared_path] = None
                    for p, content in contents.items():
                        if p not in {local_path, shared_path}:
                            changed = _replace_reference(content, shared_id, local_id)
                            if changed != content:
                                operations[p] = changed
                    events.append(ResolutionEvent("same-document", f"Collapsed returning {shared.kind.value} {shared_id} into {local_id}; its sequence did not change."))
                else:
                    events.append(ResolutionEvent("same-document-needs-merge", f"{local_id} and {shared_id} share an origin but differ in content; no ID changed."))
                handled.add(local_path)
                continue
            if match in {IdentityMatch.AMBIGUOUS, IdentityMatch.SAME_DOCUMENT_CANDIDATE}:
                events.append(ResolutionEvent("review", f"Cannot prove whether {shared_path.relative_to(root)} and {local_path.relative_to(root)} are the same document; no changes made."))
                handled.add(local_path)
                continue
            if match is not IdentityMatch.NUMBER_COLLISION:
                continue

            prefix = PREFIX[local.kind]
            parent_epic = (local.effective_workspace_id, local.parent.sequence) if local.kind is DocumentKind.STORY else None
            next_number = next_document_id(root, docs_root, prefix, parent_epic=parent_epic)
            updated = local.with_sequence(next_number)
            old_id, new_id = local.to_workspace_id(), updated.to_workspace_id()
            epic_old_dir = local_path.parent if local.kind is DocumentKind.EPIC else None
            epic_new_dir = None
            if epic_old_dir:
                slug_match = re.match(r"^epic-(?:[0-9a-f]{6}-)?\d{1,4}-(.+)$", epic_old_dir.name, re.I)
                epic_slug = slug_match.group(1) if slug_match else local.slug.casefold()
                epic_new_dir = epic_old_dir.parent / f"epic-{local.effective_workspace_id}-{next_number:04d}-{epic_slug}"
                if epic_new_dir.exists() and epic_new_dir != epic_old_dir:
                    raise ValueError(f"Refusing Epic collision resolution; destination directory already exists: {epic_new_dir}")
                destination = epic_new_dir / updated.to_filename()
            else:
                destination = local_path.with_name(updated.to_filename())
            if destination.exists() or destination in operations:
                raise ValueError(f"Refusing {local.kind.value} collision resolution; destination already exists: {destination}")
            operations[local_path] = None
            local_updated = _set_id(local_content, old_id, new_id)
            local_updated = _replace_reference(local_updated, old_id, new_id)
            for old_form in _reference_forms(local) - {local.to_shared_id()}:
                new_form = _reference_form_target(old_form, local, updated, new_id)
                local_updated = _replace_reference(local_updated, old_form, new_form)
            local_updated = local_updated.replace(local_path.name, destination.name)
            operations[destination] = local_updated
            moved_children: set[Path] = set()
            if epic_old_dir and epic_new_dir:
                for child_path, child_content in contents.items():
                    if child_path == local_path or not child_path.is_relative_to(epic_old_dir):
                        continue
                    child_identity = next((identity for path, identity, _ in files if path == child_path), None)
                    target = epic_new_dir / child_path.relative_to(epic_old_dir)
                    child_updated = child_content.replace(epic_old_dir.name, epic_new_dir.name)
                    if child_identity and child_identity.kind is DocumentKind.STORY:
                        new_story = DocumentIdentity(
                            DocumentKind.STORY, child_identity.sequence, child_identity.slug,
                            parent=updated, workspace_id=child_identity.workspace_id,
                            origin_workspace_id=child_identity.origin_workspace_id,
                        )
                        old_story_id = child_identity.to_workspace_id()
                        new_story_id = new_story.to_workspace_id()
                        child_updated = _set_id(child_updated, old_story_id, new_story_id)
                        child_updated = re.sub(
                            r"(?m)^epic_id:\s*[\"']?[^\"'\s]+[\"']?\s*$",
                            f'epic_id: "{new_id}"', child_updated, count=1,
                        )
                        child_updated = _replace_reference(child_updated, old_story_id, new_story_id)
                        target = target.with_name(new_story.to_filename())
                    child_updated = _replace_reference(child_updated, old_id, new_id)
                    if target.exists() and target != child_path:
                        raise ValueError(f"Refusing Epic collision resolution; destination already exists: {target}")
                    operations[child_path] = None
                    operations[target] = child_updated
                    moved_children.add(child_path)
                    handled.add(child_path)
            for p, content in contents.items():
                if p in {local_path, shared_path} or p in moved_children:
                    continue
                changed = operations.get(p, content)
                if changed is None:
                    changed = content
                for old_form in _reference_forms(local) - {local.to_shared_id()}:
                    new_form = _reference_form_target(old_form, local, updated, new_id)
                    changed = _replace_reference(changed, old_form, new_form)
                changed = changed.replace(local_path.name, destination.name)
                if epic_old_dir and epic_new_dir:
                    changed = changed.replace(epic_old_dir.name, epic_new_dir.name)
                if changed != content:
                    operations[p] = changed
            scope = (local.kind, local.parent.sequence if local.parent else 0)
            occupied.setdefault(scope, set()).add(updated.sequence)
            handled.add(local_path)
            events.append(ResolutionEvent("renumbered", f"Kept incoming {shared.to_shared_id()}; moved local {local.kind.value} {old_id} to {new_id} and updated current references."))

    if operations:
        originals = {p: p.read_bytes() if p.exists() else None for p in operations}
        epic_directories = {
            path.parent for path in operations
            if path.name.startswith("EPIC-") and operations[path] is None
        }
        try:
            # Removals first allow same-directory filename changes.
            for path, content in operations.items():
                if content is None and path.exists():
                    path.unlink()
            for path, content in operations.items():
                if content is not None:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(content, encoding="utf-8")
            for directory in sorted(epic_directories, key=lambda item: len(item.parts), reverse=True):
                for child in sorted(directory.rglob("*"), key=lambda item: len(item.parts), reverse=True):
                    if child.is_dir():
                        try:
                            child.rmdir()
                        except OSError:
                            pass
                try:
                    directory.rmdir()
                except OSError:
                    pass
        except Exception:
            for path in operations:
                if path.exists():
                    path.unlink()
            for path, content in originals.items():
                if content is not None:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(content)
            raise
    return events
