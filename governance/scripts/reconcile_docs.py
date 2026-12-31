#!/usr/bin/env python3
"""Universal Document Reconciler & Linter for Agent OS.

Reconciles and lints repository documentation against canonical templates in docs/templates/.
Preserves 100% of engineering analysis, prose, diagrams, schemas, and task completion checkboxes.
Enforces structural alignment, frontmatter invariants, mandatory governance tasks, AI self-audit
checklists, and human verification procedures.

Usage examples:
  # Lint all active documentation (exit code 1 if drift detected)
  python3 scripts/reconcile_docs.py --check

  # Dry-run preview diff for Epic 30 stories
  python3 scripts/reconcile_docs.py --dry-run --epic 30 --target stories

  # Reconcile all in-progress and planned epics and stories
  python3 scripts/reconcile_docs.py --fix --status in_progress,planned

  # Reconcile specific epic and its stories
  python3 scripts/reconcile_docs.py --fix --epic 10
"""
from __future__ import annotations

import argparse
import datetime
import difflib
import glob
import os
import re
import sys
from pathlib import Path
from urllib.parse import quote

from document_identity import DocumentIdentity, DocumentKind, STORY_TYPES
from governance_paths import GovernancePaths, repository_root

REPO_ROOT = repository_root(Path(__file__))
PATHS = GovernancePaths.load(REPO_ROOT)
BACKLOG_DIR = PATHS.docs / "backlog"
TEMPLATES_DIR = PATHS.templates
ADR_DIR = PATHS.docs / "adr"
DESIGN_SPECS_DIR = PATHS.docs / "design-specs"
PRODUCT_DIR = PATHS.docs / "product"
IDEAS_DIR = PATHS.docs / "ideas"
HANDOFFS_DIR = PATHS.docs / "history" / "handoffs"
DESIGN_MD = REPO_ROOT / "DESIGN.md"


def _configured_header(header: str) -> str:
    """Render canonical path labels without rewriting document body/evidence."""
    prefix = PATHS.docs.relative_to(REPO_ROOT).as_posix()
    return re.sub(r"(?<=`)docs/", prefix + "/", header)


# Headings a project's DESIGN.md must keep (matched on the text, so numbering may change).
# Mirrors docs/templates/DESIGN-TEMPLATE.md. The file itself is optional; see missing_design_headings.
DESIGN_REQUIRED_HEADINGS = [
    "Principles",
    "Layout",
    "Navigation and Information Architecture",
    "Components and Patterns",
    "Visual Tokens",
    "Content and Microcopy",
    "States",
    "Accessibility Minimums",
    "Do and Do Not",
    "Decision Log",
    "If Unsure, Ask",
]

# Project-neutral defaults. This file and docs/templates/*.md are distributed to other
# projects (bootstrap_project / package-kit), so nothing here may name one project's
# stack; a project customizes them after bootstrap (see the Post-Bootstrap Customization
# Checklist). EPIC_TESTING_PROTOCOL_BLOCK and EPIC_ACCEPTANCE_GATES_BLOCK below mirror
# docs/templates/EPIC-TEMPLATE.md — this file is the source of truth; keep both in sync.
DEFAULT_SURFACES = ["app"]

STATUS_PILLS = {
    "planned": "🟦 Planned",
    "in_progress": "🟨 In Progress",
    "in_review": "🟧 In Review",
    "closing": "🟪 Close-out",
    "completed": "✅ Completed",
    "accepted": "🟢 Accepted",
    "living": "🟢 Living",
    "approved": "🟢 Approved",
    "draft": "🟦 Draft",
    "review": "🟨 Review",
    "archived": "📦 Archived",
    "superseded": "📦 Superseded",
    "proposed": "🟦 Proposed",
    "exploring": "🟨 Exploring",
    "graduated": "🟢 Graduated",
    "parked": "📦 Parked",
    "discarded": "🚫 Discarded",
}

AI_SELF_AUDIT_BLOCK = """### AI Self-Audit & Defect Remediation (Mandatory for Code Changes)
> *The AI agent MUST complete this audit and resolve all issues prior to marking the story completed or submitting work.*
- [ ] **Diff Hygiene**: Inspect `git diff` to verify only intended files/lines were touched. Ensure no leftover debugging statements, temporary prints, or commented-out code.
- [ ] **Defect & Regression Triage**: Investigate and fix any newly failing tests, compilation errors, or linter warnings immediately. Never bypass or silence failing checks.
- [ ] **Documentation Reconciliation**: Verify that relevant design specs (`docs/design-specs/`) and architecture docs (`docs/architecture/`) were updated to reflect actual shipped behavior, contracts, and flags.
- [ ] **Handoff Document Maintenance**: Updated the relevant `docs/history/handoffs/HANDOFF-####-<slug>.md` with commit log, test command outputs, and next-story guidance for subsequent agents.
- [ ] **Edge Cases & Error Handling**: Verify null/nil safety, error boundary captures, network timeouts, and boundary condition inputs.
- [ ] **State & Resource Teardown**: Confirm scratch databases, temp files, ephemeral worktrees, and test processes have been safely cleaned up."""

EPIC_ACCEPTANCE_GATES_BLOCK = """### Mandatory Acceptance Gate for Every Story
Before marking any story complete, the implementing agent must:
1. Self-audit code, schema, and protocol contracts for diff hygiene and defect remediation.
2. Reconcile living design documentation (`docs/design-specs/` or `docs/architecture/`) to ensure code and specs never diverge.
3. Execute the project's automated test suite and document the human verification procedure.
4. Record commands, outputs, and verification evidence in the story handoff.

### Two-Tier Documentation Invariant
- **Tier 1 (Story Task — Mandatory)**: Every code story that modifies APIs, schemas, UI states, or invariants must include an atomic task to update the corresponding feature design spec (`docs/design-specs/`) or architecture spec (`docs/architecture/`).
- **Tier 2 (Epic Story — Large Initiatives)**: For complex multi-story Epics (5+ stories or major architectural initiatives), scope a concluding story (e.g. `Story X.Z — Subsystem Architectural Consolidation, Sequence Diagrams & Runbook`) to synthesize end-to-end system flows and operator runbooks."""

EPIC_TESTING_PROTOCOL_BLOCK = """### Mandatory 3-Phase Testing Protocol
```bash
# Phase 1: Setup
<provision test fixtures / services>

# Phase 2: Test Execution
<run your test suite>
<primary build command>

# Phase 3: Teardown & Cleanup
<reset test fixtures / services>
git worktree prune
<purge scratch files>
git status --short
```"""


def parse_frontmatter(content: str) -> tuple[dict[str, any], str]:
    """Parse YAML frontmatter and return (dict, remaining_body)."""
    if not content.startswith("---"):
        return {}, content
    parts = content.split("---", 2)
    if len(parts) < 3:
        return {}, content
    fm_raw = parts[1]
    body = parts[2].lstrip("\n")

    data: dict[str, any] = {}
    current_list_key = None
    for line in fm_raw.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("- ") and current_list_key:
            item = stripped[2:].strip().strip("\"'")
            if isinstance(data.get(current_list_key), list):
                data[current_list_key].append(item)
            else:
                data[current_list_key] = [item]
            continue
        if ":" in stripped:
            k, v = stripped.split(":", 1)
            k = k.strip()
            v_val = v.strip()
            # If value is quoted, preserve quoted content and ignore # inside quotes
            if v_val.startswith('"') and '"' in v_val[1:]:
                close_idx = v_val.rfind('"')
                v = v_val[1:close_idx]
                current_list_key = None
                data[k] = v
            elif v_val.startswith("'") and "'" in v_val[1:]:
                close_idx = v_val.rfind("'")
                v = v_val[1:close_idx]
                current_list_key = None
                data[k] = v
            else:
                if " #" in v_val:
                    v_val = v_val.split(" #", 1)[0]
                v = v_val.strip().strip("\"'")
                if not v:
                    current_list_key = k
                    data[k] = []
                else:
                    current_list_key = None
                    data[k] = v
        else:
            current_list_key = None
    return data, body


def strip_trailing_hr(text: str) -> str:
    """Strips trailing horizontal rules and whitespace."""
    text = text.strip()
    while text.endswith("---"):
        text = text[:-3].strip()
    return text


def quoted_frontmatter_keys(content: str) -> set[str] | None:
    """Returns the scalar keys the file's own frontmatter writes in quotes, or None
    when the file has no frontmatter. Lets serialize_frontmatter() reproduce a file's
    existing quoting style instead of imposing one."""
    if not content.startswith("---"):
        return None
    parts = content.split("---", 2)
    if len(parts) < 3:
        return None
    quoted = set()
    for line in parts[1].splitlines():
        m = re.match(r"^([A-Za-z_][\w-]*):\s*([\"'])", line)
        if m:
            quoted.add(m.group(1))
    return quoted


_YAML_SPECIAL_START = re.compile(r"""^[\s\[\]{}&*!|>'"%@`#?:,-]""")
_YAML_RESERVED = re.compile(r"^(true|false|yes|no|on|off|null|~)$|^[-+]?[\d._]+$", re.IGNORECASE)


def yaml_scalar_needs_quotes(v: str) -> bool:
    """True when a plain (unquoted) YAML scalar would be misread or invalid."""
    return (
        not v
        or v != v.strip()
        or bool(_YAML_SPECIAL_START.match(v))
        or bool(_YAML_RESERVED.match(v))
        or ": " in v
        or " #" in v
        or v.endswith(":")
    )


def serialize_frontmatter(data: dict[str, any], orig_content: str | None = None) -> str:
    """Serialize metadata dict into YAML frontmatter string. Scalars are quoted only
    when YAML requires it, or when the original file already quoted that key (or,
    for a key the original lacks, when the original quotes its scalars at all) — so
    --fix never restyles a file that is already correct."""
    orig_quoted = quoted_frontmatter_keys(orig_content) if orig_content else None
    lines = ["---"]
    for k, v in data.items():
        if isinstance(v, list):
            lines.append(f"{k}:")
            for item in v:
                lines.append(f"  - {item}")
        elif isinstance(v, (int, float, bool)):
            lines.append(f"{k}: {v}")
        else:
            v_str = str(v)
            if v_str.startswith('"') and v_str.endswith('"') and len(v_str) > 1:
                lines.append(f"{k}: {v_str}")
                continue
            if orig_quoted is None:
                quote = False
            elif k in orig_quoted:
                quote = True
            else:
                quote = bool(orig_quoted)
            if quote or yaml_scalar_needs_quotes(v_str):
                lines.append(f'{k}: "{v_str}"')
            else:
                lines.append(f"{k}: {v_str}")
    lines.append("---")
    return "\n".join(lines)


def preserve_extra_frontmatter(new_fm: dict[str, any], orig_fm: dict[str, any]) -> dict[str, any]:
    """Appends any frontmatter field present in the original file but not already
    recomputed onto new_fm, in its original order. Each reconcile_*() function only
    explicitly rebuilds the handful of fields its own template governs; without this,
    any other field present on the file (a template-declared one like an ADR's
    `consulted:`, or a legitimate custom field) is silently dropped on --fix."""
    for k, v in orig_fm.items():
        if k not in new_fm:
            new_fm[k] = v
    return new_fm


def get_epic_num_from_str(s: str) -> int | None:
    try:
        identity = DocumentIdentity.parse(s)
        if identity.kind is DocumentKind.EPIC:
            return identity.sequence
        if identity.kind is DocumentKind.STORY and identity.parent:
            return identity.parent.sequence
    except ValueError:
        pass
    m = re.search(r"EPIC[-_](?:[0-9a-f]{6}[-_])?(\d+)", s, re.IGNORECASE)
    if m:
        return int(m.group(1))
    m = re.search(r"epic[-_](\d+)", s, re.IGNORECASE)
    if m:
        return int(m.group(1))
    return None


def get_workspace_from_str(s: str) -> str | None:
    try:
        identity = DocumentIdentity.parse(s)
        if identity.effective_workspace_id:
            return identity.effective_workspace_id
    except ValueError:
        pass
    m = re.search(r"(?:EPIC|STORY)[-_]([0-9a-f]{6})[-_]", s, re.IGNORECASE)
    return m.group(1).lower() if m else None


def lookup_epic_metadata(lookup: dict, epic_id: str) -> dict | None:
    number = get_epic_num_from_str(epic_id)
    if number is None:
        return None
    workspace = get_workspace_from_str(epic_id)
    exact = lookup.get((workspace, number))
    if exact:
        return exact
    candidates = [value for (ws, num), value in lookup.items() if num == number]
    return candidates[0] if len(candidates) == 1 else None


def get_story_coords_from_str(s: str) -> tuple[int, int] | None:
    try:
        identity = DocumentIdentity.parse(s)
        if identity.kind is DocumentKind.STORY and identity.parent:
            return identity.parent.sequence, identity.sequence
    except ValueError:
        pass
    m = re.search(r"STORY[-_](?:[0-9a-f]{6}[-_])?(\d+)\.(\d+)", s, re.IGNORECASE)
    if m:
        return int(m.group(1)), int(m.group(2))
    return None


def find_dir_missing_readme_row(dir_path: Path, readme_path: Path, patterns: tuple[str, ...] = ("*.md",)) -> list[str]:
    """Returns files under dir_path matching `patterns` (globs relative to dir_path)
    whose filename has no mention in readme_path — this repo's "Mandatory Folder Index
    Registration" rule (AGENTS.md), automated. A simple substring check is sufficient
    since a README always links a document by its literal filename
    (`[`FILENAME.md`](./FILENAME.md)`). Returned entries are paths relative to dir_path.
    Detection only: a real row needs a human-written summary."""
    if not dir_path.exists():
        return []
    readme_text = readme_path.read_text(encoding="utf-8") if readme_path.exists() else ""
    missing = []
    for pattern in patterns:
        for sf in sorted(dir_path.glob(pattern)):
            if sf.name == "README.md":
                continue
            if sf.name not in readme_text:
                missing.append(sf.relative_to(dir_path).as_posix())
    return missing


# (directory, README, globs) for every folder AGENTS.md's Mandatory Folder Index
# Registration rule covers. docs/backlog is indexed per Epic plan (`epic-*/EPIC-*.md`);
# the pre-governance top-level PHASE-*.md plans there are historical and deliberately
# not indexed.
GOVERNED_README_INDEXES: list[tuple[Path, Path, tuple[str, ...]]] = [
    (BACKLOG_DIR, BACKLOG_DIR / "README.md", ("epic-*/EPIC-*.md",)),
    (ADR_DIR, ADR_DIR / "README.md", ("*.md",)),
    (PRODUCT_DIR, PRODUCT_DIR / "README.md", ("*.md",)),
    (IDEAS_DIR, IDEAS_DIR / "README.md", ("*.md",)),
    (DESIGN_SPECS_DIR, DESIGN_SPECS_DIR / "README.md", ("*.md",)),
    (HANDOFFS_DIR.parent, HANDOFFS_DIR.parent / "README.md", ("handoffs/*.md", "audits-and-runbooks/*.md", "prs/*.md")),
    (TEMPLATES_DIR.parent / "user-guides", TEMPLATES_DIR.parent / "user-guides" / "README.md", ("*.md",)),
    (TEMPLATES_DIR.parent / "architecture", TEMPLATES_DIR.parent / "architecture" / "README.md", ("*.md",)),
    (TEMPLATES_DIR, TEMPLATES_DIR / "README.md", ("*.md",)),
]


def find_all_missing_readme_rows() -> list[tuple[str, str]]:
    """Returns (repo-relative document path, repo-relative README path) for every
    governed document with no row in its folder's README."""
    out = []
    for dir_path, readme_path, patterns in GOVERNED_README_INDEXES:
        readme_rel = readme_path.relative_to(REPO_ROOT).as_posix()
        for rel in find_dir_missing_readme_row(dir_path, readme_path, patterns):
            out.append(((dir_path / rel).relative_to(REPO_ROOT).as_posix(), readme_rel))
    return out


def _doc_title(path: Path) -> str:
    """The `title:` of a document's frontmatter, else its first heading, else its file stem."""
    text = path.read_text(encoding="utf-8")
    m = re.search(r"^title:\s*[\"']?(.+?)[\"']?\s*(?:#.*)?$", text, re.M)
    if m:
        return m.group(1).strip()
    m = re.search(r"^#\s+(.+)$", text, re.M)
    return (m.group(1).strip() if m else path.stem)


def _index_row(headers: list[str], doc: Path, readme_dir: Path) -> str:
    """A stub README index row for `doc`, one cell per header (Story 1.41). Link, number, title and
    Epic status/count are filled from the document; anything a person must write is left blank."""
    rel = doc.relative_to(readme_dir).as_posix()
    is_epic = doc.name.startswith("EPIC-")
    title = _doc_title(doc)
    cells = []
    for h in headers:
        key = h.strip().lower()
        if key == "epic directory":
            cells.append(f"[`{doc.parent.name}`](./{rel})")
        elif key in ("document", "guide", "template"):
            cells.append(f"[`{doc.name}`](./{rel})")
        elif key == "number":
            m = re.match(r"(\d+)", doc.name)
            cells.append(m.group(1) if m else "")
        elif key == "title":
            cells.append(f"**{title}**")
        elif key in ("summary", "decision summary"):
            cells.append(title)
        elif key == "story count":
            n = len(list((doc.parent / "stories").glob("STORY-*.md")))
            cells.append(f"{n} stor{'y' if n == 1 else 'ies'}")
        elif key == "story specifications":
            cells.append(f"[`stories/`](./{doc.parent.relative_to(readme_dir).as_posix()}/stories/)")
        elif key == "status":
            cells.append("⬜ Planned" if is_epic else "")
        else:
            cells.append("")
    return "| " + " | ".join(cells) + " |"


def add_missing_readme_rows() -> list[tuple[str, str]]:
    """Append a stub row to the folder README of every governed document that has none. The row is
    a starting point: Summary and similar human columns hold the document title until someone
    improves them. Returns the (document, README) pairs it fixed."""
    fixed = []
    for dir_path, readme_path, patterns in GOVERNED_README_INDEXES:
        if not readme_path.exists():
            continue
        for rel in find_dir_missing_readme_row(dir_path, readme_path, patterns):
            lines = readme_path.read_text(encoding="utf-8").split("\n")
            head = next((i for i, ln in enumerate(lines) if ln.startswith("|") and i + 1 < len(lines) and re.match(r"^\|[\s:|-]+\|$", lines[i + 1])), None)
            if head is None:
                continue
            end = head + 2
            while end < len(lines) and lines[end].startswith("|"):
                end += 1
            headers = [c for c in lines[head].strip().strip("|").split("|")]
            lines.insert(end, _index_row(headers, dir_path / rel, readme_path.parent))
            readme_path.write_text("\n".join(lines), encoding="utf-8")
            fixed.append(((dir_path / rel).relative_to(REPO_ROOT).as_posix(), readme_path.relative_to(REPO_ROOT).as_posix()))
    return fixed


def missing_design_headings(design_path: Path = DESIGN_MD) -> list[str]:
    """Required headings absent from DESIGN.md. Empty when the file does not exist: many
    governed projects have no UI, so the file is never required, only checked when present."""
    if not design_path.exists():
        return []
    found = {
        re.sub(r"^\d+\.\s*", "", m.group(1)).strip().lower()
        for m in re.finditer(r"^##\s+(.+?)\s*$", design_path.read_text(encoding="utf-8"), re.MULTILINE)
    }
    return [h for h in DESIGN_REQUIRED_HEADINGS if h.lower() not in found]


def load_epic_metadata_lookup() -> dict[tuple[str | None, int], dict[str, any]]:
    """Loads epic metadata indexed by workspace and numeric Epic component."""
    lookup = {}
    for ed in glob.glob(str(BACKLOG_DIR / "epic-*")):
        ed_path = Path(ed)
        if not ed_path.is_dir():
            continue
        epic_files = [f for f in ed_path.glob("EPIC-*.md")]
        if not epic_files:
            continue
        ef = epic_files[0]
        content = ef.read_text(encoding="utf-8")
        fm, body = parse_frontmatter(content)
        epic_num = get_epic_num_from_str(ef.name)
        if epic_num is None:
            continue
        title = fm.get("title")
        if not title:
            m_title = re.search(r"#\s+(?:Epic|Phase)\s+\d+[\s—\-]+([^\n]+)", body)
            title = m_title.group(1).strip() if m_title else ef.stem
        # clean title
        title = title.strip("\"'")
        status = fm.get("status") or "planned"
        lookup[(get_workspace_from_str(ef.name), epic_num)] = {
            "num": epic_num,
            "dir_path": ed_path,
            "file_path": ef,
            "title": title,
            "status": status,
            "surfaces": fm.get("surfaces", list(DEFAULT_SURFACES)),
            "frontmatter": fm,
        }
    return lookup


def generate_human_verification_flow(story_id: str, title: str, surfaces: list[str]) -> str:
    """Generates a contextual, surface-tailored human verification procedure."""
    t_clean = title.strip(" \"'")
    
    prereqs = """- Project development environment configured and the change under test deployed locally.
- Relevant services and test runners available."""
    s1_action = f"Initialize baseline state for {t_clean}."
    s1_out = "System reports ready and operational."
    s2_action = f"Execute the primary user-facing scenario for {t_clean}."
    s2_out = "Deliverable executes successfully and satisfies acceptance criteria."
    s3_action = "Reload or restart the affected surface and inspect logs and persisted state."
    s3_out = "State persists faithfully; outputs adhere to the project's schemas and contracts."
    s4_action = "Test boundary inputs, invalid conditions, or a dropped connection."
    s4_out = "Failures are handled deterministically with informative error reporting."

    return f"""## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Provides explicit, step-by-step instructions for human operator validation.*

### Prerequisites
{prereqs}

### Step-by-Step Verification Flow
1. **Step 1: Initial State & Navigation**:
   - **Action**: {s1_action}
   - **Expected Outcome**: {s1_out}
2. **Step 2: Trigger Primary Functional Action**:
   - **Action**: {s2_action}
   - **Expected Outcome**: {s2_out}
3. **Step 3: Verify Persistence & Feedback**:
   - **Action**: {s3_action}
   - **Expected Outcome**: {s3_out}
4. **Step 4: Edge Case / Failure Path**:
   - **Action**: {s4_action}
   - **Expected Outcome**: {s4_out}

### Operator Sign-Off
- [ ] **Human Verification Verified By**: `[Operator Name / Handle]`
- [ ] **Verification Date**: `YYYY-MM-DD`
- [ ] **Outcome**: Pass / Needs Revision"""


def reconcile_story(file_path: Path, epic_lookup: dict[tuple[str | None, int], dict[str, any]]) -> tuple[str, bool]:
    """Reconciles a story file to match STORY-TEMPLATE.md. Returns (new_content, changed)."""
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    # 1. Coordinate Discovery
    story_coords = get_story_coords_from_str(file_path.name)
    epic_num = story_coords[0] if story_coords else None
    story_num = story_coords[1] if story_coords else None

    story_id = fm.get("id") or (f"STORY-{epic_num}.{story_num}" if epic_num is not None else file_path.stem)
    epic_id = fm.get("epic_id") or (f"EPIC-{epic_num}" if epic_num is not None else "EPIC-X")

    # Title extraction
    title = fm.get("title")
    if not title:
        m_title = re.search(r"^#\s+Story\s+\d+\.\d+[\s—\-]+([^\n]+)", body, re.MULTILINE)
        if m_title:
            title = m_title.group(1).strip()
        else:
            # derive from filename
            name_parts = file_path.stem.split("-", 2)
            title = name_parts[2].replace("-", " ").title() if len(name_parts) > 2 else file_path.stem

    title = title.strip("\"'")
    status = fm.get("status", "planned").lower()
    if status not in STATUS_PILLS:
        status = "planned"

    surfaces = fm.get("surfaces")
    if not surfaces or not isinstance(surfaces, list):
        surfaces = list(DEFAULT_SURFACES)

    story_ws = get_workspace_from_str(file_path.name)
    epic_ws = get_workspace_from_str(epic_id) or story_ws
    epic_meta = epic_lookup.get((epic_ws, epic_num)) if epic_num is not None else None
    if epic_meta is None and epic_num is not None:
        epic_meta = epic_lookup.get((None, epic_num))
    epic_title = epic_meta["title"] if epic_meta else f"Epic {story_ws + '-' if story_ws else ''}{epic_num}"
    epic_file_name = epic_meta["file_path"].name if epic_meta else f"EPIC-{epic_num}.md"
    epic_dir_name = epic_meta["dir_path"].name if epic_meta else f"epic-{epic_num}"

    # Build standardized frontmatter
    new_fm = {
        "id": story_id,
        "epic_id": epic_id,
        "title": title,
        "type": fm.get("type") if fm.get("type") in STORY_TYPES else "story-spec",
        "status": status,
        "surfaces": surfaces,
        "parent_epic": f"{PATHS.docs.relative_to(REPO_ROOT).as_posix()}/backlog/{epic_dir_name}/{epic_file_name}",
    }
    if "design_spec" in fm:
        new_fm["design_spec"] = fm["design_spec"]
    if "adrs" in fm:
        new_fm["adrs"] = fm["adrs"]
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    # Rewrite any legacy docs/roadmap/ links in body
    body = body.replace("docs/roadmap/", "docs/backlog/")

    # 2. Decompose body into sections
    sections = re.split(r"\n(?=## \d+\.)", body)

    # Standard header block (Section 0)
    status_pill = STATUS_PILLS.get(status, "🟦 Planned")
    status_break = "<br>" if status in ("in_review", "closing") else "  "
    story_label = f"{story_ws + '-' if story_ws else ''}{epic_num}.{story_num}"
    new_header = f"""# Story {story_label} — {title}

> **Parent Epic:** [Epic {epic_ws + '-' if epic_ws else ''}{epic_num} — {epic_title}](../{epic_file_name}){'  '}
> **Status:** {status_pill}{status_break}
> **Living Tracker:** [`docs/STATUS.md`](../../../STATUS.md)

---"""
    new_header = _configured_header(new_header)

    sec_map: dict[int, str] = {}
    for s in sections[1:]:
        m_num = re.match(r"## (\d+)\.", s.strip())
        if m_num:
            sec_num = int(m_num.group(1))
            sec_map[sec_num] = s.strip()

    # Reconcile Section 1 (Executive Summary)
    sec1 = sec_map.get(1, "")
    if sec1:
        # Check if it has generic placeholder
        if "Delivers concrete, testable value to the operator" in sec1 and "As " not in sec1:
            sec1 = f"""## 1. Executive Summary & User/Operator Benefit
As an operator, I want {title.lower()} so that the system reliably supports {title.lower()} with robust validation and high usability."""
    else:
        sec1 = f"""## 1. Executive Summary & User/Operator Benefit
As an operator, I want {title.lower()} so that the system reliably supports {title.lower()} with robust validation and high usability."""

    # Reconcile Section 2 (Scope & Technical Requirements)
    sec2 = sec_map.get(2, "")
    if not sec2:
        sec2 = f"""## 2. Scope & Technical Requirements
- **Deliverables**: {title}
- **Invariants**: Strictly follow platform guidelines and avoid silent failures."""

    # Reconcile Section 3 (Atomic Tasks)
    sec3 = sec_map.get(3, "")
    if not sec3:
        sec3 = f"""## 3. Atomic Tasks
- [ ] **Task {epic_num}.{story_num}.1**: Implement domain logic and contracts for {title}.
- [ ] **Task {epic_num}.{story_num}.2**: Wire UI, service, or protocol integration.
- [ ] **Task {epic_num}.{story_num}.3**: Automated test coverage and verification."""

    # Check for standard governance tasks in sec3
    has_doc_recon = "Documentation reconciliation" in sec3 or "documentation reconciliation" in sec3
    has_handoff = "Session handoff" in sec3 or "session handoff" in sec3

    sec3 = strip_trailing_hr(sec3)
    if not has_doc_recon or not has_handoff:
        # Determine highest existing task number
        task_nums = [int(m.group(1)) for m in re.finditer(rf"Task\s+{epic_num}\.{story_num}\.(\d+)", sec3, re.IGNORECASE)]
        next_num = max(task_nums) + 1 if task_nums else 4
        tasks_to_add = []
        if not has_doc_recon:
            tasks_to_add.append(f"- [ ] **Task {epic_num}.{story_num}.{next_num}**: Documentation reconciliation — update relevant design spec in docs/design-specs/ or architecture spec in docs/architecture/ with shipped behavior, contracts, and flags.")
            next_num += 1
        if not has_handoff:
            tasks_to_add.append(f"- [ ] **Task {epic_num}.{story_num}.{next_num}**: Session handoff — update the relevant docs/history/handoffs/HANDOFF-####-<slug>.md with test evidence, git commits, and next steps.")
        sec3 = sec3.rstrip() + "\n" + "\n".join(tasks_to_add)

    # Reconcile Section 4 (Acceptance Gates & AI Self-Audit)
    sec4 = sec_map.get(4, "")
    if sec4:
        # Normalize heading to ## 4. Acceptance Gates & AI Self-Audit
        sec4_lines = sec4.splitlines()
        sec4_lines[0] = "## 4. Acceptance Gates & AI Self-Audit"
        sec4_body = "\n".join(sec4_lines)

        # Check if AI Self-Audit block exists
        if "AI Self-Audit & Defect Remediation" not in sec4_body:
            ai_audit_block = AI_SELF_AUDIT_BLOCK
            sec4_body = strip_trailing_hr(sec4_body) + "\n\n" + ai_audit_block
        sec4 = sec4_body
    else:
        ai_audit_block = AI_SELF_AUDIT_BLOCK
        sec4 = f"""## 4. Acceptance Gates & AI Self-Audit

### Automated Verification Gates
- [ ] `<run your test suite>`
- [ ] `<primary build command>`

{ai_audit_block}"""

    # Reconcile Section 5 (Human Verification Procedure)
    sec5 = sec_map.get(5, "")
    if not sec5 or "Human Verification" not in sec5:
        sec5 = generate_human_verification_flow(story_id, title, surfaces)

    # Assemble complete content with single dividers
    assembled_body = f"""{new_header}

{strip_trailing_hr(sec1)}

---

{strip_trailing_hr(sec2)}

---

{strip_trailing_hr(sec3)}

---

{strip_trailing_hr(sec4)}

---

{strip_trailing_hr(sec5)}
"""
    # Section 6 (Delivery & Evidence) is written at Story close-out; preserve
    # it when present, never synthesize it.
    sec6 = sec_map.get(6, "")
    if sec6.startswith("## 6. Delivery & Evidence"):
        assembled_body = assembled_body.rstrip() + "\n\n---\n\n" + strip_trailing_hr(sec6) + "\n"
    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + assembled_body.strip() + "\n"
    changed = assembled != orig_content
    return assembled, changed


def reconcile_epic(file_path: Path, stories: list[Path]) -> tuple[str, bool]:
    """Reconciles an epic plan file to match EPIC-TEMPLATE.md. Returns (new_content, changed)."""
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    epic_num = get_epic_num_from_str(file_path.name)
    epic_id = fm.get("id") or (f"EPIC-{epic_num}" if epic_num is not None else "EPIC-X")

    title = fm.get("title")
    if not title:
        m_title = re.search(r"^#\s+(?:Epic|Phase)\s+\d+[\s—\-]+([^\n]+)", body, re.MULTILINE)
        if m_title:
            title = m_title.group(1).strip()
        else:
            title = file_path.stem.replace(f"EPIC-{epic_num}-", "").replace("-", " ").title()
    title = title.strip("\"'")

    surfaces = fm.get("surfaces")
    if not surfaces or not isinstance(surfaces, list):
        surfaces = list(DEFAULT_SURFACES)

    today = datetime.date.today().isoformat()
    created = fm.get("created", today)
    updated = fm.get("updated", today)

    # Count stories done vs total
    stories_total = len(stories)
    stories_done = 0
    stories_started = 0
    story_rows = []
    for s_path in sorted(stories):
        s_content = s_path.read_text(encoding="utf-8")
        s_fm, s_body = parse_frontmatter(s_content)
        s_status = s_fm.get("status", "planned").lower()
        if s_status == "completed":
            stories_done += 1
        if s_status in ("completed", "in_progress", "in_review", "closing"):
            stories_started += 1
        s_coords = get_story_coords_from_str(s_path.name)
        s_ws = get_workspace_from_str(s_path.name)
        s_label = f"Story {s_ws + '-' if s_ws else ''}{s_coords[0]}.{s_coords[1]}" if s_coords else s_path.stem
        s_title = s_fm.get("title", s_label).strip("\"'")
        s_pill = STATUS_PILLS.get(s_status, "🟦 Planned")
        story_rows.append(f"| [`{s_label}`](./stories/{s_path.name}) | {s_title} | {s_pill} | [`{s_fm.get('id', s_label)}`](./stories/{s_path.name}) |")

    # Authoritative status resolution: when the epic has stories, its status is
    # derived from them. STATUS.md is a generated view and is never read here
    # (ADR 0016); an epic with no stories keeps its own frontmatter status.
    if (fm.get("status") or "").lower() in ("archived", "living"):
        # An explicit override (set by `./govern.py set-epic-override`) wins over the Stories,
        # matching generate_status_dashboard._effective_epic_status().
        status = fm["status"].lower()
    elif stories_total > 0:
        if stories_done == stories_total:
            status = "completed"
        elif stories_started > 0:
            status = "in_progress"
        else:
            status = "planned"
    elif fm.get("status") and fm.get("status").lower() in STATUS_PILLS:
        status = fm.get("status").lower()
    else:
        status = "planned"

    new_fm = {
        "id": epic_id,
        "title": title,
        "type": "epic-plan",
        "status": status,
        "created": created,
        "updated": updated,
    }
    if "design_spec" in fm:
        new_fm["design_spec"] = fm["design_spec"]
    if "adrs" in fm:
        new_fm["adrs"] = fm["adrs"]
    new_fm["surfaces"] = surfaces
    new_fm["stories_total"] = stories_total
    new_fm["stories_done"] = stories_done
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    # Rewrite any legacy docs/roadmap/ links in body
    body = body.replace("docs/roadmap/", "docs/backlog/")

    # Standard Category & Status header block
    status_pill = STATUS_PILLS.get(status, "🟦 Planned")
    epic_ws = get_workspace_from_str(file_path.name)
    new_header = f"""# Epic {epic_ws + '-' if epic_ws else ''}{epic_num} — {title}

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** {status_pill}  
> **Master Epic Backlog:** [`docs/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---"""
    new_header = _configured_header(new_header)

    # Parse sections split by \n(?=## )
    raw_sections = re.split(r"\n(?=## )", body)
    
    # Process each section:
    processed_sections = []
    has_story_breakdown = False
    has_testing_strategy = False

    for s in raw_sections[1:]:
        s_clean = strip_trailing_hr(s.strip())
        if not s_clean:
            continue
        
        # Check if this section is the Story Breakdown section
        if ("| Story |" in s_clean or "Story Breakdown" in s_clean) and not has_story_breakdown:
            has_story_breakdown = True
            lines = s_clean.splitlines()
            lines[0] = "## 3. Story Breakdown & Acceptance Gates"
            s_body = "\n".join(lines)
            
            # Refresh an existing table as well as creating a missing one. Story
            # status and filename are governed by each Story spec, so stale Epic
            # rows must not survive a status change or workspace-ID rename.
            table_start = next((i for i, line in enumerate(lines) if line.strip().startswith("| Story |")), None)
            if table_start is None and story_rows:
                s_body = s_body.rstrip() + f"\n\n| Story | Title | Status | Specification |\n|---|---|---|---|\n" + "\n".join(story_rows)
            elif table_start is not None and table_start + 1 < len(lines) and story_rows:
                table_end = table_start + 2
                while table_end < len(lines) and lines[table_end].strip().startswith("|"):
                    table_end += 1
                refreshed = lines[:table_start + 2] + story_rows + lines[table_end:]
                s_body = "\n".join(refreshed)
            
            if "Mandatory Acceptance Gate for Every Story" not in s_body:
                s_body = s_body.rstrip() + "\n\n" + EPIC_ACCEPTANCE_GATES_BLOCK
            processed_sections.append(strip_trailing_hr(s_body))
        elif "Testing Strategy" in s_clean or "3-Phase Testing Protocol" in s_clean or "Verification & Testing" in s_clean:
            has_testing_strategy = True
            lines = s_clean.splitlines()
            lines[0] = "## 4. Verification & Testing Strategy"
            s_body = "\n".join(lines)
            if "Mandatory 3-Phase Testing Protocol" not in s_body:
                s_body = s_body.rstrip() + "\n\n" + EPIC_TESTING_PROTOCOL_BLOCK
            processed_sections.append(strip_trailing_hr(s_body))
        else:
            processed_sections.append(s_clean)

    # If story breakdown was not present in the document at all, insert it
    if not has_story_breakdown:
        table_str = "\n".join(story_rows) if story_rows else "| Story | Title | Status | Specification |\n|---|---|---|---|\n| TBD | Planned | 🟦 Planned | TBD |"
        s3 = f"""## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
{table_str}

{EPIC_ACCEPTANCE_GATES_BLOCK}"""
        processed_sections.append(strip_trailing_hr(s3))

    # If testing strategy was not present in the document at all, append it
    if not has_testing_strategy:
        s4 = f"""## 4. Verification & Testing Strategy

{EPIC_TESTING_PROTOCOL_BLOCK}"""
        processed_sections.append(strip_trailing_hr(s4))

    # Assemble sections with single --- dividers
    assembled_body = new_header + "\n\n" + "\n\n---\n\n".join(processed_sections)
    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + assembled_body.strip() + "\n"
    changed = assembled != orig_content

    # Only bump `updated` to today when something genuinely changed — otherwise
    # every epic would be reported as drifted on any day after it was last
    # touched, since `updated` would never match the file's real content.
    if changed and new_fm["updated"] != today:
        new_fm["updated"] = today
        assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + assembled_body.strip() + "\n"

    return assembled, changed


def reconcile_design_spec(file_path: Path, epic_lookup: dict[tuple[str | None, int], dict]) -> tuple[str, bool]:
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    stem = file_path.stem
    title = fm.get("title")
    if not title:
        m = re.search(r"^#\s+(?:Feature Design Spec\s*[—\-:]\s*)?(.*?)$", body, re.MULTILINE)
        title = m.group(1).strip() if m else stem.replace("-", " ").title()
    title = title.strip('"').strip("'")

    numbered = re.match(r"^(SPEC|UX)-(?:([0-9a-f]{6})-)?(\d{4})-", stem, re.IGNORECASE)
    if numbered:
        doc_id = f"{numbered.group(1).upper()}-{numbered.group(2).lower()}-{numbered.group(3)}" if numbered.group(2) else f"{numbered.group(1).upper()}-{numbered.group(3)}"
    else:
        doc_id = fm.get("id") or (stem if stem.startswith(("SPEC-", "UX-")) else f"SPEC-{stem}")

    raw_status = fm.get("status", "")
    if not raw_status:
        m_st = re.search(r"Status[:*]+\s*([^\n\.<]+)", body)
        raw_status = m_st.group(1).strip() if m_st else "living"
    raw_status = raw_status.lower()
    if "draft" in raw_status:
        status = "draft"
    elif "superseded" in raw_status:
        status = "superseded"
    elif "accepted" in raw_status:
        status = "accepted"
    elif "planned" in raw_status:
        status = "planned"
    else:
        status = "living"

    created = fm.get("created", datetime.date.today().isoformat())
    updated = fm.get("updated", datetime.date.today().isoformat())

    epic_id = fm.get("epic_id")
    if not epic_id:
        for k in ("related_epic", "parent_epic", "target_epic"):
            if fm.get(k):
                m_ep = re.search(r"EPIC-(?:[0-9a-f]{6}-)?(\d+)", str(fm[k]), re.IGNORECASE)
                if m_ep:
                    epic_id = f"EPIC-{m_ep.group(1)}"
                    break
    if not epic_id:
        m_ep = re.search(r"(?:Epic|Phase)\s+(\d+)", body)
        if m_ep:
            epic_id = f"EPIC-{m_ep.group(1)}"

    adrs = fm.get("adrs", [])
    if isinstance(adrs, str):
        adrs = [adrs]
    elif not adrs and fm.get("adr"):
        adrs = [fm["adr"]]
    if not adrs:
        found_adrs = re.findall(r"docs/adr/(00\d{2}[^.\s\)]+\.md)", body)
        if found_adrs:
            adrs = [f"docs/adr/{a}" for a in sorted(set(found_adrs))]

    surfaces = fm.get("surfaces", [])
    if isinstance(surfaces, str):
        surfaces = [surfaces]
    if not surfaces:
        surfaces = list(DEFAULT_SURFACES)

    new_fm = {
        "id": doc_id,
        "title": title,
        "type": "design-spec",
        "status": status,
        "created": created,
        "updated": updated,
    }
    if epic_id:
        new_fm["epic_id"] = epic_id
    if adrs:
        new_fm["adrs"] = adrs
    new_fm["surfaces"] = surfaces
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    # Fix relative links
    body = body.replace("docs/roadmap/", "docs/backlog/")
    body = body.replace("../roadmap/", "../backlog/")
    body = body.replace("../../roadmap/", "../../backlog/")

    # Header & Breadcrumbs
    pill = STATUS_PILLS.get(status, f"🟦 {status.title()}")
    epic_link_line = ""
    if epic_id:
        ep_num = get_epic_num_from_str(epic_id)
        ep_meta = lookup_epic_metadata(epic_lookup, epic_id)
        if ep_meta:
            rel_plan = f"../backlog/{ep_meta['dir_path'].name}/{ep_meta['file_path'].name}"
            epic_link_line = f"\n> **Associated Epic:** [`{ep_meta['file_path'].name}`]({rel_plan})"

    # Header & Breadcrumbs
    pill = STATUS_PILLS.get(status, f"🟦 {status.title()}")
    epic_link_line = ""
    if epic_id:
        ep_num = get_epic_num_from_str(epic_id)
        ep_meta = lookup_epic_metadata(epic_lookup, epic_id)
        if ep_meta:
            rel_plan = f"../backlog/{ep_meta['dir_path'].name}/{ep_meta['file_path'].name}"
            epic_link_line = f"\n> **Associated Epic:** [`{ep_meta['file_path'].name}`]({rel_plan})"

    extra_bq_lines = []
    body_clean = re.sub(r"^#\s+.*?\n+", "", body, count=1).lstrip()
    if body_clean.startswith(">"):
        lines = body_clean.splitlines(keepends=True)
        idx = 0
        while idx < len(lines) and (lines[idx].strip().startswith(">") or not lines[idx].strip()):
            line_str = lines[idx].strip()
            if line_str.startswith(">"):
                is_std = any(k in line_str.replace("*", "") for k in ("Category:", "Status:", "Index:", "Associated Epic:", "Applies to:", "Date:"))
                if not is_std:
                    extra_bq_lines.append(line_str)
            idx += 1
        body_clean = "".join(lines[idx:]).lstrip()
    body_clean = re.sub(r"^---\s*\n+", "", body_clean).lstrip()

    extra_str = ("\n" + "\n".join(extra_bq_lines)) if extra_bq_lines else ""
    expected_header = f"""# Feature Design Spec — {title}

> **Category:** Technical & UX Design Specification  
> **Status:** {pill}  
> **Index:** [`docs/design-specs/README.md`](./README.md){epic_link_line}{extra_str}"""

    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + expected_header + "\n\n---\n\n" + body_clean.strip() + "\n"
    changed = assembled != orig_content
    return assembled, changed


def reconcile_adr(file_path: Path, epic_lookup: dict[tuple[str | None, int], dict]) -> tuple[str, bool]:
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    stem = file_path.stem
    m_num = re.search(r"^(?:ADR-)?(?:([0-9a-f]{6})-)?(\d+)", stem, re.IGNORECASE)
    num_str = m_num.group(2).zfill(4) if m_num else "0000"
    doc_id = f"ADR-{m_num.group(1).lower()}-{num_str}" if m_num and m_num.group(1) else f"ADR-{num_str}"

    title = fm.get("title")
    if not title:
        m = re.search(r"^#\s*ADR\s*\d+\s*[:—\-]\s*(.*?)$", body, re.MULTILINE)
        if not m:
            m = re.search(r"^#\s*(.*?)$", body, re.MULTILINE)
        title = m.group(1).strip() if m else stem.replace("-", " ").title()
    title = title.strip('"').strip("'")

    raw_status = fm.get("status", "")
    if not raw_status:
        m_st = re.search(r"\*\*Status:\*\*\s*([^\n<]+)", body)
        raw_status = m_st.group(1).strip() if m_st else "accepted"
    raw_status = raw_status.lower()
    if "proposed" in raw_status:
        status = "proposed"
    elif "rejected" in raw_status:
        status = "rejected"
    elif "superseded" in raw_status:
        status = "superseded"
    elif "deprecated" in raw_status:
        status = "deprecated"
    else:
        status = "accepted"

    date_str = fm.get("date") or fm.get("created")
    if not date_str:
        m_dt = re.search(r"\*\*Date:\*\*\s*([0-9\-]+)", body)
        date_str = m_dt.group(1).strip() if m_dt else datetime.date.today().isoformat()

    deciders = fm.get("deciders", [])
    if isinstance(deciders, str):
        deciders = [deciders]
    if not deciders:
        m_dec = re.search(r"\*\*Deciders:\*\*\s*([^\n<]+)", body)
        if m_dec:
            deciders = [m_dec.group(1).strip()]
        else:
            deciders = ["Architecture & Platform Team"]

    epic_id = fm.get("epic_id")
    if not epic_id:
        m_ep = re.search(r"(?:Epic|Phase)\s+(\d+)", body)
        if m_ep:
            epic_id = f"EPIC-{m_ep.group(1)}"

    new_fm = {
        "id": doc_id,
        "title": title,
        "type": "adr",
        "status": status,
        "date": date_str,
        "deciders": deciders,
    }
    if epic_id:
        new_fm["epic_id"] = epic_id
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    body = body.replace("docs/roadmap/", "docs/backlog/")
    body = body.replace("../roadmap/", "../backlog/")
    body = body.replace("../../roadmap/", "../../backlog/")

    pill = "✅ Accepted" if status == "accepted" else ("🟦 Proposed" if status == "proposed" else f"📦 {status.title()}")
    epic_line = ""
    if epic_id:
        ep_num = get_epic_num_from_str(epic_id)
        ep_meta = lookup_epic_metadata(epic_lookup, epic_id)
        if ep_meta:
            rel_plan = f"../backlog/{ep_meta['dir_path'].name}/{ep_meta['file_path'].name}"
            epic_line = f"\n> **Applies to:** [`{ep_meta['file_path'].name}`]({rel_plan})"

    extra_bq_lines = []
    body_clean = re.sub(r"^#\s+.*?\n+", "", body, count=1).lstrip()
    if body_clean.startswith(">"):
        lines = body_clean.splitlines(keepends=True)
        idx = 0
        while idx < len(lines) and (lines[idx].strip().startswith(">") or not lines[idx].strip()):
            line_str = lines[idx].strip()
            if line_str.startswith(">"):
                is_std = any(k in line_str.replace("*", "") for k in ("Category:", "Status:", "Index:", "Associated Epic:", "Applies to:", "Date:"))
                if not is_std:
                    extra_bq_lines.append(line_str)
            idx += 1
        body_clean = "".join(lines[idx:]).lstrip()
    body_clean = re.sub(r"^---\s*\n+", "", body_clean).lstrip()

    extra_str = ("\n" + "\n".join(extra_bq_lines)) if extra_bq_lines else ""
    expected_header = f"""# ADR {num_str}: {title}

> **Category:** Architecture Decision Record  
> **Status:** {pill}  
> **Date:** {date_str}  
> **Index:** [`docs/adr/README.md`](./README.md){epic_line}{extra_str}"""

    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + expected_header + "\n\n---\n\n" + body_clean.strip() + "\n"
    changed = assembled != orig_content
    return assembled, changed


def reconcile_prd(file_path: Path) -> tuple[str, bool]:
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    stem = file_path.stem
    # Numeric ID derived from the filename (like reconcile_adr()), not echoed
    # back from frontmatter, so a stale/mismatched id: is actually caught as
    # drift rather than silently preserved.
    m_num = re.search(r"^PRD-(?:([0-9a-f]{6})-)?(\d+)", stem, re.IGNORECASE)
    num_str = m_num.group(2).zfill(4) if m_num else "0000"
    doc_id = f"PRD-{m_num.group(1).lower()}-{num_str}" if m_num and m_num.group(1) else f"PRD-{num_str}"
    title = fm.get("title")
    if not title:
        m = re.search(r"^#\s+(?:Product Requirements Document \(PRD\)\s*[—\-:]\s*|PRD\s*[—\-:]\s*)?(.*?)$", body, re.MULTILINE)
        title = m.group(1).strip() if m else stem.replace("-", " ").title()
    title = title.strip('"').strip("'")

    status = fm.get("status", "approved").lower()
    created = fm.get("created", datetime.date.today().isoformat())
    updated = fm.get("updated", datetime.date.today().isoformat())
    owner = fm.get("owner", "Platform Team")
    target_epic = fm.get("target_epic", (BACKLOG_DIR / "BACKLOG.md").relative_to(REPO_ROOT).as_posix())
    if "roadmap" in str(target_epic):
        target_epic = str(target_epic).replace("roadmap", "backlog")

    personas = fm.get("personas", ["operator", "software-architect", "ai-agent"])
    if isinstance(personas, str):
        personas = [personas]

    new_fm = {
        "id": doc_id,
        "title": title,
        "type": "prd",
        "status": status,
        "created": created,
        "updated": updated,
        "owner": owner,
        "target_epic": target_epic,
        "personas": personas,
    }
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    body = body.replace("docs/roadmap/", "docs/backlog/")
    body = body.replace("../roadmap/", "../backlog/")
    body = body.replace("../../roadmap/", "../../backlog/")

    pill = "🟢 Approved" if status == "approved" else ("🟨 Review" if status == "review" else "🟦 Draft")
    extra_bq_lines = []
    body_clean = re.sub(r"^#\s+.*?\n+", "", body, count=1).lstrip()
    if body_clean.startswith(">"):
        lines = body_clean.splitlines(keepends=True)
        idx = 0
        while idx < len(lines) and (lines[idx].strip().startswith(">") or not lines[idx].strip()):
            line_str = lines[idx].strip()
            if line_str.startswith(">"):
                is_std = any(k in line_str.replace("*", "") for k in ("Category:", "Status:", "Index:", "Target Epic Backlog:", "Owner:"))
                if not is_std:
                    extra_bq_lines.append(line_str)
            idx += 1
        body_clean = "".join(lines[idx:]).lstrip()
    body_clean = re.sub(r"^---\s*\n+", "", body_clean).lstrip()

    extra_str = ("\n" + "\n".join(extra_bq_lines)) if extra_bq_lines else ""
    expected_header = f"""# Product Requirements Document (PRD) — {title}

> **Category:** Product Requirements & Scope Specification  
> **Status:** {pill}  
> **Index:** [`docs/product/README.md`](./README.md)  
> **Target Epic Backlog:** [`docs/backlog/BACKLOG.md`](../backlog/BACKLOG.md)  
> **Owner:** {owner}{extra_str}"""

    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + expected_header + "\n\n---\n\n" + body_clean.strip() + "\n"
    changed = assembled != orig_content
    return assembled, changed


def reconcile_idea(file_path: Path) -> tuple[str, bool]:
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    stem = file_path.stem
    m_num = re.search(r"^IDEA-(?:([0-9a-f]{6})-)?(\d+)", stem, re.IGNORECASE)
    if m_num:
        num_str = m_num.group(2).zfill(4)
        doc_id = f"IDEA-{m_num.group(1).lower()}-{num_str}" if m_num.group(1) else f"IDEA-{num_str}"
    else:
        doc_id = fm.get("id") or (stem if stem.upper().startswith("IDEA-") else f"IDEA-{stem}")

    title = fm.get("title")
    if not title:
        m = re.search(r"^#\s+(?:Idea\s*[—\-:]\s*)?(.*?)$", body, re.MULTILINE)
        title = m.group(1).strip() if m else stem.replace("-", " ").title()
    title = title.strip('"').strip("'")

    status = str(fm.get("status", "draft")).strip().lower()
    if status not in ("draft", "exploring", "graduated", "parked", "discarded"):
        status = "draft"

    created = fm.get("created", datetime.date.today().isoformat())
    updated = fm.get("updated", datetime.date.today().isoformat())
    owner = fm.get("owner", "Platform Team")

    new_fm = {
        "id": doc_id,
        "title": title,
        "type": "idea",
        "status": status,
        "created": created,
        "updated": updated,
        "owner": owner,
    }
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    body = body.replace("docs/roadmap/", "docs/backlog/")
    body = body.replace("../roadmap/", "../backlog/")
    body = body.replace("../../roadmap/", "../../backlog/")

    pill = STATUS_PILLS.get(status, "🟦 Draft")
    extra_bq_lines = []
    body_clean = re.sub(r"^#\s+.*?\n+", "", body, count=1).lstrip()
    if body_clean.startswith(">"):
        lines = body_clean.splitlines(keepends=True)
        idx = 0
        while idx < len(lines) and (lines[idx].strip().startswith(">") or not lines[idx].strip()):
            line_str = lines[idx].strip()
            if line_str.startswith(">"):
                is_std = any(k in line_str.replace("*", "") for k in ("Category:", "Status:", "Index:", "Owner:"))
                if not is_std:
                    extra_bq_lines.append(line_str)
            idx += 1
        body_clean = "".join(lines[idx:]).lstrip()
    body_clean = re.sub(r"^---\s*\n+", "", body_clean).lstrip()

    extra_str = ("\n" + "\n".join(extra_bq_lines)) if extra_bq_lines else ""
    expected_header = f"""# Idea — {title}

> **Category:** Idea Scratchpad & Early Exploration  
> **Status:** {pill}  
> **Index:** [`docs/ideas/README.md`](./README.md)  
> **Owner:** {owner}{extra_str}"""

    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + expected_header + "\n\n---\n\n" + body_clean.strip() + "\n"
    changed = assembled != orig_content
    return assembled, changed


def reconcile_handoff(file_path: Path, epic_lookup: dict[tuple[str | None, int], dict]) -> tuple[str, bool]:
    orig_content = file_path.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(orig_content)

    stem = file_path.stem
    numbered = re.match(r"^HANDOFF-(?:([0-9a-f]{6})-)?(\d{4})(?:-|$)", stem, re.IGNORECASE)
    doc_id = (f"HANDOFF-{numbered.group(1).lower()}-{numbered.group(2)}" if numbered.group(1)
              else f"HANDOFF-{numbered.group(2)}") if numbered else (fm.get("id") or stem)
    title = fm.get("title")
    if not title:
        m = re.search(r"^#\s*(.*?)$", body, re.MULTILINE)
        title = m.group(1).strip() if m else stem.replace("-", " ").title()
    title = title.strip('"').strip("'")

    epic_id = fm.get("epic_id")
    if not epic_id:
        m_ep = re.search(r"EPIC-(\d+)", stem, re.IGNORECASE)
        if not m_ep:
            m_ep = re.search(r"PHASE-(\d+)", stem, re.IGNORECASE)
        if not m_ep:
            m_ep = re.search(r"(?:Epic|Phase)\s+(\d+)", body)
        if m_ep:
            epic_id = f"EPIC-{m_ep.group(1)}"

    raw_status = fm.get("status", "")
    if not raw_status:
        m_st = re.search(r"\*\*Status[:*]+\s*([^\n<]+)", body)
        raw_status = m_st.group(1).strip() if m_st else "in_progress"
    raw_status = raw_status.lower()
    if "complete" in raw_status or "done" in raw_status or "audited" in raw_status:
        status = "completed"
    else:
        status = "in_progress"

    created = fm.get("created", datetime.date.today().isoformat())
    updated = fm.get("updated", datetime.date.today().isoformat())

    parent_epic = fm.get("parent_epic")
    if not parent_epic and epic_id:
        ep_num = get_epic_num_from_str(epic_id)
        meta = lookup_epic_metadata(epic_lookup, epic_id)
        if meta:
            parent_epic = meta["file_path"].relative_to(REPO_ROOT).as_posix()

    new_fm = {
        "id": doc_id,
    }
    if epic_id:
        new_fm["epic_id"] = epic_id
    new_fm.update({
        "title": title,
        "type": "handoff",
        "status": status,
        "created": created,
        "updated": updated,
    })
    if parent_epic:
        new_fm["parent_epic"] = parent_epic
    new_fm = preserve_extra_frontmatter(new_fm, fm)

    body = body.replace("docs/roadmap/", "docs/backlog/")
    body = body.replace("../roadmap/", "../backlog/")
    body = body.replace("../../roadmap/", "../../backlog/")

    pill = "✅ Completed" if status == "completed" else "🟨 In Progress"
    plan_target = REPO_ROOT / parent_epic if parent_epic else BACKLOG_DIR / "BACKLOG.md"
    plan_label = parent_epic or plan_target.relative_to(REPO_ROOT).as_posix()
    plan_link = f"[`{plan_label}`]({quote(os.path.relpath(plan_target, file_path.parent), safe='/')})"

    extra_bq_lines = []
    body_clean = re.sub(r"^#\s+.*?\n+", "", body, count=1).lstrip()
    if body_clean.startswith(">"):
        lines = body_clean.splitlines(keepends=True)
        idx = 0
        while idx < len(lines) and (lines[idx].strip().startswith(">") or not lines[idx].strip()):
            line_str = lines[idx].strip()
            if line_str.startswith(">"):
                is_std = any(k in line_str.replace("*", "") for k in ("Status:", "Canonical Plan:", "Living Tracker:"))
                if not is_std:
                    extra_bq_lines.append(line_str)
            idx += 1
        body_clean = "".join(lines[idx:]).lstrip()
    body_clean = re.sub(r"^---\s*\n+", "", body_clean).lstrip()

    extra_str = ("\n" + "\n".join(extra_bq_lines)) if extra_bq_lines else ""
    expected_header = f"""# {title}

> **Status:** {pill}  
> **Canonical Plan:** {plan_link}  
> **Living Tracker:** [`docs/STATUS.md`](../../STATUS.md){extra_str}"""

    assembled = serialize_frontmatter(new_fm, orig_content) + "\n\n" + expected_header + "\n\n---\n\n" + body_clean.strip() + "\n"
    changed = assembled != orig_content
    return assembled, changed


def parse_args():
    parser = argparse.ArgumentParser(description="Agent OS Universal Documentation Reconciler & Linter")
    parser.add_argument(
        "--target",
        choices=["stories", "epics", "backlog", "design-specs", "adrs", "prds", "ideas", "handoffs", "all", "all-docs"],
        default="all",
        help="Target document kind: stories, epics, backlog, design-specs, adrs, prds, ideas, handoffs, all (backlog epics+stories), all-docs (every document)",
    )
    parser.add_argument("--status", default="in_progress,planned", help="Comma-separated status filter: planned, in_progress, in_review, closing, completed, all")
    parser.add_argument("--epic", type=int, help="Target single epic number (e.g. 30)")
    parser.add_argument("--epics", help="Comma-separated list or range of epic numbers (e.g. 10,21,30 or 20-25)")
    parser.add_argument("--file", help="Specific file path or glob")
    parser.add_argument("--check", action="store_true", help="Linter mode: check only, exit 1 if drift detected")
    parser.add_argument("--dry-run", action="store_true", help="Preview unified diff without writing changes to disk")
    parser.add_argument("--fix", action="store_true", help="Apply reconciliation and update files in place")
    return parser.parse_args()


def parse_epic_filter(epic_arg: int | None, epics_arg: str | None) -> set[int] | None:
    if epic_arg is not None:
        return {epic_arg}
    if not epics_arg:
        return None
    res = set()
    for part in epics_arg.split(","):
        part = part.strip()
        if "-" in part:
            lo, hi = part.split("-", 1)
            res.update(range(int(lo), int(hi) + 1))
        elif part.isdigit():
            res.add(int(part))
    return res


def main():
    args = parse_args()
    if not (args.check or args.dry_run or args.fix):
        print("Notice: No mode specified (--check, --dry-run, or --fix). Defaulting to --check mode.")
        args.check = True

    status_filter = {s.strip().lower() for s in args.status.split(",") if s.strip()}
    epic_filter = parse_epic_filter(args.epic, args.epics)

    epic_lookup = load_epic_metadata_lookup()

    # Discover target files
    stories_to_process = []
    epics_to_process = []
    specs_to_process = []
    adrs_to_process = []
    prds_to_process = []
    ideas_to_process = []
    handoffs_to_process = []
    pr_reports_to_index = []

    target = args.target.lower()
    include_epics = target in ("epics", "all", "backlog", "all-docs")
    include_stories = target in ("stories", "all", "backlog", "all-docs")
    include_specs = target in ("design-specs", "all-docs")
    include_adrs = target in ("adrs", "all-docs")
    include_prds = target in ("prds", "all-docs")
    include_ideas = target in ("ideas", "all-docs")
    include_handoffs = target in ("handoffs", "all-docs")

    if args.file:
        matched_files = glob.glob(args.file, recursive=True)
        for mf in matched_files:
            p = Path(mf).resolve()
            if p.name.startswith("STORY-") and p.name.endswith(".md"):
                stories_to_process.append(p)
            elif p.name.startswith("EPIC-") and p.name.endswith(".md"):
                epics_to_process.append(p)
            elif "design-specs" in p.parts and p.suffix == ".md" and p.name != "README.md":
                specs_to_process.append(p)
            elif "adr" in p.parts and p.suffix == ".md" and p.name != "README.md":
                adrs_to_process.append(p)
            elif "product" in p.parts and p.suffix == ".md" and p.name != "README.md":
                prds_to_process.append(p)
            elif "ideas" in p.parts and p.suffix == ".md" and p.name != "README.md":
                ideas_to_process.append(p)
            elif "handoffs" in p.parts and p.suffix == ".md" and p.name != "README.md":
                handoffs_to_process.append(p)
            elif "prs" in p.parts and p.suffix == ".md" and p.name != "README.md":
                pr_reports_to_index.append(p)
    else:
        if include_epics or include_stories:
            for (_workspace, epic_num), meta in epic_lookup.items():
                if epic_filter and epic_num not in epic_filter:
                    continue
                e_status = meta["status"].lower()
                if "all" not in status_filter and e_status not in status_filter:
                    continue

                if include_epics:
                    epics_to_process.append(meta["file_path"])

                if include_stories:
                    stories_dir = meta["dir_path"] / "stories"
                    if stories_dir.exists():
                        for sf in sorted(stories_dir.glob("STORY-*.md")):
                            stories_to_process.append(sf)

        if include_specs and DESIGN_SPECS_DIR.exists():
            for sf in sorted(DESIGN_SPECS_DIR.glob("*.md")):
                if sf.name == "README.md":
                    continue
                if epic_filter:
                    m_ep = re.search(r"EPIC-(?:[0-9a-f]{6}-)?(\d+)", sf.name, re.IGNORECASE)
                    if not m_ep:
                        txt = sf.read_text(encoding="utf-8")
                        m_ep = re.search(r"EPIC-(?:[0-9a-f]{6}-)?(\d+)", txt, re.IGNORECASE)
                    if m_ep and int(m_ep.group(1)) not in epic_filter:
                        continue
                specs_to_process.append(sf)

        if include_adrs and ADR_DIR.exists():
            for af in sorted(ADR_DIR.glob("*.md")):
                if af.name == "README.md":
                    continue
                adrs_to_process.append(af)

        if include_prds and PRODUCT_DIR.exists():
            for pf in sorted(PRODUCT_DIR.glob("*.md")):
                if pf.name == "README.md":
                    continue
                prds_to_process.append(pf)

        if include_ideas and IDEAS_DIR.exists():
            for inf in sorted(IDEAS_DIR.glob("*.md")):
                if inf.name == "README.md":
                    continue
                ideas_to_process.append(inf)

        if include_handoffs and HANDOFFS_DIR.exists():
            for hf in sorted(HANDOFFS_DIR.glob("*.md")):
                if hf.name == "README.md":
                    continue
                if epic_filter:
                    m_ep = re.search(r"EPIC-(?:[0-9a-f]{6}-)?(\d+)", hf.name, re.IGNORECASE)
                    if not m_ep:
                        txt = hf.read_text(encoding="utf-8")
                        m_ep = re.search(r"EPIC-(?:[0-9a-f]{6}-)?(\d+)", txt, re.IGNORECASE)
                    if m_ep and int(m_ep.group(1)) not in epic_filter:
                        continue
                handoffs_to_process.append(hf)

    print("=" * 80)
    print("Agent OS Universal Documentation Reconciler & Linter")
    print(f"Scope Filters:")
    print(f"  • Target:        {args.target}")
    print(f"  • Status Filter: {sorted(status_filter)}")
    print(f"  • Epic Filter:   {sorted(epic_filter) if epic_filter else 'ALL'}")
    print(f"Matched:")
    if epics_to_process:
        print(f"  • Epics:         {len(epics_to_process)}")
    if stories_to_process:
        print(f"  • Stories:       {len(stories_to_process)}")
    if specs_to_process:
        print(f"  • Design Specs:  {len(specs_to_process)}")
    if adrs_to_process:
        print(f"  • ADRs:          {len(adrs_to_process)}")
    if prds_to_process:
        print(f"  • PRDs:          {len(prds_to_process)}")
    if ideas_to_process:
        print(f"  • Ideas:         {len(ideas_to_process)}")
    if handoffs_to_process:
        print(f"  • Handoffs:      {len(handoffs_to_process)}")
    mode_str = "LINT / CHECK ONLY" if args.check else ("DRY RUN (Preview Diffs)" if args.dry_run else "FIX / IN-PLACE RECONCILIATION")
    print(f"Mode:              {mode_str}")
    print("=" * 80)

    total_checked = 0
    drift_count = 0

    # 1. Process Epics
    for ef in epics_to_process:
        total_checked += 1
        epic_num = get_epic_num_from_str(ef.name)
        child_stories = list((ef.parent / "stories").glob("STORY-*.md")) if (ef.parent / "stories").exists() else []
        new_content, changed = reconcile_epic(ef, child_stories)
        if changed:
            drift_count += 1
            rel_path = ef.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = ef.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                ef.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 2. Process Stories
    for sf in stories_to_process:
        total_checked += 1
        new_content, changed = reconcile_story(sf, epic_lookup)
        if changed:
            drift_count += 1
            rel_path = sf.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = sf.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                sf.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 3. Process Design Specs
    for spec_f in specs_to_process:
        total_checked += 1
        new_content, changed = reconcile_design_spec(spec_f, epic_lookup)
        if changed:
            drift_count += 1
            rel_path = spec_f.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = spec_f.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                spec_f.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 4. Process ADRs
    for adr_f in adrs_to_process:
        total_checked += 1
        new_content, changed = reconcile_adr(adr_f, epic_lookup)
        if changed:
            drift_count += 1
            rel_path = adr_f.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = adr_f.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                adr_f.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 5. Process PRDs
    for prd_f in prds_to_process:
        total_checked += 1
        new_content, changed = reconcile_prd(prd_f)
        if changed:
            drift_count += 1
            rel_path = prd_f.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = prd_f.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                prd_f.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 5b. Process Ideas
    for idea_f in ideas_to_process:
        total_checked += 1
        new_content, changed = reconcile_idea(idea_f)
        if changed:
            drift_count += 1
            rel_path = idea_f.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = idea_f.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                idea_f.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 6. Process Handoffs
    for hf in handoffs_to_process:
        total_checked += 1
        new_content, changed = reconcile_handoff(hf, epic_lookup)
        if changed:
            drift_count += 1
            rel_path = hf.relative_to(REPO_ROOT)
            print(f"[DRIFT DETECTED] {rel_path}")
            if args.dry_run:
                orig_lines = hf.read_text(encoding="utf-8").splitlines(keepends=True)
                new_lines = new_content.splitlines(keepends=True)
                diff = difflib.unified_diff(orig_lines, new_lines, fromfile=str(rel_path), tofile=str(rel_path))
                sys.stdout.writelines(diff)
            elif args.fix:
                hf.write_text(new_content, encoding="utf-8")
                print(f"  ↳ [RECONCILED] {rel_path}")

    # 7. Every governed folder <-> its README.md index completeness. Independent
    # of --target (it always runs) since a missing index row isn't template drift
    # in a single file's own content -- it's a cross-file omission nothing else here
    # checks. --fix appends a stub row (title as the summary); check and dry-run only report.
    if args.fix:
        for doc_rel, readme_rel in add_missing_readme_rows():
            print(f"[DRIFT DETECTED] {doc_rel} — missing a row in {readme_rel}")
            print(f"  ↳ [RECONCILED] {readme_rel}")
    missing_readme_rows = find_all_missing_readme_rows()
    if missing_readme_rows:
        total_checked += len(missing_readme_rows)
        drift_count += len(missing_readme_rows)
        for doc_rel, readme_rel in missing_readme_rows:
            print(f"[DRIFT DETECTED] {doc_rel} — missing a row in {readme_rel}")

    # 8. DESIGN.md required headings (only when the file exists; never auto-fixable).
    if DESIGN_MD.exists():
        total_checked += 1
        missing_headings = missing_design_headings()
        if missing_headings:
            drift_count += 1
            print(f"[DRIFT DETECTED] DESIGN.md — missing required heading(s): {', '.join(missing_headings)}")

    print("\n" + "=" * 80)
    print(f"Summary: Checked {total_checked} files. Found {drift_count} with template drift.")
    if args.check:
        if drift_count > 0:
            print(f"FAILED: {drift_count} files deviate from canonical templates. Run with --fix to reconcile.")
            sys.exit(1)
        else:
            print("SUCCESS: All checked files conform to canonical templates.")
            sys.exit(0)
    elif args.fix:
        print(f"SUCCESS: Successfully reconciled {drift_count} files in place.")
    print("=" * 80)


if __name__ == "__main__":
    main()
