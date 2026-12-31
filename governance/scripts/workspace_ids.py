"""Local workspace identity and document ID normalization helpers."""
from __future__ import annotations

import re
import secrets
import os
import subprocess
from pathlib import Path
from document_identity import DocumentIdentity, DocumentKind

_TOKEN = re.compile(r"^[0-9a-f]{6}$")


def workspace_id_path(root: Path) -> Path:
    result = subprocess.run(
        ["git", "rev-parse", "--git-dir"], cwd=root,
        check=True, capture_output=True, text=True,
    )
    git_dir = Path(result.stdout.strip())
    if not git_dir.is_absolute():
        git_dir = (root / git_dir).resolve()
    else:
        git_dir = git_dir.resolve()
    return git_dir / "governance_workspace_id"


def _validated(value: str) -> str:
    token = value.strip()
    if not _TOKEN.fullmatch(token):
        raise ValueError("Workspace ID must contain six lowercase hexadecimal characters")
    return token


def new_workspace_id() -> str:
    """Generate a candidate workspace ID without persisting it."""
    return secrets.token_hex(3)


def get_workspace_id(root: Path) -> str | None:
    """Read this clone/worktree's ID without creating it."""
    id_file = workspace_id_path(root)
    if id_file.is_symlink():
        raise ValueError(f"Invalid workspace ID file {id_file}: expected a regular file")
    if not id_file.exists():
        return None
    if not id_file.is_file():
        raise ValueError(f"Invalid workspace ID file {id_file}: expected a regular file")
    value = id_file.read_text(encoding="ascii").strip()
    if not _TOKEN.fullmatch(value):
        raise ValueError(f"Invalid workspace ID in {id_file}: expected six lowercase hex characters")
    return value


def initialize_workspace_id(root: Path, value: str) -> bool:
    """Atomically create this checkout's ID, returning whether this call created it.

    If another operation already initialized the same ID, leave it intact and
    return False. A different existing ID is never overwritten.
    """
    token = _validated(value)
    id_file = workspace_id_path(root)
    try:
        descriptor = os.open(id_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        existing = get_workspace_id(root)
        if existing != token:
            raise ValueError(f"Workspace ID changed during migration: expected {token}, found {existing}")
        return False
    try:
        with os.fdopen(descriptor, "w", encoding="ascii") as stream:
            stream.write(token + "\n")
            stream.flush()
            os.fsync(stream.fileno())
        directory_fd = os.open(id_file.parent, os.O_RDONLY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except BaseException:
        id_file.unlink(missing_ok=True)
        raise
    return True


def remove_workspace_id(root: Path, expected: str) -> None:
    """Remove a token only when it still contains the value owned by a transaction."""
    token = _validated(expected)
    id_file = workspace_id_path(root)
    current = get_workspace_id(root)
    if current is None:
        return
    if current != token:
        raise ValueError(f"Workspace ID changed during rollback: expected {token}, found {current}")
    id_file.unlink()
    directory_fd = os.open(id_file.parent, os.O_RDONLY)
    try:
        os.fsync(directory_fd)
    finally:
        os.close(directory_fd)


def get_or_create_workspace_id(root: Path) -> str:
    """Return a six-character ID stored in this clone/worktree's Git directory."""
    existing = get_workspace_id(root)
    if existing is not None:
        return existing
    value = new_workspace_id()
    initialize_workspace_id(root, value)
    return value


def parse_story_id(value: str) -> tuple[str | None, int, int] | None:
    try:
        identity = DocumentIdentity.parse(value)
    except ValueError:
        return None
    if identity.kind is not DocumentKind.STORY or identity.parent is None:
        return None
    return (identity.effective_workspace_id, identity.parent.sequence, identity.sequence)


def canonical_story_id(value: str, workspace_id: str | None = None) -> str | None:
    try:
        identity = DocumentIdentity.parse(value)
    except ValueError:
        return None
    if identity.kind is not DocumentKind.STORY:
        return None
    return identity.to_workspace_id(workspace_id) if identity.effective_workspace_id or workspace_id else identity.to_shared_id()


def shorthand_story_id(value: str) -> str | None:
    try:
        identity = DocumentIdentity.parse(value)
    except ValueError:
        return None
    if identity.kind is not DocumentKind.STORY:
        return None
    ws = identity.effective_workspace_id
    prefix = f"STORY-{ws}-" if ws else "STORY-"
    return f"{prefix}{identity.parent.sequence}.{identity.sequence}"


def parse_epic_id(value: str) -> tuple[str | None, int] | None:
    try:
        identity = DocumentIdentity.parse(value)
    except ValueError:
        return None
    if identity.kind is not DocumentKind.EPIC:
        return None
    return (identity.workspace_id, identity.sequence)


def canonical_epic_id(value: str, workspace_id: str | None = None) -> str | None:
    try:
        identity = DocumentIdentity.parse(value)
    except ValueError:
        return None
    if identity.kind is not DocumentKind.EPIC:
        return None
    return identity.to_workspace_id(workspace_id) if identity.workspace_id or workspace_id else identity.to_shared_id()
