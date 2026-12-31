# Status Dashboard & Roadmap Generator Guide

> **Audience:** AI Agents, Software Architects, Engineering Leads & Developers  
> **Index Level:** Governance Engine Guide (`governance/guides`)  
> **Project Guide Index:** [`docs/governance/governance/user-guides/README.md`](../../docs/governance/user-guides/README.md)  
> **Governance Standard:** [`governance/guides/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](./15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md)  
> **Operating Guide:** [`AGENTS.md`](../../AGENTS.md)

This guide documents the **Agent OS Status Dashboard Generator** (`governance/governance/scripts/generate_status_dashboard.py`), its document-driven ingestion architecture, zero-drift synchronization, interactive UI capabilities, and distribution workflows across repositories.

---

## 1. Executive Summary & Core Purpose

In large software projects and AI-assisted workflows, roadmap spreadsheets, issue trackers, and hand-edited status documents frequently fall out of sync with actual codebase specifications.

The **Status Dashboard Generator** solves this problem by treating the **filesystem specifications as the single source of truth**:
1. **Document-Driven Ingestion**: It directly parses structured YAML frontmatter and Markdown sections from Epic execution plans, Story specs, Ideas, PRDs, Design Specs, and ADRs.
2. **Zero-Drift Synchronization (`./govern.py sync-status`)**: It regenerates the status tracker (`docs/governance/STATUS.md`) from the specifications on disk, so checkboxes (`[x]` vs `[ ]`) and titles always match reality. The file is fully generated and never hand-edited.
3. **Standalone Offline Visualization (`docs/governance/governance/dashboard/status-dashboard.html`)**: It generates a portable, zero-dependency HTML dashboard featuring instant search, status filtering, progress metrics, and a slide-over Markdown reader drawer.
4. **Autonomous Governance & Portability**: It distributes seamlessly to any repository via `governance/scripts/bootstrap_governance.py` and stays up to date via `./govern.py update-governance`.

```text
 ┌────────────────────────────────────────────────────────┐
 │              CANONICAL SPECIFICATIONS                  │
 │  docs/governance/backlog/epic-<workspace>-####-<slug>/             │
 │    ├── EPIC-<workspace>-####-<SLUG>.md                 │
 │    └── stories/STORY-<workspace>-####.####-<SLUG>.md    │
 │  docs/governance/ideas/IDEA-*.md                                    │
 │  docs/governance/product/PRD-*.md                                 │
 │  docs/governance/design-specs/*.md                                │
 │  docs/governance/adr/ADR-<workspace>-####-<slug>.md               │
 └───────────────────────────┬────────────────────────────┘
                             │
                             ▼
         governance/scripts/generate_status_dashboard.py
            ├── --sync       ──► Regenerates docs/governance/STATUS.md
            ├── --check-only ──► CI Drift Detection (Exit 0 or 1)
            └── (default)    ──► Injects JSON data into template
                             │
                             ▼
           docs/governance/dashboard/status-dashboard.html
      (Interactive, Searchable, Offline Dashboard)
```

---

## 2. Ingestion Pipeline & Data Architecture

The generator requires **no external database or runtime service**; it uses Python's standard library to inspect the repository hierarchy:

### Ingested Sources

| Source Directory | File Pattern | Extracted Attributes |
|---|---|---|
| **Backlog Epics** | `docs/governance/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md` | Epic ID, Title, Status, Executive Summary, Lineage (`design_spec`, `adrs`) |
| **Backlog Stories** | `docs/governance/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md` | Canonical Story ID and prose reference (`Story N.M`), Title, Status, Surfaces, Relative Path, Summary |
| **Idea Scratchpads** | `docs/governance/governance/ideas/IDEA-<workspace>-####-<slug>.md` | Idea ID, Title, Status (`draft`, `exploring`, `graduated`, `parked`, `discarded`), Owner, Spark summary |
| **Product Specs** | `docs/governance/governance/product/PRD-<workspace>-####-<slug>.md` | Title, Status, Target Epic, Persona/Scope summary |
| **Design Specs** | Local working: `docs/governance/governance/design-specs/SPEC-<workspace>-####-<slug>.md` and `UX-<workspace>-####-<slug>.md`; shared IDs without `<workspace>` are canonical for checked-in documents and PRs | Title, Surfaces, Related Epics, UI/Component summary |
| **ADRs** | `docs/governance/governance/adr/ADR-<workspace>-####-<slug>.md` | ADR ID, Title, Decision Status (`Accepted`, `Proposed`, `Deprecated`) |
| **Templates** | `governance/templates/*.md` | Available starter templates and guidelines |

### Frontmatter Schema

Story documents use standard YAML frontmatter parsed by `generate_status_dashboard.py`:

```yaml
---
id: STORY-a8f2c3-0035.0001
epic_id: EPIC-a8f2c3-0035
title: "Interactive Status Dashboard Generation"
type: story-spec
status: completed # completed | in_progress | planned
surfaces:
  - app
parent_epic: docs/governance/backlog/epic-a8f2c3-0035-governance/EPIC-a8f2c3-0035-GOVERNANCE.md
release: "" # optional; the Release (R1) this Story targets, blank = unscheduled
rank: 1500 # optional; Kanban tie-break among ready Stories, lower first. Set with `./govern.py set-story-rank`
depends_on: # optional; predecessor Stories, drives the Kanban order
  - STORY-a8f2c3-0035.0000
---
```

- When `status: completed`, the dashboard marks the story as **DONE** (green) and checks the box in the generated `docs/governance/STATUS.md`.
- When `status: in_progress`, the dashboard marks the story as **IN PROGRESS** (amber).
- When `status: planned`, the dashboard marks the story as **PLANNED** (slate gray).

### Template Injection

The generator reads [`governance/dashboard/status-dashboard.template.html`](governance/dashboard/status-dashboard.template.html) and populates two placeholders:
1. `__AS_OF_DATE__`: Derived from git commit history or system timestamp.
2. `__DATA_JSON__`: The compiled JSON array containing all epics, stories, ideas, PRDs, design specs, and ADRs.

Output is written directly to [`docs/governance/governance/dashboard/status-dashboard.html`](file:///Users/alanglass/_dev/agent-os-platform/agent-os/docs/governance/dashboard/status-dashboard.html).

---

## 3. Daily Workflow & Command Reference

### Governance CLI Commands

In repositories configured with the Agent OS governance framework, standard `govern.py` commands are available:

```bash
# Rebuild the status dashboard from disk documents
./govern.py dashboard

# Regenerate docs/governance/STATUS.md from the Story specs (zero drift)
./govern.py sync-status

# Serve the dashboard locally with edit controls (127.0.0.1 only)
./govern.py dashboard-edit

# Pull latest generator, templates, and this guide from upstream
./govern.py update-governance
```

### Direct CLI Usage & Arguments

You can invoke `governance/governance/scripts/generate_status_dashboard.py` directly with Python 3:

```bash
python3 governance/governance/scripts/generate_status_dashboard.py '[OPTIONS]'
```

| Option / Flag | Description | Typical Use Case |
|---|---|---|
| *(no flags)* | Compiles `docs/governance/governance/dashboard/status-dashboard.html` and reports any detected drift. | Local build after adding or updating stories. |
| `--sync` | Regenerates `docs/governance/STATUS.md` wholesale from the disk specs. | Pre-commit cleanup or after completing stories. |
| `--check-only` | Exits with status `0` if zero drift is detected; exits with status `1` and lists discrepancies if drift exists. | CI/CD pipelines and git pre-push hooks. |
| `--name "<Name>"` | Overrides the project title displayed in the dashboard header and title bar. | Multi-repo customization or white-labeling. |

### Example CLI Executions

```bash
# 1. Normal compilation
python3 governance/governance/scripts/generate_status_dashboard.py
# Output: Wrote docs/governance/dashboard/status-dashboard.html from 36 epics (142 stories), 4 PRDs, 12 design specs, and 8 ADRs.

# 2. Automated status sync
python3 governance/governance/scripts/generate_status_dashboard.py --sync
# Output: Synchronized docs/governance/STATUS.md with disk specifications.

# 3. Continuous Integration drift gate
python3 governance/governance/scripts/generate_status_dashboard.py --check-only
# If in sync: Zero drift detected: docs/governance/STATUS.md matches disk specifications. (Exit 0)
# If drifted: Drift detected (2 discrepancies): ... (Exit 1)
```

---

## 4. Interactive Dashboard Features

The generated [`docs/governance/governance/dashboard/status-dashboard.html`](file:///Users/alanglass/_dev/agent-os-platform/agent-os/docs/governance/dashboard/status-dashboard.html) runs entirely inside any modern web browser without a web server:

```bash
open docs/governance/dashboard/status-dashboard.html
```

### Key Capabilities

1. **Instant Search & Real-Time Filtering**:
   - Real-time search by keyword, title, tag, or Epic number.
   - Matching epics and stories auto-expand while irrelevant sections collapse.
2. **Status Pills**:
   - Quick filters for **ALL**, **DONE**, **IN PROGRESS**, and **PLANNED**.
   - Real-time progress bar reflecting completion percentage across all scoped stories.
3. **In-Dashboard Markdown Reader Drawer**:
   - Clicking any story or epic slides open a right-hand drawer.
   - An Epic's drawer shows its **planning horizon** and the **Releases** its Stories target as chips next to its status (the horizon is frontmatter, which the rendered plan omits).
   - Renders the full Markdown specification directly within the browser using embedded client-side formatting.
   - A Story's drawer also shows its YAML frontmatter (surfaces, design spec, dependencies) in a collapsible block above the body; other documents do not.
4. **Developer IDE Integration**:
   - **📋 Copy Path**: Copies the relative file path for quick editor opening (`code <path>` / `cursor <path>`).
   - **↗ Open File**: Opens the local file link directly in your browser or default Markdown viewer.
5. **Roadmap tab** (Releases and planning horizons): **By Release** lanes and a **By Horizon** table (Now, Near, Far, with completed work in Past), with a view toggle and filters. A Release is a set of Stories: each Story's `release:` (blank = unscheduled) targets it, so an Epic appears in each lane that has some of its Stories and lists only those; expanded Story rows show their Release ID or **Unscheduled**. Release definitions, active Release and target branches come from `<project_docs_dir>/backlog/releases.json`; `ROADMAP.md` is generated. Story target precedence is Story override, assigned Release mapping, then project default. The old combined tab is now **Backlog**. Backlog Epic headings show their Now/Near/Far/Past horizon badge, and Backlog Story rows show their Release ID or **Unscheduled**.
6. **Kanban tab** (active Stories in recommended order): three fixed columns, always shown: **Planned**, **In Progress** and **Done**. Blocked is not a work status, so it is not a column: a planned Story with an unfinished predecessor stays in Planned and its card stays green and its open "needs X.Y" chips (⏳) show what it is waiting for; the edge turns dashed red, and the chip red ("not in view"), only when a predecessor is hidden by the Epics or Show filters. A multi-select **Show** filter (Blocked, Ready, In Progress, Done; all on by default) hides cards of the unticked kinds without removing columns. Cards run top to bottom in implementation order: a stable topological sort over `depends_on:` (a Story always follows its predecessors), ties broken by the Story's optional `rank:` (lower first), else Epic order then Story number. The default scope is Epics in progress or on the Now/Near horizon; the Epics dropdown lets you tick any number of Epics (or choose Now & Near, All, Clear). A single-choice **Release** filter (All, each Release, Unscheduled) narrows the board to the Stories targeted at that Release, and every card carries a chip with its Release (or Unscheduled). Each Planned card shows its position, predecessor chips (click to jump to the card), how many Stories it unblocks, **Open spec**, and **Copy prompt**, which puts an implementation instruction for an AI agent on the clipboard (spec path, Epic plan, predecessors, the close-out commands, the `Story: X.Y` trailer). Every Kanban prompt also has a lifecycle step, right after the status step, that states the project's `lifecycle_phase` and its compatibility stance (so an agent that skips `AGENTS.md` still gets it) and asks for the Story's Compatibility stance in the first reply; with no phase set it tells the agent to ask you rather than assume. The **New Story** scaffold prompt has the same step. For a Story whose `surfaces:` includes a UI surface (default: `app`, `web`, `ui`, `frontend`, `mobile`, `ios`, `android`, `desktop`; replace the list with `ui_surfaces: studio, web` in `.governance`), the prompt gains its own numbered step telling the agent to read `DESIGN.md` (named only when the project has one) and the Story's `design_spec`, say in its first reply which rules apply, meet the Story's UI-pattern criterion, and log new layout decisions; other Stories get no such step. The **New Story** scaffold prompt likewise tells the author to link the design spec (and `DESIGN.md`, when present) for UI Stories. Issue and bug classified Story cards show an **Issue** or **Bug** badge; default `story-spec` cards have no added badge. `./govern.py lint-docs` fails on a `depends_on:` entry that names no Story or the Story itself. Drag the ⠿ grip on an unfinished card to another column to change its status, or onto the top or bottom half of another card in the same column to reorder it (this sets `rank:`; a drop that a dependency would undo is refused). Dropping on Done is refused: only you complete a Story, with Verify. In the Roadmap tab the same grip drags an Epic onto a horizon column or label, and a Story row onto a Release lane. A drop is applied at once under `./govern.py dashboard-edit` and added to the Pending changes tray otherwise; the Queue buttons remain for touch and keyboard.
Issue and bug classified Story cards show an **Issue** or **Bug** badge in Backlog, Roadmap, and Kanban views; the default `story-spec` type has no extra badge.

7. **Linked requirements and the Epic scaffold window**: an Epic, its PRD and its Design Spec link to each other through `prd:` frontmatter (on the Epic and the Design Spec) and `target_epic:` (on the PRD). The Epic row shows a `prd (n)` link, its drawer lists the PRD beside the Design Spec and ADRs, and the PRD and Design Spec drawers and rows show the Epic (and, on a Design Spec, the PRD). Unresolvable references are ignored. The **Epic** scaffold window lists the automatic-ID `govern.py` commands it will run (`new-epic`, `new-prd`, `new-design-spec`, and `new-adr` when the **Architecture decision** box is ticked; off by default). Run those commands so the CLI can inspect Git history; the static dashboard cannot determine final IDs or filenames and does not download documents. Use the paths the CLI reports when linking the generated files. Release is no longer set on an Epic; set it per Story.
8. **Related documents**: Epic, Story, Idea, PRD, Design Spec, and ADR frontmatter may include an ordered `related_docs:` list of exact repository-relative paths to dashboard-supported documents. Open the artifact's detail drawer to see resolved links grouped under **Related documents**; choose a link to open that document. Missing paths are ignored, duplicate paths are collapsed, and a document already shown through a typed association appears only once. Existing typed fields (`design_spec`, `adrs`, `prd`, and `target_epic`) keep their current behavior.
9. **Remembered view**: the dashboard remembers, in this browser only, the last tab and the filters on the Backlog (status pill and search), Kanban (Epics picker, Release and Show buttons) and Roadmap tabs, so the page reload after an edit puts you back where you were. A `#tab` link in the address wins over the remembered tab. The memory is kept per project (the storage key includes a token made from the project name and repository path), so two projects served from the same host and port never share it, and saved Kanban Epics that do not exist in the project are ignored. Nothing is stored if the browser blocks storage.
9. **Zero Dependencies & Total Privacy**:
   - No external CDNs, fonts, or tracking scripts.
   - Fully functional offline on air-gapped machines or airplanes.

### Editing from the dashboard (`./govern.py dashboard-edit`)

The dashboard file itself is **read-only**: opened directly (or shared), it has no edit controls and cannot write anything. To edit from the browser, run:

```bash
./govern.py dashboard-edit            # or: ./govern.py dashboard-edit --port 8765
# or pin it for the project: add `dashboard_port: 8765` to .governance
```

This starts a small helper on `127.0.0.1` only (a free port unless you give one), prints the address, and opens the dashboard from it. Leave the terminal running while you work; `Ctrl-C` stops it. Each run has its own token, which the page carries; requests without it, from another site, or for another host name are rejected, and the helper writes only under `docs/governance` and `.governance`.

With the helper running:

| Where | What you can change |
|---|---|
| A Story's drawer | Status (`planned`, `in progress`, `completed`), **Release** (the Release it targets, or Unscheduled) and **Depends on** (comma-separated Story ids, e.g. `41.1, 41.2`; empty clears; Save or Enter) |
| A Story's drawer | **Integration tracking** fields for branch, target branch and optional review URL; **Save tracking** validates all three before one update. Blank values clear fields. |
| **Settings** in edit mode | **Use feature branches in AI prompts** controls whether planned-Story prompts include feature-branch setup and tracking instructions; the prompt checks Git status and listed worktrees and advises isolation only when existing work could be disrupted. |
| An Epic's drawer (Backlog or Roadmap tab) | Horizon and the `archived`/`living` override |
| An Idea's, design spec's, or ADR's drawer | Status |
| **⚙ Settings** (top right) | Release rows (ID, name, timeframe, goal; add a new row) and the project name |

Changing a control saves immediately, shows the result in green, and reloads the page with fresh data; for example an Epic moved from `far` to `near` appears in the Near column. The helper calls the same code as the `./govern.py set-*` commands ([`GOVERN-COMMANDS.md`](GOVERN-COMMANDS.md) section 4), so both produce identical edits.

**What it refuses, and why**
- *Completing a Story with no Delivery & Evidence section.* Completed work must carry its evidence (ADR 0016). The message says so, and a **Copy closing prompt** button copies instructions for an AI assistant to write the section and close the Story.
- *A bad `Depends on` list.* Unknown Stories, a Story depending on itself, and anything that would create a cycle are refused with a message; nothing is written.
- *Epic status.* It is derived from the Stories, so there is no control; only the `archived`/`living` override can be set.
- *`past` on an unfinished Epic.* Completed Epics are `past` automatically.

The helper never commits or pushes. Review the change with `git diff`, undo with `git checkout <file>`, and commit with a `Story: X.Y` trailer.

---

## 5. Distribution, Kit Packaging & Auto-Updates

Kanban cards omit branch, target, review-link and source-checkout chips. The Story drawer provides the branch, target branch and optional review URL fields under **Integration tracking**. In linked-worktree setups, generation reads the same Story path from active worktrees and retains each source checkout, local branch, Story status, dirty-file count and availability in the dashboard snapshot. The page names the checkout that generated it; run `./govern.py dashboard` from the target checkout and reload to publish newer metadata. GitHub pull requests, GitLab merge requests and local-only integration are supported. Saving metadata does not create branches, push, open reviews or merge. The Settings modal also controls `use_feature_branches` in `.governance`; when false, planned-Story prompts omit feature-branch setup and close-out prompts do not require a Story branch. They use the resolved integration target and existing Story commits, and stop when the source cannot be identified safely. Prompts ask agents to inspect `git status --short` and `git worktree list --porcelain`, stay in the current checkout when it is safe, and isolate work only if existing work could be disrupted; a detached worktree is suitable when branches are disabled.

To ensure consistent project governance across multiple repositories, the dashboard generator and its companion documentation are packaged together.

### Why This Guide Is Bundled with the Generator

When external projects adopt the Agent OS documentation governance framework, they need both the executable generator and its operational user guide. Including this guide ensures:
- New team members or AI coding agents in downstream repositories have immediate access to operational instructions.
- As the generator gains new flags (e.g. `--check-only`, `--sync`), the corresponding documentation updates simultaneously.

### How Downstream Repositories Receive Updates

When downstream projects run:
```bash
./govern.py update-governance
# or: python3 governance/scripts/bootstrap_governance.py --update
```
The update engine refreshes the canonical governance assets:
- `governance/scripts/bootstrap_governance.py`
- `governance/governance/scripts/generate_status_dashboard.py`
- `governance/scripts/reconcile_docs.py`
- `governance/dashboard/status-dashboard.template.html`
- `governance/templates/*.md`
- **`governance/guides/STATUS-DASHBOARD.md`** *(this guide)*
- `governance/guides/GOVERN-COMMANDS.md`
- `docs/governance/governance/user-guides/DOCUMENTATION-RECONCILIATION-RUNBOOK.md`

### Packaging the Governance Kit

To produce a portable distribution zip containing the generator, template, starter docs, and this guide:

```bash
./govern.py package-kit
# Output: Packaged dist/agent-os-governance-kit.zip

# Optionally copy directly to Desktop or distribution folder:
./govern.py package-kit --dest ~/Desktop
```

---

## 6. Testing & Quality Assurance

The generator is covered by automated unit and integration tests in the upstream Agent OS repository (`test_generate_status_dashboard.py`); they are not shipped in the kit. In your own project, verify the generator by running it against your docs and confirming zero drift:

```bash
./govern.py lint-docs
./govern.py dashboard
```

### Verified Test Gates

- **Frontmatter Extraction**: Tests standard YAML parsing, empty frontmatter, and multi-line surface lists.
- **Epic & Story Parsing**: Verifies parsing of parent Epic execution plans and individual story specs.
- **Drift Detection**: Validates that discrepancies between `docs/governance/STATUS.md` and disk specifications are accurately flagged.
- **Status Sync**: Verifies that `--sync` regenerates `docs/governance/STATUS.md` wholesale, overwrites hand edits, and is idempotent.
- **Template Substitution**: Validates that generated HTML contains expected JSON structures and valid date stamps.

## Governance version badge

The header shows `Governance <version> · <short commit>` for the release this project runs. Click it for the full record from `.governance`: version, source commit, source and branch, last update time, previous version, whether it was installed by bootstrap or an update, and the script hash, plus whether the installed governance files still match that hash ("edited" appears in the badge when they do not). A project with no `.governance` shows "Governance version unknown". The badge is read-only and does not check whether a newer release exists. `./govern.py governance-version` prints the same details in the terminal.

## Lifecycle phase

Beside the governance version the header shows `Lifecycle phase: <phase>` (`pre-release`, `beta`, `live` or `maintenance`) from `lifecycle_phase` in `.governance`, or "Lifecycle phase not set" when the key is missing. It is read-only; change it with `./govern.py set-lifecycle-phase --phase <phase>`. See [`GOVERN-COMMANDS.md`](GOVERN-COMMANDS.md) section 4.
