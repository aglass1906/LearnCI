#!/usr/bin/env python3
"""The `.governance` stamp and release-notes parsing shared by the governance scripts.

`.governance` sits at the repository root and records which governance release a
project is on (`version`), where `./govern.py update-governance` pulls from (`source`,
`branch`), and the project `name`. The name is seeded once from the git folder
name and is then owned by the file, so a project can set a different display name. Optional
`story_branch_prefix` selects the default Story branch-name prefix. Optional
`use_feature_branches` controls whether planned-Story prompts direct agents to establish a feature
branch; it defaults to true. Both settings are project-owned and survive governance updates.
An optional `dashboard_port` pins the port `./govern.py dashboard-edit` listens on (default: a
free port); it is owned by the project and kept across updates. So is the optional
`ui_surfaces` (comma-separated surface names, default DEFAULT_UI_SURFACES) lists the Story `surfaces:`
values that mean a Story changes UI, so the dashboard prompts can point at `DESIGN.md`; when set it replaces the
defaults. So is the optional
`lifecycle_phase` (Story 1.36): one of LIFECYCLE_PHASES, read by the AI assistant to decide whether
compatibility code is warranted. Missing means unset.
The tool-written provenance fields (`commit`, `updated`, `previous_version`, `installed_by`,
`script_hash`; Story 1.35) say exactly which source the installed files came from. Unknown keys are kept.
Nothing here reads docs/STATUS.md.

Standard library only, so it distributes with the other governance scripts.
"""

from __future__ import annotations

import datetime
import hashlib
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlsplit

STAMP_FILE = ".governance"
RELEASE_NOTES_PATH = "engine/guides/GOVERNANCE-RELEASE-NOTES.md"
DEFAULT_SOURCE = "aglass1906/agent-os-governance"
DEFAULT_BRANCH = "master"
# Sources governance used to be published from. A project whose `.governance` still names one is moved
# to the current source the next time it updates (the files it just pulled carry this redirect).
RETIRED_SOURCES = {"aglass1906/agent-os": DEFAULT_SOURCE}


def canonical_source(source: str) -> str:
    """Return GitHub sources in ``owner/repository`` form.

    ``update-governance`` builds raw-content and clone URLs from this value, so
    accepting a full browser/clone URL here avoids accidentally nesting one
    GitHub URL inside another. Bare ``owner/repository`` values remain valid.
    """
    value = (source or "").strip()
    if not value:
        return ""

    repo_path = value
    if value.startswith("git@github.com:"):
        repo_path = value.split(":", 1)[1]
    else:
        parsed = urlsplit(value if "://" in value else "//" + value)
        if parsed.hostname and parsed.hostname.lower() == "github.com":
            repo_path = parsed.path.lstrip("/")
        elif value.lower().startswith("github.com/"):
            repo_path = value[len("github.com/"):]

    repo_path = repo_path.split("/tree/", 1)[0].split("/blob/", 1)[0]
    repo_path = repo_path.strip("/")
    if repo_path.endswith(".git"):
        repo_path = repo_path[:-4]
    parts = [part for part in repo_path.split("/") if part]
    if len(parts) == 2:
        value = "/".join(parts)

    return RETIRED_SOURCES.get(value, value)

# Compatibility stance of each phase, shown by `./govern.py set-lifecycle-phase` and the dashboard.
LIFECYCLE_PHASES = ("pre-release", "beta", "live", "maintenance")

# Story `surfaces:` values that mean the Story changes UI (Story 1.33). A project can replace the list with
# `ui_surfaces:` in `.governance`.
DEFAULT_UI_SURFACES = ("app", "web", "ui", "frontend", "mobile", "ios", "android", "desktop")

_STAMP_KEYS = (
    "name", "version", "source", "branch", "engine_dir", "project_docs_dir", "dashboard_port", "lifecycle_phase", "ui_surfaces",
    "story_branch_prefix", "use_feature_branches", "commit", "updated", "previous_version", "installed_by", "script_hash",
)
_STAMP_HEADER = (
    "# Written by `./govern.py update-governance`. Commit this file; do not hand-edit version.\n"
    "# Required `engine_dir` and `project_docs_dir` record installed locations.\n"
    "# `name` is seeded from the git folder name and may be edited freely.\n"
    "# Optional `dashboard_port: 8765` pins the port for `./govern.py dashboard-edit`.\n"
    "# Optional `ui_surfaces: web, app` lists the Story surfaces that mean UI work (default: app, web, ui, frontend, mobile, ios, android, desktop).\n"
    "# Optional `lifecycle_phase` (pre-release|beta|live|maintenance): set it with `./govern.py set-lifecycle-phase`.\n"
    "# Optional `story_branch_prefix` sets the default Story branch-name prefix.\n"
    "# Optional `use_feature_branches` (true|false) controls feature-branch instructions in planned-Story prompts (default: true).\n"
    "# `commit`, `updated`, `previous_version`, `installed_by` and `script_hash` are tool-written provenance.\n"
)


def read_stamp(root: Path) -> dict[str, str]:
    """Parse `key: value` lines; blank lines and `#` comments are ignored. Missing file -> {}."""
    path = root / STAMP_FILE
    if not path.exists():
        return {}
    stamp: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or ":" not in line:
            continue
        key, value = line.split(":", 1)
        key, value = key.strip(), value.strip()
        if key and value:
            stamp[key] = value
    return stamp


def write_stamp(root: Path, stamp: dict[str, str]) -> None:
    stamp = {"engine_dir": "governance", "project_docs_dir": "docs/governance", **stamp}
    # Story 1.64 replaced this project-owned exception list with engine classification.
    stamp.pop("non_delivery_commits", None)
    lines = [f"{key}: {stamp[key]}" for key in _STAMP_KEYS if stamp.get(key)]
    lines += [f"{key}: {value}" for key, value in stamp.items() if key not in _STAMP_KEYS and value]
    (root / STAMP_FILE).write_text(_STAMP_HEADER + "\n".join(lines) + "\n", encoding="utf-8")


def ui_surfaces(root: Path) -> list[str]:
    """Lower-case surface names that mean a Story changes UI: `ui_surfaces` in `.governance`, else the defaults."""
    raw = read_stamp(root).get("ui_surfaces", "")
    names = [s.strip().lower() for s in re.split(r"[,\[\]]", raw) if s.strip()]
    return names or list(DEFAULT_UI_SURFACES)


def utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def script_hash(root: Path, rels: list[str]) -> str:
    """Short SHA-256 over the given governance files as installed under `root` (missing files skipped).

    Changes when any of them is edited locally, so the dashboard can say the install was modified."""
    digest = hashlib.sha256()
    for rel in sorted(set(rels)):
        from governance_paths import GovernancePaths
        path = GovernancePaths.load(root).destination(rel)
        if path.is_file():
            digest.update(rel.encode("utf-8") + b"\0" + path.read_bytes() + b"\0")
    return digest.hexdigest()[:12]


def source_commit(checkout: Path) -> str:
    """HEAD of a local checkout, `-dirty` when tracked files have uncommitted changes; "" if unknown."""
    try:
        sha = subprocess.run(
            ["git", "-C", str(checkout), "rev-parse", "HEAD"],
            capture_output=True, text=True, check=True,
        ).stdout.strip()
        dirty = subprocess.run(
            ["git", "-C", str(checkout), "status", "--porcelain", "--untracked-files=no"],
            capture_output=True, text=True, check=True,
        ).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return ""
    return sha + ("-dirty" if dirty else "") if re.fullmatch(r"[0-9a-f]{40}", sha) else ""


def governance_info(root: Path) -> dict:
    """The stamp plus `modified`: True/False when the installed governance files do/do not match the
    recorded `script_hash`, None when that cannot be told (no hash recorded, or no bootstrap script)."""
    info: dict = dict(read_stamp(root))
    info["modified"] = None
    recorded = info.get("script_hash")
    if recorded:
        try:
            import bootstrap_governance  # sibling script; imported lazily to keep this module light

            info["modified"] = script_hash(root, bootstrap_governance.CANONICAL_GOVERNANCE_FILES) != recorded
        except Exception:
            pass
    return info


def git_folder_name(root: Path) -> str:
    """The project's folder name. In a linked worktree this is the main checkout's folder,
    not the worktree directory. Falls back to the directory name outside a git repo."""
    root = root.resolve()
    try:
        common = subprocess.run(
            ["git", "-C", str(root), "rev-parse", "--path-format=absolute", "--git-common-dir"],
            capture_output=True, text=True, check=True,
        ).stdout.strip()
        if common:
            common_path = Path(common)
            if common_path.name == ".git":
                return common_path.parent.name
            top = subprocess.run(
                ["git", "-C", str(root), "rev-parse", "--show-toplevel"],
                capture_output=True, text=True, check=True,
            ).stdout.strip()
            if top:
                return Path(top).name
    except (OSError, subprocess.CalledProcessError):
        pass
    return root.name


def project_name(root: Path, explicit: str | None = None) -> str:
    """Explicit name, else the stamp's `name`, else the git folder name."""
    return explicit or read_stamp(root).get("name") or git_folder_name(root)


@dataclass(frozen=True)
class ReleaseEntry:
    version: str
    title: str
    breaking: bool
    actions: tuple[str, ...]
    body: str


_ENTRY_HEADING = re.compile(r"^##\s+(\d{4}-\d{2}-\d{2}(?:\.\d+)?)\s+[—–-]\s+(.+?)\s*$")
_BREAKING = re.compile(r"\*\*Breaking:\*\*\s*(yes|no)", re.IGNORECASE)
_ACTION = re.compile(r"\*\*Action required:\*\*\s*(.+)", re.IGNORECASE)


def version_key(version: str) -> tuple[str, int]:
    """`2026-09-29` sorts before `2026-09-29.1` (a second release the same day)."""
    date, _, suffix = version.partition(".")
    return (date, int(suffix) if suffix.isdigit() else 0)


def parse_release_notes(text: str) -> list[ReleaseEntry]:
    """Entries are `## <version> — <title>` sections, newest first by convention."""
    entries: list[ReleaseEntry] = []
    current: dict | None = None

    def flush() -> None:
        if current:
            entries.append(
                ReleaseEntry(
                    version=current["version"],
                    title=current["title"],
                    breaking=current["breaking"],
                    actions=tuple(current["actions"]),
                    body="\n".join(current["lines"]).strip(),
                )
            )

    for line in text.splitlines():
        heading = _ENTRY_HEADING.match(line)
        if heading:
            flush()
            current = {"version": heading.group(1), "title": heading.group(2),
                       "breaking": False, "actions": [], "lines": []}
            continue
        if current is None:
            continue
        current["lines"].append(line)
        breaking = _BREAKING.search(line)
        if breaking:
            current["breaking"] = breaking.group(1).lower() == "yes"
        action = _ACTION.search(line)
        if action and action.group(1).strip().lower().rstrip(".") != "none":
            current["actions"].append(action.group(1).strip())
    flush()
    return entries


def entries_since(entries: list[ReleaseEntry], version: str | None) -> list[ReleaseEntry]:
    """Entries newer than `version`, oldest first. With no version (a project that predates
    the stamp) only entries that need action are returned, so its first upgrade surfaces
    exactly what it must do without replaying the whole history."""
    if version is None:
        picked = [e for e in entries if e.actions or e.breaking]
    else:
        picked = [e for e in entries if version_key(e.version) > version_key(version)]
    return sorted(picked, key=lambda e: version_key(e.version))


def latest_version(entries: list[ReleaseEntry]) -> str | None:
    return max((e.version for e in entries), key=version_key, default=None)


def main() -> int:
    """`./govern.py governance-version`: print the stamp and whether the installed files match it. No network."""
    from governance_paths import repository_root
    root = repository_root(Path(__file__))
    info = governance_info(root)
    if not info.get("version") and not info.get("commit"):
        print("Governance version unknown (no .governance stamp). Run `./govern.py update-governance`.")
        return 0
    for key in _STAMP_KEYS:
        if info.get(key):
            print(f"{key + ':':<18}{info[key]}")
    state = {True: "differ from the recorded hash (edited locally)", False: "match the recorded hash", None: "unknown"}
    print(f"{'files:':<18}{state[info['modified']]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
