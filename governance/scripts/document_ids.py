"""Allocate the next document sequence from working files and Git history."""
from __future__ import annotations

import re
import subprocess
from pathlib import Path
from document_identity import DocumentIdentity, DocumentKind

_SUPPORTED = {kind.value for kind in DocumentKind}
_SIMPLE = re.compile(
    r"^(" + "|".join(kind.value for kind in DocumentKind if kind is not DocumentKind.STORY) + r")-(.+)$",
    re.IGNORECASE,
)
_MAX = 9999


class AllocationError(ValueError):
    """Raised when a safe next ID cannot be determined."""


def _git_names(root: Path) -> list[str]:
    try:
        top = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"], cwd=root,
            check=True, capture_output=True, text=True,
        ).stdout.strip()
        if Path(top).resolve() != root.resolve():
            raise AllocationError("ID allocation must run at the Git repository root")
        shallow = subprocess.run(
            ["git", "rev-parse", "--is-shallow-repository"], cwd=root,
            check=True, capture_output=True, text=True,
        ).stdout.strip()
        if shallow == "true":
            raise AllocationError("Cannot safely allocate document IDs from a shallow Git history")
        result = subprocess.run(
            ["git", "log", "--all", "--format=", "--name-status", "--find-renames", "--find-copies", "--"], cwd=root,
            check=True, capture_output=True, text=True,
        )
    except (OSError, subprocess.CalledProcessError) as exc:
        detail = getattr(exc, "stderr", "") or str(exc)
        raise AllocationError(f"Cannot read Git history for document ID allocation: {detail.strip()}") from None
    names: list[str] = []
    for line in result.stdout.splitlines():
        fields = line.split("\t")
        if len(fields) >= 2:
            # Rename/copy records carry both old and new paths. Preserve both so
            # an ID cannot be reused after a file is renamed out of its scheme.
            names.extend(value for value in fields[1:] if value)
    return names


def _candidate_names(root: Path, docs_root: Path) -> set[str]:
    try:
        docs_relative = docs_root.relative_to(root).as_posix()
    except ValueError:
        raise AllocationError("The documentation root must be inside the Git repository") from None
    current: set[str] = set()
    if docs_root.exists():
        current.update(
            p.relative_to(root).as_posix()
            for p in docs_root.rglob("*") if p.is_file() and p.suffix.casefold() == ".md"
        )
    history_prefix = "" if docs_relative == "." else docs_relative.rstrip("/") + "/"
    for name in _git_names(root):
        if (not history_prefix or name.startswith(history_prefix)) and name.casefold().endswith(".md"):
            current.add(name)
    return current


def _sequence(name: str, prefix: str, parent_epic: tuple[str | None, int] | None) -> int | None:
    path = Path(name)
    stem = path.stem
    if prefix == "STORY":
        if not stem.upper().startswith("STORY-"):
            return None
        try:
            identity = DocumentIdentity.parse(stem)
        except ValueError:
            if stem.upper().startswith("STORY-") and "TEMPLATE" not in stem.upper():
                raise AllocationError(f"Malformed Story document filename in ID scan: {name}")
            return None
        if identity.kind is not DocumentKind.STORY or identity.parent is None:
            return None
        ws = identity.effective_workspace_id
        epic = identity.parent.sequence
        story = identity.sequence
        if parent_epic:
            parent_ws, parent_number = parent_epic
            # A clone allocates after its own workspace IDs and shared IDs already
            # present in the checkout, while independent workspace-only allocations
            # remain concurrent until a shared collision is resolved.
            if epic != parent_number:
                return None
            if parent_ws is None and ws is not None:
                return None
            if parent_ws is not None and ws not in {None, parent_ws}:
                return None
        if story > _MAX:
            raise AllocationError(f"Story sequence in {name} exceeds the four-digit range")
        return story

    if prefix == "ADR" and path.parent.name.lower() == "adr":
        legacy_adr = re.match(r"^(\d+)(?:-|$)", stem)
        if legacy_adr:
            number = int(legacy_adr.group(1))
            if number > _MAX:
                raise AllocationError(f"ADR ID in {name} exceeds the four-digit range")
            return number

    if not stem.upper().startswith(prefix + "-"):
        return None

    # The old Epic handoff singleton is historical allocation evidence.
    handoff = _SIMPLE.match(stem)
    suffix = handoff.group(2) if handoff and handoff.group(1).upper() == prefix else ""
    if prefix == "HANDOFF" and (old := re.match(r"^EPIC-(?:[0-9a-f]{6}-)?(\d+)(?:-|$)", suffix, re.I)):
        number = int(old.group(1))
    else:
        try:
            identity = DocumentIdentity.parse(stem)
        except ValueError:
            # Existing design specs used the historical SPEC-SLUG form; it
            # carries no allocated sequence and remains a valid current file.
            if "TEMPLATE" in stem.upper() or (prefix == "SPEC" and re.fullmatch(r"SPEC-[A-Z][A-Z0-9-]*", stem, re.I)):
                return None
            if stem.upper().startswith(prefix + "-"):
                raise AllocationError(f"Malformed {prefix} document filename in ID scan: {name}") from None
            return None
        if identity.kind.value != prefix:
            return None
        number = identity.sequence
    if number > _MAX:
        raise AllocationError(f"{prefix} ID in {name} exceeds the four-digit range")
    return number


def next_document_id(root: Path, docs_root: Path, prefix: str, *, parent_epic: tuple[str | None, int] | None = None) -> int:
    """Return one greater than the maximum current or historical ID for prefix."""
    root = root.resolve()
    docs_root = docs_root.resolve()
    prefix = prefix.upper()
    if prefix not in _SUPPORTED:
        raise AllocationError(f"Unsupported document ID prefix: {prefix}")
    try:
        names = _candidate_names(root, docs_root)
        allocated = [n for name in names if (n := _sequence(name, prefix, parent_epic)) is not None]
    except OSError as exc:
        raise AllocationError(f"Cannot scan current documentation for document IDs: {exc}") from None
    maximum = max(allocated, default=0)
    if maximum >= _MAX:
        raise AllocationError(f"No {prefix} IDs remain: the four-digit range 0001-9999 is exhausted")
    return maximum + 1
