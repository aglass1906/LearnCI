#!/usr/bin/env python3
"""Portable command-line interface for project governance operations.

This is the standard-library-only governance CLI. It keeps the existing
governance scripts as the owners of generation, reconciliation, validated
fact editing, and updates while replacing Make/shell orchestration.
"""
from __future__ import annotations

import argparse
import base64
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from datetime import date
from pathlib import Path
from typing import Callable, Final
from urllib.parse import quote, urlsplit
from urllib import request as urllib_request


sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"

ROOT = Path(__file__).resolve().parent
# Locate the resolver before importing helpers; it validates both locations.
_script_location = "governance/scripts"
_migration_command = len(sys.argv) > 1 and sys.argv[1] == "migrate-directories"
_update_command = len(sys.argv) > 1 and sys.argv[1] == "update-governance"
_legacy_layout_command = _migration_command or _update_command
if (ROOT / ".governance").exists():
    _script_location = ""
    _legacy_script_location = ""
    for _line in (ROOT / ".governance").read_text(encoding="utf-8").splitlines():
        _key, _sep, _value = _line.partition(":")
        if _sep and _key.strip() == "engine_dir":
            _script_location = str(Path(_value.strip()) / "scripts")
        if _sep and _key.strip() == "scripts_dir":
            _legacy_script_location = _value.strip()
    if not _script_location and _legacy_layout_command:
        _script_location = _legacy_script_location
if not _script_location:
    raise SystemExit("Missing or empty required engine_dir in .governance; set it to the current installed engine directory.")
_candidate = ROOT / _script_location
if (not _script_location or Path(_script_location).is_absolute() or
        ".." in Path(_script_location).parts or
        not _candidate.resolve().is_relative_to(ROOT)):
    raise SystemExit("Unsafe engine_dir in .governance")
sys.path.insert(0, str(_candidate))
from governance_paths import GovernancePaths
from governance_stamp import read_stamp as _read_governance_stamp
from workspace_ids import get_or_create_workspace_id, get_workspace_id, parse_epic_id
from document_ids import AllocationError, next_document_id
from document_identity import DocumentIdentity, DocumentKind, STORY_TYPES
from document_resolution import resolve_document_collisions
try:
    PATHS = GovernancePaths.load(ROOT)
except ValueError as exc:
    if _legacy_layout_command and (ROOT / ".governance").exists():
        _legacy = {}
        for _line in (ROOT / ".governance").read_text(encoding="utf-8").splitlines():
            _key, _sep, _value = _line.partition(":")
            if _sep and _key.strip() in {"docs_dir", "scripts_dir"}:
                _legacy[_key.strip()] = _value.strip()
        if set(_legacy) == {"docs_dir", "scripts_dir"}:
            PATHS = GovernancePaths(ROOT, (ROOT / _legacy["scripts_dir"]).parent, ROOT / _legacy["docs_dir"])
        else:
            raise SystemExit(str(exc)) from None
    else:
        raise SystemExit(str(exc)) from None
SCRIPTS = PATHS.scripts
if _migration_command and _script_location:
    SCRIPTS = ROOT / _script_location
TEMPLATES = PATHS.templates
SLUG_PATTERN = r"[a-z0-9]+(?:-[a-z0-9]+)*"

# Passes the downloaded archive's commit to the updater, which cannot read it from an extracted tree.
_ARCHIVE_COMMIT_ENV: Final = "_AGENTOS_ARCHIVE_COMMIT"
__version__: Final = "0.1.0"
_PYTHON_REQUIRES: Final = ">=3.9"


@dataclass(frozen=True)
class ModuleInfo:
    name: str
    version: str
    python_requires: str
    description: str | None = None


@dataclass(frozen=True)
class SuiteInfo:
    name: str
    version: str
    description: str
    source_revision: str | None = None


_MODULE_INFO: Final = ModuleInfo(
    name="govern",
    version=__version__,
    python_requires=_PYTHON_REQUIRES,
    description="Standard-library command-line facade for Agent OS Governance.",
)
_GOVERNANCE_STAMP = _read_governance_stamp(ROOT)
_SUITE_INFO: Final = SuiteInfo(
    name=_GOVERNANCE_STAMP.get("name") or "Agent OS Governance",
    version=_GOVERNANCE_STAMP.get("version") or "unknown",
    description="Governance CLI, scripts, templates, and operator documentation.",
    source_revision=_GOVERNANCE_STAMP.get("commit"),
)


def module_info() -> ModuleInfo:
    """Return immutable identity and runtime requirements for this CLI facade."""
    return _MODULE_INFO


def suite_info() -> SuiteInfo:
    """Return immutable Suite identity from this installation's `.governance` stamp."""
    return _SUITE_INFO


__all__ = [
    "__version__", "ModuleInfo", "module_info", "SuiteInfo", "suite_info",
]


def project_name(root: Path = ROOT) -> str:
    governance = root / ".governance"
    if governance.is_file():
        for line in governance.read_text(encoding="utf-8").splitlines():
            if line.startswith("name:"):
                value = line.partition(":")[2].strip().strip('"\'')
                if value:
                    return value
    return root.name


def project_description(root: Path = ROOT) -> str:
    name = project_name(root)
    if name.lower().endswith("governance"):
        return f"{name} commands."
    return f"{name} governance and documentation commands."


def _script(name: str, *args: str) -> int:
    return subprocess.run([sys.executable, str(SCRIPTS / name), *args], cwd=ROOT).returncode


def _stamp_values(root: Path) -> dict[str, str]:
    stamp: dict[str, str] = {}
    try:
        for line in (root / ".governance").read_text(encoding="utf-8").splitlines():
            key, separator, value = line.partition(":")
            if separator and key.strip() and value.strip():
                stamp[key.strip()] = value.strip()
    except FileNotFoundError:
        pass
    return stamp


def _bootstrap_script(source_root: Path) -> Path:
    """Find the updater in either the current split layout or a legacy checkout."""
    source_root = source_root.resolve()
    stamp = _stamp_values(source_root)
    candidates = []
    for key in ("engine_dir", "scripts_dir"):
        value = stamp.get(key)
        if value:
            relative = Path(value)
            if relative.is_absolute() or ".." in relative.parts:
                raise ValueError(f"Unsafe {key} in updater source: {value}")
            candidates.append(source_root / relative / "bootstrap_governance.py")
    candidates.extend((source_root / "governance/scripts/bootstrap_governance.py",
                       source_root / "scripts/bootstrap_governance.py",
                       source_root / "engine/scripts/bootstrap_governance.py"))
    for candidate in candidates:
        if candidate.is_file() and not candidate.is_symlink() and candidate.resolve().is_relative_to(source_root):
            return candidate.resolve()
    raise ValueError(f"Updater source has no safe bootstrap_governance.py: {source_root}")


def _canonical_github_repository(value: str) -> str:
    raw = (value or "").strip()
    if raw.startswith("git@github.com:"):
        raw = raw.split(":", 1)[1]
    else:
        parsed = urlsplit(raw if "://" in raw else "//" + raw)
        if parsed.hostname and parsed.hostname.lower() == "github.com":
            raw = parsed.path.lstrip("/")
        elif raw.lower().startswith("github.com/"):
            raw = raw[len("github.com/"):]
    raw = raw.split("/tree/", 1)[0].split("/blob/", 1)[0].strip("/")
    if raw.endswith(".git"):
        raw = raw[:-4]
    parts = raw.split("/")
    if (len(parts) != 2 or
            any(not re.fullmatch(r"[A-Za-z0-9_.-]+", part) or part in {".", ".."} for part in parts)):
        raise ValueError("GitHub source must be owner/repository or a GitHub repository URL")
    return "/".join(parts)


def _github_auth_token() -> str | None:
    for variable in ("GH_TOKEN", "GITHUB_TOKEN"):
        value = os.environ.get(variable, "").strip()
        if value:
            return value
    try:
        result = subprocess.run(
            ["gh", "auth", "token"], capture_output=True, text=True, timeout=3,
        )
        token = result.stdout.strip() if result.returncode == 0 else ""
        return token or None
    except (OSError, subprocess.TimeoutExpired):
        return None


def _extract_bootstrap_archive(archive: Path, destination: Path) -> Path:
    """Safely unpack an updater kit into a private temporary directory."""
    if not archive.is_file():
        raise ValueError(f"Governance archive does not exist or is not a file: {archive}")
    if archive.stat().st_size > 100_000_000:
        raise ValueError("Governance archive exceeds the 100 MB compressed size limit")
    try:
        with zipfile.ZipFile(archive) as package:
            entries = package.infolist()
            if len(entries) > 256:
                raise ValueError("Governance archive contains too many entries")
            file_names = [info.filename.rstrip("/") for info in entries if not info.is_dir()]
            roots = {name.split("/", 1)[0] for name in file_names if name}
            strip_root = next(iter(roots)) if len(roots) == 1 and not any(
                name.split("/", 1)[0] in {".governance", "govern.py", "engine", "governance", "scripts"}
                for name in file_names
            ) else None
            total_size = 0
            seen: set[str] = set()
            for info in entries:
                name = info.filename
                path = Path(name)
                parts = name.rstrip("/").split("/")
                if (not name or "\\" in name or path.is_absolute() or
                        any(part in {"", ".", ".."} for part in parts)):
                    raise ValueError(f"Unsafe path in governance archive: {name!r}")
                mode = info.external_attr >> 16
                if mode and (mode & 0o170000) == 0o120000:
                    raise ValueError(f"Symlink entry in governance archive: {name!r}")
                if info.is_dir():
                    continue
                if name in seen:
                    raise ValueError(f"Duplicate path in governance archive: {name!r}")
                if info.file_size > 25_000_000:
                    raise ValueError(f"Oversized file in governance archive: {name!r}")
                total_size += info.file_size
                if total_size > 100_000_000:
                    raise ValueError("Governance archive exceeds the 100 MB unpacked size limit")
                if strip_root and parts[0] == strip_root:
                    parts = parts[1:]
                if not parts:
                    continue
                relative_name = "/".join(parts)
                if relative_name in seen:
                    raise ValueError(f"Duplicate path in governance archive: {relative_name!r}")
                seen.add(relative_name)
                output = destination.joinpath(*parts)
                if not output.resolve().is_relative_to(destination.resolve()):
                    raise ValueError(f"Unsafe path in governance archive: {name!r}")
                output.parent.mkdir(parents=True, exist_ok=True)
                output.write_bytes(package.read(info))
                if mode & 0o111:
                    output.chmod(output.stat().st_mode | (mode & 0o111))
    except (zipfile.BadZipFile, OSError, RuntimeError) as error:
        raise ValueError(f"Invalid governance archive {archive}: {error}") from error
    return _bootstrap_script(destination)


def _archive_commit(archive: Path) -> str:
    """The commit a GitHub branch archive was built from, held in its zip comment; "" if absent."""
    with zipfile.ZipFile(archive) as package:
        comment = package.comment.decode("ascii", "replace").strip()
    return comment if re.fullmatch(r"[0-9a-f]{40}", comment) else ""


def _download_github_source(remote: str, branch: str, destination: Path) -> Path:
    """Download a GitHub branch archive and return the extracted updater entry point."""
    url = f"https://api.github.com/repos/{remote}/zipball/{quote(branch, safe='')}"
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "agent-os-governance-updater/1.0"}
    token = _github_auth_token()
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib_request.Request(url, headers=headers)
    with urllib_request.urlopen(req, timeout=12) as response:
        archive_data = response.read(100_000_001)
    if len(archive_data) > 100_000_000:
        raise ValueError("Downloaded governance source archive exceeds 100 MB")
    archive = destination.parent / "governance-source.zip"
    archive.write_bytes(archive_data)
    return _extract_bootstrap_archive(archive, destination)


def _update_governance_handoff(args: argparse.Namespace) -> int:
    """Run the updater that belongs to the selected source before touching the target."""
    selected = sum(bool(value) for value in (args.source, args.archive))
    if selected > 1:
        print("Update refused: choose at most one of --source and --archive; --remote may also set source provenance", file=sys.stderr)
        return 1
    target = (Path(args.target).expanduser() if args.target else Path.cwd()).resolve()
    if not target.is_dir():
        print(f"Update refused: target directory does not exist: {target}", file=sys.stderr)
        return 1
    command_options = []
    if args.force_tooling:
        command_options.append("--force-tooling")
    if args.branch:
        command_options.extend(("--branch", args.branch))
    for path in getattr(args, "include", []):
        command_options.extend(("--include", path))
    for path in getattr(args, "exclude", []):
        command_options.extend(("--exclude", path))
    if getattr(args, "resume", False):
        command_options.append("--resume")
    if getattr(args, "rollback", False):
        command_options.append("--rollback")

    def run_updater(script: Path, *source_options: str, env: dict[str, str] | None = None) -> int:
        command = [sys.executable, str(script), str(target), "--update", *source_options, *command_options]
        return subprocess.run(command, cwd=target, env=env).returncode

    try:
        if args.source:
            source = Path(args.source).expanduser().resolve()
            if not source.is_dir():
                raise ValueError(f"Local governance source is not a directory: {source}")
            if source == target or source.is_relative_to(target) or target.is_relative_to(source):
                raise ValueError("Target and local source directories must not overlap")
            script = _bootstrap_script(source)
            source_options = ["--source", str(source)]
            if args.remote:
                source_options.extend(("--remote", _canonical_github_repository(args.remote)))
            return run_updater(script, *source_options)

        if args.archive:
            archive = Path(args.archive).expanduser().resolve()
            if archive == target or archive.is_relative_to(target):
                raise ValueError("Governance archive must be outside the target directory")
            with tempfile.TemporaryDirectory(prefix="agentos-update-bootstrap-") as folder:
                script = _extract_bootstrap_archive(archive, Path(folder))
                source_options = ["--archive", str(archive)]
                if args.remote:
                    source_options.extend(("--remote", _canonical_github_repository(args.remote)))
                return run_updater(script, *source_options)

        stamp = _stamp_values(target)
        remote = _canonical_github_repository(args.remote or stamp.get("source", "aglass1906/agent-os-governance"))
        branch = args.branch or stamp.get("branch", "master")
        if (not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._/-]*", branch) or ".." in branch.split("/")):
            raise ValueError("Git branch contains invalid characters")
        with tempfile.TemporaryDirectory(prefix="agentos-update-bootstrap-") as folder:
            source = Path(folder) / "source"
            updater_env = os.environ.copy()
            updater_env.pop(_ARCHIVE_COMMIT_ENV, None)
            try:
                script = _download_github_source(remote, branch, source)
                commit = _archive_commit(source.parent / "governance-source.zip")
                if commit:
                    updater_env[_ARCHIVE_COMMIT_ENV] = commit
            except (OSError, ValueError) as download_error:
                print(f"GitHub archive download unavailable; trying Git clone: {download_error}", file=sys.stderr)
                clone_root = Path(folder) / "clone"
                url = f"https://github.com/{remote}.git"
                clone_env = os.environ.copy()
                token = _github_auth_token()
                if token:
                    config_count = int(clone_env.get("GIT_CONFIG_COUNT", "0"))
                    clone_env[f"GIT_CONFIG_KEY_{config_count}"] = "http.https://github.com/.extraheader"
                    authorization = base64.b64encode(f"x-access-token:{token}".encode()).decode("ascii")
                    clone_env[f"GIT_CONFIG_VALUE_{config_count}"] = f"AUTHORIZATION: basic {authorization}"
                    clone_env["GIT_CONFIG_COUNT"] = str(config_count + 1)
                clone = subprocess.run(
                    ["git", "clone", "--depth", "1", "--branch", branch, url, str(clone_root)],
                    capture_output=True, text=True, env=clone_env,
                )
                if clone.returncode:
                    details = clone.stderr.strip() or clone.stdout.strip() or f"git clone exited {clone.returncode}"
                    raise ValueError(
                        f"Could not retrieve updater source {remote}@{branch}: {details}; "
                        f"archive download error: {download_error}"
                    ) from download_error
                source = clone_root
                script = _bootstrap_script(source)
            return run_updater(
                script, "--source", str(source), "--remote", remote,
                env=updater_env,
            )
    except (OSError, ValueError) as error:
        print(f"Update refused: {error}", file=sys.stderr)
        return 1


def _run(*args: str) -> int:
    return subprocess.run(list(args), cwd=ROOT).returncode


def _write_new(path: Path, content: str) -> None:
    if path.exists():
        raise SystemExit(f"Refusing to overwrite existing file: {path.relative_to(ROOT)}")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _template(name: str) -> str:
    return (TEMPLATES / name).read_text(encoding="utf-8")


def _reconcile_file(path: Path) -> None:
    code = _script("reconcile_docs.py", "--fix", "--file", str(path.relative_to(ROOT)))
    if code:
        raise SystemExit(code)


def _epic_dir(epic_id: str | int) -> Path:
    parsed = parse_epic_id(str(epic_id))
    if not parsed:
        raise SystemExit(f"Invalid Epic id: {epic_id}")
    ws, number = parsed
    matches: list[tuple[Path, str | None]] = []
    for parent in (PATHS.docs / "backlog", PATHS.docs / "roadmap"):
        for directory in sorted(parent.glob("epic-*-*")) if parent.exists() else []:
            plans = sorted(directory.glob("EPIC-*.md"))
            if not plans:
                continue
            try:
                identity = DocumentIdentity.parse(plans[0].name)
            except ValueError:
                continue
            if identity.kind is DocumentKind.EPIC and identity.sequence == number:
                if ws is None or identity.workspace_id in {None, ws}:
                    matches.append((directory, identity.workspace_id))
    matches = list(dict.fromkeys(matches))
    if ws:
        exact = [item for item in matches if item[1] == ws]
        if exact:
            matches = exact
    directories = list(dict.fromkeys(item[0] for item in matches))
    if len(directories) > 1:
        raise SystemExit(f"Epic {epic_id} is ambiguous; pass its workspace-qualified ID")
    if directories:
        return directories[0]
    raise SystemExit(f"Epic directory for Epic {epic_id} not found in docs/backlog/")


def cmd_new_epic(args: argparse.Namespace) -> int:
    try:
        args.id = next_document_id(ROOT, PATHS.docs, "EPIC")
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    slug_upper = args.slug.upper()
    canonical = f"EPIC-{ws}-{args.id:04d}"
    out_dir = PATHS.docs / "backlog" / f"epic-{ws}-{args.id:04d}-{args.slug}"
    out_file = out_dir / f"{canonical}-{slug_upper}.md"
    text = _template("EPIC-TEMPLATE.md")
    text = text.replace("EPIC-<workspace>-####", canonical).replace("EPIC-X", canonical).replace("Epic X", f"Epic {ws}-{args.id}")
    text = text.replace("[Initiative / Capability Title]", args.title)
    text = text.replace("YYYY-MM-DD", date.today().isoformat())
    text = text.replace('horizon: "far"', f'horizon: "{args.horizon}"', 1)
    text = re.sub(r'(?m)^(id: .*)$', rf'\1\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    (out_dir / "stories").mkdir(exist_ok=True)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} and stories/ directory (frontmatter normalised, index row added).")
    return 0


def cmd_new_story(args: argparse.Namespace) -> int:
    epic_dir = _epic_dir(args.epic_id)
    epic_files = sorted(epic_dir.glob("EPIC-*.md"))
    if not epic_files:
        raise SystemExit(f"Epic plan not found in {epic_dir.relative_to(ROOT)}")
    epic_file = epic_files[0]
    epic_title = ""
    for line in epic_file.read_text(encoding="utf-8").splitlines():
        if line.startswith("title:"):
            epic_title = line.split(":", 1)[1].strip().strip('"')
            break
    epic_fm = re.search(r"EPIC-([0-9a-f]{6})-(\d+)", epic_file.name, re.I)
    epic_ws = epic_fm.group(1).lower() if epic_fm else None
    epic_num = int(epic_fm.group(2)) if epic_fm else parse_epic_id(str(args.epic_id))[1]
    workspace_id = get_or_create_workspace_id(ROOT)
    epic_slug_match = re.match(r"EPIC-(?:[0-9a-f]{6}-)?0*\d+-(.+)$", epic_file.stem, re.I)
    epic_slug = epic_slug_match.group(1).lower() if epic_slug_match else ""
    epic_identity = DocumentIdentity(DocumentKind.EPIC, epic_num, epic_slug,
                                     workspace_id=workspace_id,
                                     origin_workspace_id=epic_ws or workspace_id)
    try:
        story_num = next_document_id(ROOT, PATHS.docs, "STORY", parent_epic=(workspace_id, epic_num))
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    story_identity = DocumentIdentity(DocumentKind.STORY, story_num, args.slug,
                                      parent=epic_identity, workspace_id=workspace_id,
                                      origin_workspace_id=workspace_id)
    story_id = story_identity.to_workspace_id()
    short_id = f"STORY-{epic_num}.{story_num}"
    out_file = epic_dir / "stories" / story_identity.to_filename()
    text = _template("STORY-TEMPLATE.md")
    text = text.replace("type: story-spec", f"type: {getattr(args, 'type', None) or 'story-spec'}", 1)
    text = text.replace("epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md", f"{epic_dir.name}/{epic_file.name}")
    text = text.replace("../EPIC-<workspace>-####-<SLUG>.md", f"../{epic_file.name}")
    text = text.replace("epic-X-NAME/EPIC-X-NAME.md", f"{epic_dir.name}/{epic_file.name}")
    text = text.replace("../EPIC-X-NAME.md", f"../{epic_file.name}")
    text = text.replace("STORY-X.Y", short_id)
    text = re.sub(r"(?m)^id: STORY-.*$", f'id: "{story_id}"', text, count=1)
    text = re.sub(r"(?m)^epic_id: EPIC-.*$", f'epic_id: "{epic_identity.to_workspace_id()}"', text, count=1)
    text = re.sub(r"(?m)^id: \"" + re.escape(story_id) + r"\"$", f'id: "{story_id}"\norigin_workspace_id: "{workspace_id}"', text, count=1)
    text = text.replace("Story X.Y", short_id.replace("STORY-", ""))
    text = text.replace("EPIC-<workspace>-####", f"EPIC-{epic_ws + '-' if epic_ws else ''}{epic_num:04d}")
    text = text.replace("EPIC-X", f"EPIC-{epic_ws + '-' if epic_ws else ''}{epic_num:04d}").replace("Epic X", f"Epic {epic_ws + '-' if epic_ws else ''}{epic_num}")
    text = text.replace("[Epic Title]", epic_title).replace("[Story Title]", args.title)
    text = text.replace('release: ""', f'release: "{args.release or ""}"', 1)
    _write_new(out_file, text)
    code = _script("reconcile_docs.py", "--fix", "--epic", str(epic_num))
    if code:
        return code
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_adr(args: argparse.Namespace) -> int:
    try:
        padded = f"{next_document_id(ROOT, PATHS.docs, 'ADR'):04d}"
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "adr" / f"ADR-{ws}-{padded}-{args.slug.lower()}.md"
    text = _template("ADR-TEMPLATE.md")
    text = text.replace("ADR-<workspace>-####", f"ADR-{ws}-{padded}").replace("ADR 000X", f"ADR {ws}-{padded}")
    text = text.replace("ADR-000X", f"ADR-{ws}-{padded}")
    text = text.replace("[Short, Descriptive Title of Decision]", args.title)
    text = text.replace("YYYY-MM-DD", date.today().isoformat())
    text = re.sub(r'(?m)^(id: .*)$', rf'\1\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_prd(args: argparse.Namespace) -> int:
    try:
        padded = f"{next_document_id(ROOT, PATHS.docs, 'PRD'):04d}"
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "product" / f"PRD-{ws}-{padded}-{args.slug.lower()}.md"
    text = _template("PRD-TEMPLATE.md")
    text = text.replace("PRD-<workspace>-####", f"PRD-{ws}-{padded}").replace("PRD-000X", f"PRD-{ws}-{padded}")
    text = text.replace("[Product Initiative / Feature Requirements]", args.title)
    text = text.replace("[Initiative Name]", args.title).replace("YYYY-MM-DD", date.today().isoformat())
    text = re.sub(r'(?m)^(id: .*)$', rf'\1\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_idea(args: argparse.Namespace) -> int:
    try:
        padded = f"{next_document_id(ROOT, PATHS.docs, 'IDEA'):04d}"
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "ideas" / f"IDEA-{ws}-{padded}-{args.slug.lower()}.md"
    text = _template("IDEA-TEMPLATE.md")
    text = text.replace("IDEA-<workspace>-####", f"IDEA-{ws}-{padded}").replace("IDEA-000X", f"IDEA-{ws}-{padded}")
    text = text.replace("[Idea / Back-of-Napkin Concept]", args.title)
    text = text.replace("[Idea Title]", args.title).replace("YYYY-MM-DD", date.today().isoformat())
    text = re.sub(r'(?m)^(id: .*)$', rf'\1\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_design_spec(args: argparse.Namespace) -> int:
    try:
        number = next_document_id(ROOT, PATHS.docs, "SPEC")
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "design-specs" / f"SPEC-{ws}-{number:04d}-{args.slug}.md"
    text = _template("DESIGN-SPEC-TEMPLATE.md")
    text = text.replace("SPEC-####", f"SPEC-{ws}-{number:04d}").replace("SPEC-[NAME]", f"SPEC-{ws}-{number:04d}")
    text = text.replace("[Feature / Subsystem Design Specification]", args.title)
    text = text.replace("[Feature Name]", args.title).replace("YYYY-MM-DD", date.today().isoformat())
    text = re.sub(r'(?m)^(id: .*)$', rf'\1\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_ux_design(args: argparse.Namespace) -> int:
    try:
        number = next_document_id(ROOT, PATHS.docs, "UX")
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "design-specs" / f"UX-{ws}-{number:04d}-{args.slug}.md"
    text = _template("DESIGN-SPEC-TEMPLATE.md")
    text = text.replace("SPEC-####", f"UX-{ws}-{number:04d}").replace("SPEC-[NAME]", f"UX-{ws}-{number:04d}")
    text = text.replace("[Feature / Subsystem Design Specification]", args.title)
    text = text.replace("[Feature Name]", args.title).replace("YYYY-MM-DD", date.today().isoformat())
    text = text.replace("id: SPEC-####", f"id: UX-{ws}-{number:04d}", 1).replace("id: SPEC-[NAME]", f"id: UX-{ws}-{number:04d}", 1)
    text = re.sub(r'(?m)^(id: .*)$', rf'\1\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_design(_args: argparse.Namespace) -> int:
    out_file = ROOT / "DESIGN.md"
    _write_new(out_file, _template("DESIGN-TEMPLATE.md"))
    print("Created DESIGN.md")
    return 0


def cmd_new_handoff(args: argparse.Namespace) -> int:
    epic_dir = _epic_dir(args.epic_id)
    epic_files = sorted(epic_dir.glob("EPIC-*.md"))
    if not epic_files:
        raise SystemExit(f"Epic plan not found in {epic_dir.relative_to(ROOT)}")
    epic_file = epic_files[0]
    try:
        number = next_document_id(ROOT, PATHS.docs, "HANDOFF")
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    epic_slug = re.sub(r"^epic-(?:[0-9a-f]{6}-)?\d{1,4}-", "", epic_dir.name, flags=re.I)
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "history" / "handoffs" / f"HANDOFF-{ws}-{number:04d}-{epic_slug}.md"
    text = _template("HANDOFF-TEMPLATE.md")
    text = text.replace("epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md", f"{epic_dir.name}/{epic_file.name}")
    text = text.replace("HANDOFF-####", f"HANDOFF-{ws}-{number:04d}").replace("HANDOFF-EPIC-X", f"HANDOFF-{ws}-{number:04d}")
    epic_match = re.search(r"EPIC-(?:[0-9a-f]{6}-)?\d+", epic_file.name, re.I)
    epic_canonical = epic_match.group(0) if epic_match else f"EPIC-{args.epic_id}"
    text = text.replace("EPIC-<workspace>-####", epic_canonical).replace("EPIC-X", epic_canonical).replace("Epic X", f"Epic {args.epic_id}")
    text = text.replace("YYYY-MM-DD", date.today().isoformat())
    text = re.sub(r"(?m)^id:.*$", f'id: "HANDOFF-{ws}-{number:04d}"\norigin_workspace_id: "{ws}"', text, count=1)
    _write_new(out_file, text)
    _reconcile_file(out_file)
    print(f"Created {out_file.relative_to(ROOT)} (frontmatter normalised, index row added)")
    return 0


def cmd_new_pr(args: argparse.Namespace) -> int:
    try:
        number = next_document_id(ROOT, PATHS.docs, "PR")
    except AllocationError as exc:
        raise SystemExit(str(exc)) from None
    ws = get_or_create_workspace_id(ROOT)
    out_file = PATHS.docs / "history" / "prs" / f"PR-{ws}-{number:04d}-{args.slug}.md"
    body = _template("PR-TEMPLATE.md")
    body = body.replace("# Pull Request Completion Report", f"# PR {ws}-{number:04d} — {args.title}", 1)
    content = f'---\nid: "PR-{ws}-{number:04d}"\norigin_workspace_id: "{ws}"\ntitle: "{args.title.replace(chr(34), chr(39))}"\ntype: pr-completion-report\nstatus: draft\n---\n\n{body}'
    _write_new(out_file, content)
    code = _script("reconcile_docs.py", "--fix", "--file", str(out_file.relative_to(ROOT)))
    if code:
        return code
    print(f"Created {out_file.relative_to(ROOT)}")
    return 0


def cmd_next_id(args: argparse.Namespace) -> int:
    aliases = {
        "epic": "EPIC", "story": "STORY", "story-spec": "STORY", "story-issue": "STORY", "story-bug": "STORY",
        "adr": "ADR", "prd": "PRD", "idea": "IDEA", "design-spec": "SPEC", "spec": "SPEC", "ux-design": "UX", "ux": "UX",
        "handoff": "HANDOFF", "pr": "PR", "pr-report": "PR",
    }
    kind = aliases.get(args.document_type.casefold())
    if kind is None:
        raise SystemExit(f"Unsupported document type: {args.document_type}")
    parent_epic = None
    if kind == "STORY":
        if not args.epic_id:
            raise SystemExit("Story allocation requires --epic-id")
        parsed = parse_epic_id(args.epic_id)
        if not parsed:
            raise SystemExit(f"Invalid Epic id: {args.epic_id}")
        workspace, epic_number = parsed
        if workspace is None:
            workspace = get_workspace_id(ROOT)
        parent_epic = (workspace, epic_number)
    elif args.epic_id:
        raise SystemExit("--epic-id is only valid when document-type is story")
    try:
        print(f"{next_document_id(ROOT, PATHS.docs, kind, parent_epic=parent_epic):04d}")
        return 0
    except AllocationError as exc:
        print(str(exc), file=sys.stderr)
        return 1


def cmd_lint_docs(args: argparse.Namespace) -> int:
    first = _script("generate_status_dashboard.py", "--check-only")
    cmd = ["--check"] + _filter_args(args)
    second = _script("reconcile_docs.py", *cmd)
    return 1 if first or second else 0


def cmd_resolve_document_identities(_args: argparse.Namespace) -> int:
    try:
        events = resolve_document_collisions(ROOT, PATHS.docs)
    except (OSError, ValueError) as exc:
        print(f"Cannot safely resolve document identities: {exc}", file=sys.stderr)
        return 1
    if not events:
        print("No proven numbered document ID collisions found.")
        return 0
    needs_review = False
    changed = False
    for event in events:
        print(event.message)
        needs_review |= event.outcome in {"review", "same-document-needs-merge"}
        changed |= event.outcome in {"renumbered", "same-document"}
    if changed:
        result = _script("reconcile_docs.py", "--fix", "--status", "all")
        if result:
            return result
        result = _script("generate_status_dashboard.py", "--sync")
        if result:
            return result
    return 2 if needs_review else 0


def cmd_dashboard_edit(args: argparse.Namespace) -> int:
    try:
        return _script(
            "dashboard_server.py",
            *(["--port", str(args.port)] if args.port else []),
            *(["--no-open"] if args.no_open else []),
        )
    except KeyboardInterrupt:
        # The child helper handles Ctrl-C and exits; do not turn the parent
        # wait interruption into a traceback.
        return 0


def _filter_args(args: argparse.Namespace) -> list[str]:
    result: list[str] = []
    for key in ("status", "epic", "epics", "target"):
        value = getattr(args, key, None)
        if value is not None:
            result.extend([f"--{key}", str(value)])
    return result


def cmd_reconcile(args: argparse.Namespace) -> int:
    return _script("reconcile_docs.py", args.mode, *_filter_args(args))


EDIT_COMMANDS = {
    "set-story-status": ("story-status", ("story", "status")),
    "verify-story": ("story-verify", ("story", "by", "outcome")),
    "complete-story": ("story-complete", ("story", "integration_commit", "checks", "merge_authorized_by", "integration_mode", "integration_evidence")),
    "set-story-deps": ("story-deps", ("story", "depends_on")),
    "set-story-release": ("story-release", ("story", "release")),
    "set-story-rank": ("story-rank", ("story", "rank")),
    "set-story-tracking": ("story-tracking", ("story", "branch", "target_branch", "review_url")),
    "set-epic": ("epic", ("epic", "horizon")),
    "set-epic-override": ("epic-override", ("epic", "status")),
    "set-spec-status": ("spec-status", ("spec", "status")),
    "set-adr-status": ("adr-status", ("adr", "status")),
    "set-idea-status": ("idea-status", ("idea", "status")),
    "set-release": ("release", ("id", "name", "timeframe", "goal", "target_branch")),
    "set-release-settings": ("release-settings", ("active_release", "default_target_branch")),
    "set-project-name": ("project-name", ("name",)),
    "set-feature-branches": ("feature-branches", ("enabled",)),
    "set-lifecycle-phase": ("lifecycle-phase", ("phase",)),
}


def cmd_edit(args: argparse.Namespace) -> int:
    verb, fields = EDIT_COMMANDS[args.command]
    forwarded = [verb]
    for field in fields:
        value = getattr(args, field, None)
        if value is not None:
            forwarded.extend([f"--{field.replace('_', '-')}", str(value)])
    return _script("governance_edit.py", *forwarded)


def cmd_package(args: argparse.Namespace) -> int:
    sys.path.insert(0, str(SCRIPTS))
    import bootstrap_governance as bg

    output = ROOT / "dist" / "agent-os-governance-kit.zip"
    bg.build_governance_kit(output)
    if args.dest:
        destination = Path(args.dest).expanduser()
        destination.mkdir(parents=True, exist_ok=True)
        shutil.copy2(output, destination)
        print(f"Copied to {destination}")
    print(f"Packaged {output.relative_to(ROOT)} ({output.stat().st_size} bytes)")
    return 0


def add_reconcile_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--status")
    parser.add_argument("--epic", type=int)
    parser.add_argument("--epics")
    parser.add_argument("--target")


def _whole_number(value: str) -> int:
    if not value.isdigit():
        raise argparse.ArgumentTypeError("must be a whole number")
    return int(value)


def _slug(value: str) -> str:
    if not re.fullmatch(SLUG_PATTERN, value):
        raise argparse.ArgumentTypeError("must use lowercase letters, numbers, and hyphens only")
    return value


def register(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
    name: str,
    help_text: str,
    func: Callable[[argparse.Namespace], int],
) -> argparse.ArgumentParser:
    parser = subparsers.add_parser(name, help=help_text, description=help_text)
    parser.set_defaults(func=func)
    return parser


def cmd_help(args: argparse.Namespace) -> int:
    args.root_parser.print_help()
    return 0


def cmd_test(_args: argparse.Namespace) -> int:
    """Run pytest with the active interpreter or the repository virtualenv."""
    candidates = [sys.executable]
    if os.name == "nt":
        candidates.append(str(ROOT / ".venv" / "Scripts" / "python.exe"))
    else:
        candidates.append(str(ROOT / ".venv" / "bin" / "python"))
    for interpreter in dict.fromkeys(candidates):
        if not Path(interpreter).is_file():
            continue
        available = subprocess.run(
            [interpreter, "-c", "import pytest"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if available.returncode == 0:
            return _run(interpreter, "-m", "pytest", "-q", "tests")
    return _run(sys.executable, "-m", "pytest", "-q", "tests")


def cmd_migrate_directories(args: argparse.Namespace) -> int:
    forwarded: list[str] = []
    for field in ("engine_dir", "project_docs_dir"):
        value = getattr(args, field)
        if value is not None:
            forwarded.extend([f"--{field.replace('_', '-')}", value])
    for field in ("include", "exclude"):
        for value in getattr(args, field):
            forwarded.extend([f"--{field}", value])
    if args.apply:
        forwarded.append("--apply")
    if args.resume:
        forwarded.append("--resume")
    if args.rollback:
        forwarded.append("--rollback")
    return _script("migrate_directories.py", *forwarded)


def build_parser_legacy() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="govern.py", description="Agent OS Governance commands")
    sub = parser.add_subparsers(dest="command")

    simple = {
        "migrate-directories": lambda a: _script("migrate_directories.py", *a.arguments),
        "governance-version": lambda _a: _script("governance_stamp.py"),
        "dashboard": lambda _a: _script("generate_status_dashboard.py"),
        "sync-status": lambda _a: _script("generate_status_dashboard.py", "--sync"),
        "test": cmd_test,
    }
    for name, func in simple.items():
        p = sub.add_parser(name)
        p.set_defaults(func=func)
        if name == "migrate-directories":
            p.add_argument("arguments", nargs=argparse.REMAINDER)

    p = sub.add_parser("update-governance")
    p.add_argument("--remote"); p.add_argument("--branch"); p.add_argument("--source"); p.add_argument("--archive"); p.add_argument("--target")
    p.set_defaults(func=lambda a: _script(
        "bootstrap_governance.py", "--update",
        *([a.target] if a.target else []),
        *(["--remote", a.remote] if a.remote else []),
        *(["--branch", a.branch] if a.branch else []),
        *(["--source", a.source] if a.source else []),
        *(["--archive", a.archive] if a.archive else []),
    ))

    p = sub.add_parser("lint-docs"); add_reconcile_args(p); p.set_defaults(func=cmd_lint_docs)
    p = sub.add_parser("diff-docs"); add_reconcile_args(p); p.set_defaults(func=cmd_reconcile, mode="--dry-run")
    p = sub.add_parser("sync-docs"); add_reconcile_args(p); p.set_defaults(func=cmd_reconcile, mode="--fix")

    p = sub.add_parser("dashboard-edit")
    p.add_argument("--port", type=int)
    p.add_argument("--no-open", action="store_true")
    p.set_defaults(func=cmd_dashboard_edit)

    def scaffold(name: str, func, *, epic=False, story=False, title=True, ident=False, slug=True):
        p = sub.add_parser(name)
        if ident: p.add_argument("--id", type=_whole_number, required=True)
        if epic: p.add_argument("--epic-id", required=True)
        if story: p.add_argument("--story-num", type=_whole_number, required=True)
        if slug: p.add_argument("--slug", type=_slug, required=True)
        if title: p.add_argument("--title", required=True)
        p.set_defaults(func=func)
        return p

    p = scaffold("new-epic", cmd_new_epic); p.add_argument("--horizon", choices=("now", "near", "far"), default="far")
    p = scaffold("new-story", cmd_new_story, epic=True)
    p.add_argument("--release", type=lambda v: _release(v))
    p.add_argument("--type", choices=STORY_TYPES[1:], help="Optional Story classification: story-issue or story-bug (default: story-spec)")
    scaffold("new-prd", cmd_new_prd)
    scaffold("new-idea", cmd_new_idea)
    scaffold("new-adr", cmd_new_adr)
    scaffold("new-design-spec", cmd_new_design_spec)
    scaffold("new-ux-design", cmd_new_ux_design)
    scaffold("new-design", cmd_new_design, slug=False, title=False)
    scaffold("new-handoff", cmd_new_handoff, epic=True, slug=False, title=False)
    scaffold("new-pr", cmd_new_pr)

    edit_specs = {
        "set-story-status": (("--story", True), ("--status", True)),
        "verify-story": (("--story", True), ("--by", True), ("--outcome", False)),
        "complete-story": (("--story", True), ("--integration-commit", True), ("--checks", True), ("--merge-authorized-by", True), ("--integration-mode", False), ("--integration-evidence", False)),
        "set-story-deps": (("--story", True), ("--depends-on", True)),
        "set-story-release": (("--story", True), ("--release", True)),
        "set-story-rank": (("--story", True), ("--rank", True)),
        "set-story-tracking": (("--story", True), ("--branch", False), ("--target-branch", False), ("--review-url", False)),
        "set-epic": (("--epic", True), ("--horizon", True)),
        "set-epic-override": (("--epic", True), ("--status", True)),
        "set-spec-status": (("--spec", True), ("--status", True)),
        "set-adr-status": (("--adr", True), ("--status", True)),
        "set-idea-status": (("--idea", True), ("--status", True)),
        "set-release": (("--id", True), ("--name", False), ("--timeframe", False), ("--goal", False), ("--target-branch", False)),
        "set-release-settings": (("--active-release", True), ("--default-target-branch", True)),
        "set-project-name": (("--name", True),),
        "set-feature-branches": (("--enabled", True),),
        "set-lifecycle-phase": (("--phase", True),),
    }
    for name, flags in edit_specs.items():
        p = sub.add_parser(name)
        for flag, required in flags:
            kwargs = {"required": required}
            if flag == "--outcome": kwargs.update(default="pass", choices=("pass", "revise"))
            p.add_argument(flag, **kwargs)
        p.set_defaults(func=cmd_edit)

    p = sub.add_parser("bootstrap-project")
    p.add_argument("--target", required=True); p.add_argument("--name")
    p.add_argument("--no-epic0", action="store_true"); p.add_argument("--no-readme", action="store_true")
    p.add_argument("--design", action="store_true"); p.add_argument("--analyze", action="store_true")
    p.set_defaults(func=lambda a: _script(
        "bootstrap_governance.py", a.target,
        *(["--name", a.name] if a.name else []),
        *(["--no-epic0"] if a.no_epic0 else []),
        *(["--no-readme"] if a.no_readme else []),
        *(["--design"] if a.design else []),
        *(["--analyze"] if a.analyze else []),
    ))
    p = sub.add_parser("package-kit"); p.add_argument("--dest"); p.set_defaults(func=cmd_package)
    sub.add_parser("help").set_defaults(func=lambda _a: (parser.print_help() or 0))
    return parser


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="govern.py",
        description=project_description(),
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""Examples:
  ./govern.py dashboard
  ./govern.py new-epic --slug notifications --title "Notifications"
  ./govern.py new-story --epic-id <epic-id> --slug schema --title "Notification Schema" --release R1
  ./govern.py set-story-status --story 2.1 --status in_progress
  ./govern.py lint-docs --epic 2 --target stories
""",
    )
    parser.add_argument(
        "--version", action="version",
        version=f"{_SUITE_INFO.name} {_SUITE_INFO.version}",
        help="show the governance Suite version and exit",
    )
    parser.add_argument(
        "--info", action="store_true",
        help="show Suite and govern.py facade identity, then exit",
    )
    sub = parser.add_subparsers(dest="command", metavar="COMMAND")

    help_parser = register(sub, "help", "Show the command overview.", cmd_help)
    help_parser.set_defaults(root_parser=parser)

    update = register(sub, "update-governance", "Update governance assets from a checkout, archive, or GitHub source.", _update_governance_handoff)
    update.add_argument("--remote"); update.add_argument("--branch"); update.add_argument("--source"); update.add_argument("--archive"); update.add_argument("--target")
    update.add_argument("--include", action="append", default=[], metavar="PATH",
                        help="Treat an ambiguous legacy file as governance-owned (repeatable).")
    update.add_argument("--exclude", action="append", default=[], metavar="PATH",
                        help="Leave an ambiguous legacy file in place (repeatable).")
    update.add_argument("--force-tooling", action="store_true",
                        help="Replace locally modified govern.py and distributed governance scripts.")
    recovery = update.add_mutually_exclusive_group()
    recovery.add_argument("--resume", action="store_true", help="Resume an interrupted in-update directory migration.")
    recovery.add_argument("--rollback", action="store_true", help="Roll back an interrupted in-update directory migration.")
    register(sub, "governance-version", "Print the installed governance release.", lambda _a: _script("governance_stamp.py"))
    register(sub, "dashboard", "Regenerate the offline status dashboard.", lambda _a: _script("generate_status_dashboard.py"))
    register(sub, "sync-status", "Synchronize generated status and roadmap views.", lambda _a: _script("generate_status_dashboard.py", "--sync"))
    directory_migration = register(sub, "migrate-directories", "Preview or apply directory relocation.", cmd_migrate_directories)
    directory_migration.add_argument("--engine-dir", help="New relative location for governance engine assets")
    directory_migration.add_argument("--project-docs-dir", help="New relative location for project documents")
    directory_migration.add_argument("--include", action="append", default=[], metavar="PATH", help="Treat an ambiguous file as governance-owned (repeatable)")
    directory_migration.add_argument("--exclude", action="append", default=[], metavar="PATH", help="Leave an ambiguous file in place (repeatable)")
    directory_migration.add_argument("--apply", action="store_true", help="Apply the reviewed migration")
    migration_recovery = directory_migration.add_mutually_exclusive_group()
    migration_recovery.add_argument("--resume", action="store_true", help="Resume an interrupted migration")
    migration_recovery.add_argument("--rollback", action="store_true", help="Roll back an interrupted migration")
    register(sub, "resolve-document-identities", "Resolve proven collisions between workspace and shared numbered document IDs.", cmd_resolve_document_identities)
    next_id = register(sub, "next-id", "Print the next available four-digit number for a document type.", cmd_next_id)
    next_id.add_argument("document_type", help="epic, story, adr, prd, idea, design-spec, ux-design, handoff, or pr-report")
    next_id.add_argument("--epic-id", help="Required for Story numbering; selects its parent Epic")
    migration = register(sub, "migrate-document-ids", "Preview or transactionally normalize governed document IDs.", lambda a: _script(
        "migrate_document_ids.py",
        *( ["--apply"] if a.apply else []),
        *( ["--report", a.report] if a.report else []),
        *( ["--resume"] if a.resume else []),
        *( ["--rollback"] if a.rollback else []),
    ))
    migration.add_argument("--apply", action="store_true", help="Apply the reviewed mapping")
    migration.add_argument("--report", help="Write the mapping and outcome as JSON")
    recovery = migration.add_mutually_exclusive_group()
    recovery.add_argument("--resume", action="store_true", help="Resume an interrupted migration")
    recovery.add_argument("--rollback", action="store_true", help="Roll back an interrupted migration")
    register(sub, "test", "Run the repository test suite.", cmd_test)

    lint = register(sub, "lint-docs", "Audit generated views and governed documents.", cmd_lint_docs); add_reconcile_args(lint)
    diff = register(sub, "diff-docs", "Preview template reconciliation without writing.", cmd_reconcile); add_reconcile_args(diff); diff.set_defaults(mode="--dry-run")
    sync = register(sub, "sync-docs", "Reconcile governed documents to canonical templates.", cmd_reconcile); add_reconcile_args(sync); sync.set_defaults(mode="--fix")

    dashboard = register(sub, "dashboard-edit", "Serve the editable dashboard on 127.0.0.1.", cmd_dashboard_edit)
    dashboard.add_argument("--port", type=int); dashboard.add_argument("--no-open", action="store_true")

    def scaffold(name: str, func, help_text: str, *, epic=False, story=False, title=True, ident=False, slug=True):
        p = register(sub, name, help_text, func)
        if ident: p.add_argument("--id", type=_whole_number, required=True)
        if epic: p.add_argument("--epic-id", required=True)
        if story: p.add_argument("--story-num", type=_whole_number, required=True)
        if slug: p.add_argument("--slug", type=_slug, required=True)
        if title: p.add_argument("--title", required=True)
        return p

    epic = scaffold("new-epic", cmd_new_epic, "Scaffold an Epic using the next available ID.")
    epic.add_argument("--horizon", choices=("now", "near", "far"), default="far")
    story = scaffold("new-story", cmd_new_story, "Scaffold a Story using the next available ID in its Epic.", epic=True)
    story.add_argument("--release", type=_release)
    story.add_argument("--type", choices=STORY_TYPES[1:], help="Optional Story classification: story-issue or story-bug (default: story-spec)")
    scaffold("new-prd", cmd_new_prd, "Scaffold a PRD using the next available ID.")
    scaffold("new-idea", cmd_new_idea, "Scaffold an Idea using the next available ID.")
    scaffold("new-adr", cmd_new_adr, "Scaffold an ADR using the next available ID.")
    scaffold("new-design-spec", cmd_new_design_spec, "Scaffold a Feature Design Spec.")
    scaffold("new-ux-design", cmd_new_ux_design, "Scaffold a UX Design using the next available ID.")
    scaffold("new-design", cmd_new_design, "Scaffold the root DESIGN.md without overwriting.", slug=False, title=False)
    scaffold("new-handoff", cmd_new_handoff, "Scaffold an Epic handoff using the next available ID.", epic=True, slug=False, title=False)
    scaffold("new-pr", cmd_new_pr, "Scaffold a PR completion report using the next available ID.")

    edit_specs = {
        "set-story-status": (("--story", True), ("--status", True)),
        "verify-story": (("--story", True), ("--by", True), ("--outcome", False)),
        "complete-story": (("--story", True), ("--integration-commit", True), ("--checks", True), ("--merge-authorized-by", True), ("--integration-mode", False), ("--integration-evidence", False)),
        "set-story-deps": (("--story", True), ("--depends-on", True)),
        "set-story-release": (("--story", True), ("--release", True)),
        "set-story-rank": (("--story", True), ("--rank", True)),
        "set-story-tracking": (("--story", True), ("--branch", False), ("--target-branch", False), ("--review-url", False)),
        "set-epic": (("--epic", True), ("--horizon", True)),
        "set-epic-override": (("--epic", True), ("--status", True)),
        "set-spec-status": (("--spec", True), ("--status", True)),
        "set-adr-status": (("--adr", True), ("--status", True)),
        "set-idea-status": (("--idea", True), ("--status", True)),
        "set-release": (("--id", True), ("--name", False), ("--timeframe", False), ("--goal", False), ("--target-branch", False)),
        "set-release-settings": (("--active-release", True), ("--default-target-branch", True)),
        "set-project-name": (("--name", True),),
        "set-feature-branches": (("--enabled", True),),
        "set-lifecycle-phase": (("--phase", True),),
    }
    descriptions = {
        "set-story-status": "Set a Story status through validated governance editing.",
        "verify-story": "Record operator verification for an in-review Story.",
        "complete-story": "Complete a verified Story after target integration and final checks.",
        "set-story-deps": "Set a Story's predecessor IDs.",
        "set-story-release": "Assign a Story to a Release.",
        "set-story-rank": "Set a Story's Kanban rank.",
        "set-story-tracking": "Set a Story's branch, integration target and optional review URL.",
        "set-epic": "Set an Epic planning horizon.",
        "set-epic-override": "Set or clear an Epic status override.",
        "set-spec-status": "Set a design-spec status.",
        "set-adr-status": "Set an ADR status.",
        "set-idea-status": "Set an Idea status.",
        "set-release": "Add or update a configured Release.",
        "set-release-settings": "Set the active Release and project default target branch.",
        "set-project-name": "Set the governed project name.",
        "set-feature-branches": "Control feature-branch instructions in planned-Story prompts.",
        "set-lifecycle-phase": "Set the project lifecycle phase.",
    }
    for name, flags in edit_specs.items():
        command = register(sub, name, descriptions[name], cmd_edit)
        for flag, required in flags:
            kwargs = {"required": required}
            if flag == "--outcome": kwargs.update(default="pass", choices=("pass", "revise"))
            command.add_argument(flag, **kwargs)

    bootstrap = register(sub, "bootstrap-project", "Install governance into a target project.", lambda a: _script(
        "bootstrap_governance.py", a.target,
        *( ["--name", a.name] if a.name else []),
        *( ["--no-epic0"] if a.no_epic0 else []),
        *( ["--no-readme"] if a.no_readme else []),
        *( ["--design"] if a.design else []),
        *( ["--analyze"] if a.analyze else []),
    ))
    bootstrap.add_argument("--target", required=True); bootstrap.add_argument("--name")
    bootstrap.add_argument("--no-epic0", action="store_true"); bootstrap.add_argument("--no-readme", action="store_true")
    bootstrap.add_argument("--design", action="store_true"); bootstrap.add_argument("--analyze", action="store_true")
    package = register(sub, "package-kit", "Package the distributed governance kit.", cmd_package)
    package.add_argument("--dest")
    return parser


def _release(value: str) -> str:
    if not value.startswith("R") or not value[1:].isdigit():
        raise argparse.ArgumentTypeError("release must look like R1")
    return value


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.info:
        info = module_info()
        suite = suite_info()
        print(f"suite: {suite.name}")
        print(f"suite_version: {suite.version}")
        print(f"module: {info.name}")
        print(f"module_version: {info.version}")
        print(f"python_requires: {info.python_requires}")
        print(f"source_revision: {suite.source_revision or 'unavailable'}")
        return 0
    if not args.command:
        parser.print_help()
        return 0
    try:
        return int(args.func(args))
    except BrokenPipeError:
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
