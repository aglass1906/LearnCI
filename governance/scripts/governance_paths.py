"""Validated root-relative locations for governance engine and project records."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path, PureWindowsPath
import unicodedata


def repository_root(anchor: Path) -> Path:
    anchor = anchor.resolve()
    for parent in (anchor, *anchor.parents):
        if (parent / "govern.py").is_file():
            return parent
    raise ValueError(f"Cannot find root govern.py above {anchor}")


def _alias(value: str) -> str:
    return unicodedata.normalize("NFC", value).casefold()


def validate_directory(root: Path, value: str) -> Path:
    if (not value or value != value.strip() or "\\" in value or Path(value).is_absolute()
            or PureWindowsPath(value).drive or any(c in value for c in "\n\r\x00")
            or any(p in ("", ".", "..") for p in value.split("/"))):
        raise ValueError(f"Unsafe governance directory: {value!r}; use a nonempty relative path")
    first = _alias(value.split("/")[0])
    if value.split("/")[0].startswith(".") or first in {
        "govern.py", "agents.md", "readme.md", "design.md", "tests", "dist"
    }:
        raise ValueError(f"Reserved governance destination: {value!r}")
    current = root.resolve()
    for part in value.split("/"):
        if current.is_dir():
            aliases = [p.name for p in current.iterdir() if _alias(p.name) == _alias(part) and p.name != part]
            if aliases:
                raise ValueError(f"Filesystem case alias for {value!r}: {aliases[0]}")
        current = current / part
        if current.is_symlink():
            raise ValueError(f"Symlink governance destination: {current}")
        if current.exists() and not current.is_dir():
            raise ValueError(f"Governance destination is not a directory: {current}")
    if not current.resolve().is_relative_to(root.resolve()):
        raise ValueError(f"Governance destination escapes repository: {value!r}")
    return current


@dataclass(frozen=True)
class GovernancePaths:
    root: Path
    engine: Path
    project_docs: Path

    @classmethod
    def load(cls, root: Path, *, defaults_for_missing: dict[str, str] | None = None, **overrides: str) -> "GovernancePaths":
        root = root.resolve()
        settings = {"engine_dir": "governance", "project_docs_dir": "docs/governance"}
        stamp = root / ".governance"
        if stamp.exists():
            found = {}
            for line in stamp.read_text(encoding="utf-8").splitlines():
                key, sep, value = line.partition(":")
                if sep and key.strip() in settings:
                    found[key.strip()] = value.strip()
            missing = settings.keys() - found.keys()
            if missing:
                if defaults_for_missing is None or not missing <= defaults_for_missing.keys():
                    raise ValueError("Missing required .governance settings: " + ", ".join(sorted(missing)) + ". Set engine_dir and project_docs_dir to the current installed roots.")
                settings.update({key: defaults_for_missing[key] for key in missing})
            settings.update(found)
        settings.update(overrides)
        engine = validate_directory(root, settings["engine_dir"])
        project_docs = validate_directory(root, settings["project_docs_dir"])
        e, d = (_alias(p.relative_to(root).as_posix()) for p in (engine, project_docs))
        if e == d or e.startswith(d + "/") or d.startswith(e + "/"):
            raise ValueError("Governance engine and project document directories must not overlap")
        return cls(root, engine, project_docs)

    @property
    def docs(self) -> Path:
        return self.project_docs

    @property
    def scripts(self) -> Path:
        return self.engine / "scripts"

    @property
    def templates(self) -> Path:
        return self.engine / "templates"

    def destination(self, canonical: str) -> Path:
        path = Path(canonical)
        if not path.parts or path.is_absolute() or ".." in path.parts:
            raise ValueError(f"Unsafe canonical path: {canonical}")
        parts = path.parts
        if parts[0] == "engine":
            result = self.engine.joinpath(*parts[1:])
        elif parts[0] == "scripts":
            result = self.scripts.joinpath(*parts[1:])
        elif parts[0] == "docs":
            if len(parts) > 1 and parts[1] == "templates":
                result = self.templates.joinpath(*parts[2:])
            else:
                result = self.project_docs.joinpath(*parts[1:])
        else:
            result = self.root / path
        for component in (result, *result.parents):
            if component == self.root:
                break
            if component.is_symlink():
                raise ValueError(f"Symlink in governance destination: {component}")
        if not result.resolve().is_relative_to(self.root):
            raise ValueError(f"Governance destination escapes repository: {result}")
        return result
