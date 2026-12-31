# AI Agent Prompts — Documentation Governance Migration Playbook

> **Audience:** Software Architects, Engineering Leads, AI Coding Assistants (Antigravity, Claude Code, Cursor, Codex)  
> **Status:** Living Standard  
> **Index:** [`docs/governance/governance/user-guides/README.md`](README.md)  
> **Governance Standard:** [`governance/guides/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](./15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md)  
> **Scaffolding Tooling:** [`docs/governance/governance/user-guides/DOCUMENTATION-GOVERNANCE-SETUP.md`](DOCUMENTATION-GOVERNANCE-SETUP.md) · [`governance/scripts/bootstrap_governance.py`](../../scripts/bootstrap_governance.py)

---

## 1. Overview & Migration Philosophy

When bringing an existing codebase under **Agent OS Documentation & Planning Governance**, projects typically have legacy documentation spread across disparate directories (`docs/governance`, `notes/`, `wiki/`, `spec/`, or repository root). Common issues include:
* Unstructured roadmaps, sprint notes, and scratchpad `.md` files without testable acceptance criteria.
* Unnumbered or ad-hoc ADRs lacking architecture lineage to Epics.
* Custom documentation folders that do not follow standard AI retrieval conventions.
* Disconnect between written documentation and actual code status (drift).

This playbook provides **copy-paste prompt templates** that an engineer or operator can hand directly to an AI coding assistant. The agent will analyze, reorganize, structure, and register all existing documents into the canonical schema with zero information loss.

---

## 2. Choosing Your Migration Strategy

| Strategy | When to Use | Recommended Prompt |
|---|---|---|
| **One-Shot Autonomous** | Small-to-medium repos (< 30 documentation files) or initial project onboarding | **Prompt A: Master End-to-End Migration Prompt** |
| **Phased (4 Phases)** | Large codebases (> 30 docs, complex ADRs, active production systems) | **Phase 1 $\rightarrow$ Phase 4 Prompts** |
| **Upgrade** | The project is already governed and you just ran `./govern.py update-governance` | **Prompt U** (§7); check [`GOVERNANCE-RELEASE-NOTES.md`](GOVERNANCE-RELEASE-NOTES.md) first |
| **Design rules** | The project has a UI but no `DESIGN.md`, or has one that is still the blank template | **Prompt D** (§8) |

---

## 3. Prompt A: Master End-to-End Migration Prompt (One-Shot)

Use this prompt when delegating an entire project migration to an autonomous agent in a single session:

````markdown
You are acting as the Lead Technical Architect and Documentation Governance Specialist for this project.

### Objective
Migrate all existing project documentation into the standard Agent OS Documentation & Planning Governance structure with zero information loss, structured YAML frontmatter, and an interactive status dashboard.

### Core Architecture & Placement Invariants
1. Work Breakdown Taxonomy is strictly: **Epic → Story → Task**.
   - NEVER use "Phase", "Slice", or "Milestone" as work units.
   - Every **Epic** lives in `docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`.
   - Every **Story** is an independent, machine-readable specification in `docs/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md`.
2. Standard Categorized Directory Structure:
   - `docs/governance/product/`: Local PRDs use `PRD-<workspace>-####-<slug>.md`; shared PRDs use `PRD-####-<slug>.md`.
   - `docs/governance/backlog/`: Local Epic plans use `epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`; shared forms omit the workspace token. Stories use `STORY-<workspace>-####.####-<SLUG>.md` locally and `STORY-####.####-<SLUG>.md` when shared.
   - `docs/governance/architecture/`: Living system architecture, security models, data contracts, and protocols.
   - `docs/governance/design-specs/`: Local `SPEC-<workspace>-####-<slug>.md` / `UX-<workspace>-####-<slug>.md`; shared forms omit the workspace token.
   - `docs/governance/adr/`: Local Architecture Decision Records use `ADR-<workspace>-####-<slug>.md`; shared forms use `ADR-####-<slug>.md`.
   - `docs/governance/history/handoffs/`: Local working handoffs (`HANDOFF-<workspace>-####-<slug>.md`); shared handoffs use `HANDOFF-####-<slug>.md`.
   - `docs/governance/history/prs/`: Local PR reports use `PR-<workspace>-####-<slug>.md`; shared PR reports use `PR-####-<slug>.md`.
   - `docs/user-guides/`: Task-oriented guides for operators, developers, and users.
   - `governance/templates/`: Starter templates for new documentation.

Scaffold commands create workspace-qualified local working IDs. For checked-in
documents and pull-request references, the canonical shared ID omits the workspace
token; preserve `origin_workspace_id` to identify the originating workspace. The
local and shared forms refer to the same `DocumentIdentity`.
There is no dedicated local-to-shared conversion command; do not use
`migrate-document-ids` as one.
3. Every Markdown file must include structured YAML frontmatter (with fields: `id`, `title`, `type`, `status`, and parent linkages).
4. Every directory must maintain its own scoped `README.md` index table registering all documents in that folder.
5. `docs/governance/STATUS.md` and `docs/governance/dashboard/status-dashboard.html` must reflect 100% zero-drift alignment with specifications on disk.

### Step-by-Step Execution Plan

Decision points below marked **STOP** require explicit human approval in chat before you continue. Do not guess and proceed.

#### Step 1: Sanity-Check the Tooling First
- Before migrating anything, run the governance tooling against the real target stack: `./govern.py lint-docs` and read the **diff and drift lines, not just the exit code**. Placeholders, stack-specific text, or wrong defaults in the templates and reconciler (see the Post-Bootstrap Customization Checklist) will otherwise be baked into every migrated document.
- If the tooling itself is wrong for this project, fix or customize it now and record the change; do not work around it document by document.

#### Step 2: Ensure Governance Tools & Directories Exist
- Check that `govern.py` and `scripts/generate_status_dashboard.py` exist. If not, bootstrap them or run:
  `./govern.py bootstrap-project --target . --name "<Project Name>" --no-epic0`
- Ensure `docs/{product,backlog,architecture,design-specs,adr,history/handoffs,user-guides,templates}` exist.

#### Step 3: Discovery — Find Every Legacy Document
Do not rely on "scan the codebase". Run these from the repository root and record every hit in a **source list** (path, content type, intended destination). Later steps consume this list.
```bash
# Markdown anywhere except dependency/build output
find . -type f \( -iname '*.md' -o -iname '*.markdown' \) -not -path './node_modules/*' -not -path './.git/*' -not -path './.venv/*' -not -path './dist/*' -not -path './build/*'
# Status narratives, handoffs, plans at any depth up to 3
find . -maxdepth 3 -type f \( -iname '*HANDOFF*.md' -o -iname '*PROJECT_STATE*.md' -o -iname '*STATUS*.md' -o -iname '*ROADMAP*.md' -o -iname '*PLAN*.md' \) -not -path './node_modules/*' -not -path './.git/*'
# Directories that usually hold legacy docs
find . -maxdepth 3 -type d \( -iname 'plans' -o -iname 'notes' -o -iname 'wiki' -o -iname 'spec*' -o -iname 'old*docs*' -o -iname 'development' \) -not -path './node_modules/*' -not -path './.git/*'
```
- **Check non-obviously-legacy locations too.** Epic handoffs and design notes are often hiding inside an otherwise-normal `docs/development/`, in root-level `EPIC_*_HANDOFF.md` files, or in a `plans/` directory. Open each such directory; do not assume it is already governed.
- Categorize each source: Product PRD, Backlog Epic/Story, Core Architecture, Feature Design Spec, ADR, User Guide, or Historical. Note existing custom folders (e.g. `docs/design/`, `docs/framework/`) and map their contents to the standard folders.
- Re-run the commands after Step 5 and Step 6; anything new is a source you missed.

#### Step 4: Resolve Legacy Naming and Story Granularity — **STOP for approval**
1. **Legacy epic identifiers.** If the project's epics are not numeric (lettered `A–J`, named, or mixed with a pilot such as `Z`), produce an explicit mapping table and get it approved **before scaffolding**. A wrong or silent guess causes a rename blast radius later. Worked example: `A→1, B→2, … J→10, Z→16`. The approved mapping is recorded in the migration report.
2. **Story granularity.** Choose and state one option before scaffolding, because it changes the migrated count materially (about 90 vs. about 77 in one real migration):
   - **Per backlog row** — one Story per line item in the legacy backlog. Finest grain.
   - **Per PR / per slice** (default) — one Story per shipped PR or delivered slice.
   - **Per Epic** — one Story for the whole Epic; use only when the entire Epic shipped in a single PR.
   State the chosen option and why. If the default does not fit, ask.

#### Step 5: Decompose Product & Backlog
- Convert product specifications, MVP docs, and backlog trackers into:
  1. `docs/governance/product/PRD-<workspace>-####-<slug>.md` (with target epic linkages in frontmatter).
  2. Epics in `docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`, using `./govern.py new-epic` to allocate IDs.
  3. Stories at the approved granularity in `docs/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md`, scaffolded with `./govern.py new-story`.
  4. Ensure all stories have accurate statuses: `completed` (if shipped/tested in code) or `planned` / `in_progress`.
- A scaffolded Story is only a shell (title, status, one line). Step 6 is what makes it useful; do not stop here.

#### Step 6: Reconstruct, Don't Just Scaffold
Structure alone is not a migration. For **every source in the Step 3 list**, find the Story or Epic it describes and fold its real content in:
1. **Fold in the substance.** Move the source's decisions, gotchas, verification evidence, delivery-audit notes, and cross-references into the owning Story (Section 2 scope, Section 4 gates, Section 6 Delivery & Evidence) or Epic. Handoff per-slice notes belong in the Story they describe.
2. **Cross-check every claim.** For each migrated Story, verify PR numbers, issue numbers, and dates against **every other legacy source** describing the same work. On disagreement, prefer the more detailed primary source (the handoff or audit over a summary table) and fix the Story. Typical bare-scaffold errors: a Story marked "no PR filed" whose handoff names a PR; two Stories claiming the same PR.
3. **Relocate design-shaped documents.** Substantial architecture or UX content moves into the local working form `docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md` or `UX-<workspace>-####-<slug>.md` (registered in its README); shared references use `SPEC-####` or `UX-####`. Cross-link it from the owning Epic. Never summarize-and-discard it, and never leave it ungoverned.
4. **Do not lose the source.** Mined documents are retained: either as a governed design spec, or in the holding location from Step 9. Reconstruction adds detail to Stories; it does not replace retention.

#### Step 7: Standardize ADRs & Design Specs
- Move Architecture Decision Records into `docs/governance/adr/` using `ADR-<workspace>-####-<slug>.md`. Scaffold each destination with `./govern.py new-adr`, then merge the source content so the CLI allocates the ID.
- In each ADR, ensure the `## 6. Implementation & Compliance Lineage` explicitly links to its parent Epic and enforcing Stories in `docs/governance/backlog/`.
- Move UX walkthroughs, component flows, and sub-system specifications into local working files `docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md` or `UX-<workspace>-####-<slug>.md` with `Associated Epic` links. Their shared references use `SPEC-####` or `UX-####`.

#### Step 8: Update Category Indices & Anti-Drift Synchronization
- Update each categorical index table:
  - `docs/governance/product/README.md`
  - `docs/governance/backlog/README.md`
  - `docs/governance/architecture/README.md`
  - `docs/governance/design-specs/README.md`
  - `docs/governance/adr/README.md`
  - `docs/user-guides/README.md`
  - `docs/README.md` (Master Hub)
- Run `./govern.py sync-status` to reconcile `docs/governance/STATUS.md` with the new story files on disk.
- Run `./govern.py dashboard` to compile `docs/governance/dashboard/status-dashboard.html`.

#### Step 9: Verification, Retirement & Cleanup
- Verify that no dangling broken relative links exist.
- **Retire legacy files deliberately — deletion and retention are different actions:**
  - **Delete** content that is obsolete or fully superseded by governed documents (after Step 6 confirms nothing is left to mine).
  - **Retain, don't delete,** status-narrative files with historical value (`PROJECT_STATE.md`, `HANDOFF.md`, root-level status notes). Move them to the holding location `docs/old docs/`, creating it with a one-line `README.md` ("Pre-governance documents kept for history; superseded by `docs/governance/backlog/` and `docs/governance/history/`.") if absent.
- Re-run the Step 3 discovery commands: the only remaining legacy hits should be inside `docs/old docs/`.
- Verify `git status` to ensure all moves are clean and no duplicate legacy files remain in non-standard paths.
- Run `./govern.py lint-docs` and read the output, not just the exit code.
- Output a comprehensive migration report: every file moved, deleted, or retained; the approved id mapping and granularity choice; every claim corrected in Step 6; and the new status dashboard metrics.
````

---

## 4. Phased Migration Prompts (Step-by-Step)

For larger or actively developed repositories, execute migration across four discrete phases. They carry the same rules as Prompt A, split across sessions: Phase 1 = Prompt A Steps 1, 3, 4; Phase 2 = Steps 5 and 6 (backlog part); Phase 3 = Steps 6 (design part) and 7; Phase 4 = Steps 8 and 9. **Carry the Phase 1 outputs forward**: paste the approved source list, epic-id mapping, and story-granularity choice into the start of every later phase, since each phase runs in a fresh session with no memory of the last.

### Phase 1 Prompt: Discovery, Inventory & Migration Plan

````markdown
You are an expert Software Architect reviewing this repository to prepare a documentation governance migration plan.

### Task
Analyze all existing documentation in this repository and produce a structured Migration Mapping Plan before making any modifications to the filesystem.

### Instructions
1. **Sanity-check the tooling first.** Run `./govern.py lint-docs` and read the drift lines, not just the exit code. If the templates or reconciler carry wrong stack-specific defaults, report that in the plan before anything is migrated.
2. **Discover every legacy document** with these commands from the repository root, recording every hit in a source list:
   ```bash
   find . -type f \( -iname '*.md' -o -iname '*.markdown' \) -not -path './node_modules/*' -not -path './.git/*' -not -path './.venv/*' -not -path './dist/*' -not -path './build/*'
   find . -maxdepth 3 -type f \( -iname '*HANDOFF*.md' -o -iname '*PROJECT_STATE*.md' -o -iname '*STATUS*.md' -o -iname '*ROADMAP*.md' -o -iname '*PLAN*.md' \) -not -path './node_modules/*' -not -path './.git/*'
   find . -maxdepth 3 -type d \( -iname 'plans' -o -iname 'notes' -o -iname 'wiki' -o -iname 'spec*' -o -iname 'old*docs*' -o -iname 'development' \) -not -path './node_modules/*' -not -path './.git/*'
   ```
   Open non-obviously-legacy locations too (`docs/development/`, root-level `EPIC_*_HANDOFF.md`, `plans/`, custom folders like `design/`, `framework/`).
3. For each file, determine:
   - Current Path
   - Content Type (Product Vision, Roadmap/Backlog, Architecture Invariant, UX Design, ADR, Guide, Handoff/Status narrative, or Historical)
   - Target Location under the standard structure:
     - `docs/governance/product/PRD-<workspace>-####-<slug>.md`
     - `docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`
     - `docs/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md`
     - `docs/governance/architecture/<NAME>.md`
     - Local working: `docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md` or `UX-<workspace>-####-<slug>.md`; shared: `SPEC-####-<slug>.md` or `UX-####-<slug>.md`
     - `docs/governance/adr/ADR-<workspace>-####-<slug>.md`
     - `docs/user-guides/<NAME>.md`
     - `docs/governance/history/<NAME>.md`
   - Disposition: **migrate**, **mine then delete** (obsolete once its content is folded into Stories), or **retain in `docs/old docs/`** (historically valuable status narratives such as `PROJECT_STATE.md`, `HANDOFF.md`).
4. **Propose the two decisions that need approval:**
   - **Legacy Epic mapping**: if source epics are lettered or named, record a mapping from each source identity to its destination Epic title and scope. Let `./govern.py new-epic` assign the destination sequence; never select the number manually.
   - **Story granularity**: per backlog row, per PR / per slice (default), or per Epic (only when the whole Epic shipped in one PR), with the resulting estimated Story count.
5. Identify any missing items (e.g. unwritten PRD for core platform, epics that need story decomposition, ADRs that need zero-padded numbering).
6. Output the completed mapping plan (source list, dispositions, id mapping, granularity choice) as a markdown table and **STOP: wait for human approval before modifying any file.**
````

---

### Phase 2 Prompt: Product & Backlog Decomposition

````markdown
You are the Technical Product Owner and Backlog Architect for this project.

### Task
Transform our product requirements, roadmaps, and feature backlogs into standardized PRDs, Epics, and machine-readable Story specifications according to Agent OS Documentation Governance.

### Inputs (paste from the approved Phase 1 plan)
- The approved source list, the **legacy Epic identity mapping**, and the **story-granularity** choice. Use them exactly; `./govern.py new-epic` and `new-story` assign canonical IDs.

### Governance Requirements
1. **Product Specs**:
   - Save high-level product documents to `docs/governance/product/PRD-<workspace>-####-<slug>.md`.
   - Include YAML frontmatter:
     ```yaml
     ---
     id: PRD-<workspace>-####
     title: "[Feature / Initiative Title]"
     type: prd
     status: approved # draft | review | approved | implemented
     target_epic: docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md
     ---
     ```
2. **Backlog Epics & Stories**:
   - Work breakdown hierarchy is strictly: **Epic → Story → Task**.
   - For each initiative, create `docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md` using `governance/templates/EPIC-TEMPLATE.md`.
   - Decompose each Epic into testable Stories, at the approved granularity, in `docs/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md` using `governance/templates/STORY-TEMPLATE.md`.
   - Each story spec MUST include:
     ```yaml
     ---
     id: STORY-<workspace>-####.####
     epic_id: EPIC-<workspace>-####
     title: "[Story Title]"
     type: story-spec
     status: completed # completed | in_progress | planned
     parent_epic: docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md
     ---
     ```
   - Mark stories as `status: completed` if the corresponding code, migration, or endpoint already exists in the repository. Mark unbuilt work as `status: planned`.
3. **Reconstruct, don't just scaffold.** A scaffolded Story is only a shell. For every source in the approved list that describes a Story or Epic:
   - Fold its decisions, gotchas, verification evidence, and corrections into the owning Story (Sections 2, 4, and 6 Delivery & Evidence) or Epic.
   - Cross-check every PR number, issue number, and date claim against all other legacy sources describing the same work; on disagreement prefer the more detailed primary source (handoff or audit over a summary table) and correct the Story.
   - Do not discard a mined source: keep it as a governed design spec (Phase 3) or in `docs/old docs/` (Phase 4).
4. Update `docs/governance/product/README.md` and `docs/governance/backlog/README.md` index tables with all newly scaffolded items.
````

---

### Phase 3 Prompt: Architecture, Design Specs & ADR Standardization

````markdown
You are the Lead Systems Architect for this project.

### Task
Standardize all technical specifications, UX designs, and Architecture Decision Records (ADRs) to establish explicit architectural lineage across our codebase.

### Inputs (paste from the approved Phase 1 plan)
- The approved source list and dispositions.

### Instructions
1. **Architecture Specifications (`docs/governance/architecture/`)**:
   - Move foundational system architecture, security boundaries, and protocol contracts to `docs/governance/architecture/`.
   - Ensure each spec defines system invariants and links to the Master Hub (`docs/README.md`).
2. **Feature Design Specs (`docs/governance/design-specs/`)**:
   - Move UI walkthroughs, component trees, interaction flows, and wireframes to local working files `docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md` (or `UX-<workspace>-####-<slug>.md` for UX designs). Their shared IDs omit the workspace token. Substantial design-shaped content found in any legacy source (including handoffs and plans) is relocated here and cross-linked from its owning Epic; never summarize-and-discard it and never leave it ungoverned.
   - In each design spec, set the YAML frontmatter:
     ```yaml
     ---
     id: SPEC-<workspace>-#### # local working ID; the shared ID omits <workspace>
     type: design-spec
     status: living
     associated_epic: docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md
     ---
     ```
3. **Architecture Decision Records (`docs/governance/adr/`)**:
   - Assign each migrated ADR a workspace-qualified ID with `./govern.py new-adr`; destination filenames follow `ADR-<workspace>-####-<slug>.md`.
   - In each ADR, ensure Section 6 (`## 6. Implementation & Compliance Lineage`) links directly to the corresponding Epic in `docs/governance/backlog/` and enforcing Story specifications.
4. Update the index tables in `docs/governance/architecture/README.md`, `docs/governance/design-specs/README.md`, and `docs/governance/adr/README.md`.
````

---

### Phase 4 Prompt: Category Index Registration & Zero-Drift Dashboard Sync

````markdown
You are the Release Verification and Documentation Governance Specialist.

### Task
Perform final index registration, link integrity validation, and synchronize the zero-drift status dashboard.

### Inputs (paste from the approved Phase 1 plan)
- The approved source list and dispositions.

### Verification Checklist
1. **Directory Index Registration**:
   - Verify every `.md` file in `docs/governance/product/` is listed in `docs/governance/product/README.md`.
   - Verify every Epic plan in `docs/governance/backlog/epic-*/` is listed in `docs/governance/backlog/README.md`.
   - Verify every `.md` file in `docs/governance/architecture/` is listed in `docs/governance/architecture/README.md`.
   - Verify every `.md` file in `docs/governance/design-specs/` is listed in `docs/governance/design-specs/README.md`.
   - Verify every `.md` file in `docs/governance/adr/` is listed in `docs/governance/adr/README.md`.
   - Verify every `.md` file in `docs/user-guides/` is listed in `docs/user-guides/README.md`.
   - Verify `docs/README.md` acts as the unified master hub linking to all category indices.
2. **Anti-Drift Reconcile**:
   - Run `./govern.py sync-status` to parse all story specifications and generate the exact markdown checklist in `docs/governance/STATUS.md`.
   - Run `./govern.py dashboard` to generate `docs/governance/dashboard/status-dashboard.html`.
3. **Link Integrity Check**:
   - Check that all relative markdown links (`../backlog/...`, `../../backlog/...`) resolve to valid disk files.
4. **Retirement (deletion and retention are different actions)**:
   - **Delete** obsolete content only after confirming every source in the approved list has been mined into Stories, Epics, or design specs.
   - **Retain, don't delete,** historically valuable status narratives (`PROJECT_STATE.md`, `HANDOFF.md`, root-level status notes): move them to `docs/old docs/`, creating it with a one-line `README.md` if absent.
   - Re-run the discovery `find` commands from Phase 1; the only remaining legacy hits should be inside `docs/old docs/`.
5. **Tooling Check**: run `./govern.py lint-docs` and read the drift lines, not just the exit code.
6. **Git Verification**:
   - Run `git status` to ensure all new files are tracked and no duplicate legacy files remain in non-standard paths.
   - Output a migration report: every file moved, deleted, or retained; the approved id mapping and granularity; every claim corrected during reconstruction; and the final metrics (Total Epics, Total Stories, Total Completed Stories, ADR count).
````

---

## 5. Post-Bootstrap Customization Checklist

The templates and reconciler ship with **project-neutral placeholders** (`<run your test suite>`, `<primary build command>`, `surfaces: [app]`), not any project's real stack. Immediately after bootstrapping — before migrating or scaffolding any real work — complete this checklist (the bootstrapper prints it too):

- [ ] `governance/templates/EPIC-TEMPLATE.md`: replace the `<...>` commands in the "Mandatory 3-Phase Testing Protocol" with your real setup, test, build, and teardown commands.
- [ ] `governance/scripts/reconcile_docs.py`: set the same commands in `EPIC_TESTING_PROTOCOL_BLOCK` and the story fallback gates, so `--fix` repairs sections with your commands (keep it in sync with the template).
- [ ] Replace `surfaces: [app]` (templates and `DEFAULT_SURFACES` in `reconcile_docs.py`) with your real surface names, e.g. `[web, api]`.
- [ ] `governance/templates/DESIGN-SPEC-TEMPLATE.md`: fill in your real client and backend paths.
- [ ] `AGENTS.md`: list your project's test and deploy commands.

---

## 6. Quick Verification Invariants for Agents

When reviewing or executing a migration, agents must verify these invariants:

1. **Zero Loose Files in Root or `docs/governance` Root**:
   - No `.md` files in `/` other than `README.md` and `AGENTS.md`.
   - No `.md` files directly in `docs/governance` other than `README.md` and `STATUS.md`.
2. **Proper Work Item Grammar**:
   - `Epic X`: Major initiative.
   - `Story X.Y`: Vertical slice with acceptance gates.
   - `Task X.Y.Z`: Commit/PR level atomic step.
   - Never use "Phase X.Y" or "Slice B" in new documentation.
3. **Two-Way Lineage**:
   - Every ADR and Design Spec points forward to an Epic in `docs/governance/backlog`.
   - Every Epic plan lists its prerequisite ADRs and child Stories.
   - Every Story spec points back to its parent Epic via `parent_epic: ...`.
4. **Change Governed Facts With the `./govern.py set-*` Commands**:
   - To change a Story, design spec or ADR status, an Epic's `release:`/`horizon:`/override, a Release row, or the project name, run the corresponding `./govern.py set-*` command (see `GOVERN-COMMANDS.md` section 4) instead of hand-editing frontmatter, header lines and README rows. They validate first and keep the files in agreement.
   - They never commit; still commit with a `Story: X.Y` trailer.

---

## 7. Prompt U: Upgrade an Already-Governed Project

### Before updating from the legacy directory layout

If the project's `.governance` still records `docs_dir` and `scripts_dir`, do
this one-time directory migration **before** `./govern.py update-governance`.
Check whether the installed `govern.py` provides `migrate-directories`. If it
does not, refresh the governance CLI using the project's supported update
source first, then run the migration. Preview and inspect the inventory:

```bash
./govern.py migrate-directories --engine-dir governance --project-docs-dir docs/governance
```

Resolve ambiguous ownership and destination collisions before applying. Then
rerun the same command with `--apply`. Confirm the migration succeeds and the
stamp records `engine_dir` and `project_docs_dir`; only then run
`./govern.py update-governance`. Do not manually edit the stamp paths. See the
current release notes for release-specific actions.

`./govern.py update-governance` replaces the governance scripts, templates, CLI, and guides, but it never edits your `AGENTS.md`, because that file mixes governance rules with your project's own commands and invariants. The updater prints a warning when `AGENTS.md` lacks the current rules; this prompt is the fix. Read [`GOVERNANCE-RELEASE-NOTES.md`](GOVERNANCE-RELEASE-NOTES.md) first so you know which releases you are catching up on.

````markdown
You are upgrading this project's governance after `./govern.py update-governance`. The CLI, scripts, and templates are already current. Your job is the project-owned files the updater does not touch. Preserve everything project-specific; change only what is stale.

If an earlier update failed or installed only part of the engine, first record the exact error and inspect `.governance-directory-transaction.json` and its backup without deleting either. For an incomplete directory migration, use `./govern.py migrate-directories --rollback` when the transaction permits it; otherwise restore the project backup. Re-preview with the configured `--engine-dir` and `--project-docs-dir`, resolve ambiguous files explicitly, and apply only after staged validation succeeds. Do not reset or alter application data. If your consumer records `docs_dir` and `scripts_dir`, the updater source may still use the legacy `governance/docs` and `governance/scripts` layout; upgrade the updater, preview the directory migration, then retry `update-governance`.

### Step 1: Read what changed
Read `governance/guides/GOVERNANCE-RELEASE-NOTES.md`. Note every entry newer than `version` in `.governance` (all entries that need action if `.governance` is missing), and list their **Action required** lines. Do not skip an entry because it looks minor.

### Step 2: Refresh AGENTS.md — merge, do not replace
1. Read the whole `AGENTS.md`. Classify each section as *project-specific* (build/test/deploy commands, stack rules, architecture invariants, environment notes) or *governance* (Epic → Story → Task, `./govern.py new-*`, placement rules, status and index rules).
2. Leave every project-specific section untouched, byte for byte.
3. Bring the governance sections in line with the canonical text in `AGENTS_SNIPPET_TEMPLATE` in `scripts/bootstrap_governance.py`: compare section by section and merge what differs, copying its wording rather than paraphrasing it. If the project has no "Lifecycle Phase" section, add it, then ask me which phase the project is in and run `./govern.py set-lifecycle-phase --phase <phase>`.
4. Remove or reword any line that tells agents to hand-edit, append to, or link to anchors in `STATUS.md`. If the old text conflicts with a new rule, the new rule wins, but keep the project's own wording and tone where it does not conflict.
5. **STOP** and show me the `AGENTS.md` diff before writing it if any project-specific section would need to change.

### Step 3: Apply the other release-note actions
For each remaining **Action required** line, do it or report why it does not apply. In particular:
- Re-apply any stack-specific commands lost from `scripts/reconcile_docs.py` and `governance/templates/` (checklist in §5 of the playbook). Check `git diff` for what the update overwrote.
- Run `./govern.py lint-docs`. If it reports template drift in existing documents, run `./govern.py sync-docs` (non-destructive), then fill in any placeholder it adds that needs a real value (a release-note action will name it). Run `./govern.py sync-status`. Do not edit `STATUS.md` by hand.
- The update seeds `docs/governance/backlog/ROADMAP.md` and any missing README index rows by itself. If it printed the Roadmap hint, ask me whether to tag the Epics (`python3 scripts/generate_status_dashboard.py --init-roadmap --sync`) before running it, because that edits every Epic file.
- Fix any Epic whose frontmatter `status:` contradicts its Stories by correcting the Epic frontmatter or the Story `status:`, whichever is actually wrong. Ask me if it is not obvious which.

### Step 4: Verify
Run `./govern.py sync-status` and `./govern.py lint-docs`. Report the result faithfully; template-drift noise that existed before the upgrade should be listed separately from anything new. Confirm `.governance` shows the new `version`, and that `git status` only contains intended changes.

### Step 5: Report
List what you changed in `AGENTS.md` (added, reworded, removed), each release-note action and its outcome, and anything you deliberately left alone. Commit with a message describing the governance upgrade; do not add a `Story:` trailer unless the work is a Story in this project.
````

---

## 8. Prompt D: Write DESIGN.md from an Existing App

Use this when the project already has a UI. `./govern.py new-design` gives a blank `DESIGN.md`; this prompt has an agent fill it from what the app actually does, so later agents follow the real conventions instead of inventing new ones. It records evidence, not taste: anything the code does not settle is marked for you to decide.

````markdown
You are writing this project's `DESIGN.md` from its existing UI. The goal is a short rulebook that lets a later agent build a new page that looks and behaves like the existing ones. Describe what the app does today; do not redesign it and do not invent rules.

### Step 1: Check what exists
If `DESIGN.md` exists and is more than the blank template (`governance/templates/DESIGN-TEMPLATE.md`), STOP and ask me whether to merge into it. Never overwrite it. Otherwise run `./govern.py new-design`. Keep every section heading; `./govern.py lint-docs` checks them.

### Step 2: Find the evidence
Locate, without assuming a stack: the style or theme definitions (colour, type, spacing, radius, elevation tokens, dark-mode handling); the shared components or partials and the folder they live in; the page or screen types and their skeletons (list, detail, form, dashboard, modal or drawer); the navigation structure; how empty, loading and error states are shown; accessibility attributes in use. Open at least three representative pages end to end. If the app can be run, look at it as well as reading it.

### Step 3: Fill each section from that evidence
- **Principles**: 3-5 rules you can see the app following consistently (for example "dense lists, one primary action per screen"). Skip any you cannot support.
- **Layout**: the real spacing scale, page skeletons, breakpoints and which page type is used for which job.
- **Navigation and Information Architecture**: where primary navigation lives, how deep it goes, how users go back.
- **Components and Patterns**: where shared components live (give the path), the recurring patterns (management screen, confirmation, search and filter), and the rule "reuse before inventing".
- **Visual Tokens**: the actual values, as a table: colour (light and dark), type families and sizes, radius, elevation. Copy values from the source; do not round them.
- **Content and Microcopy, States, Accessibility Minimums**: what the app does now, including its gaps stated plainly.
- **Do and Do Not**: pairs taken from real inconsistencies you found (one-off colours, a page that breaks the skeleton), not from general advice.
- **Decision Log**: one dated line saying the file was derived from the existing UI.

Where the code is inconsistent or silent, write `UNDECIDED: <what is unclear, with the files that disagree>` instead of picking a side. Do not add a rule you could not point to a file for.

### Step 4: Verify
Take two pages you did not use as evidence and check that `DESIGN.md` describes them correctly. Fix the file, not the app. Run `./govern.py lint-docs`.

### Step 5: Report
Show me the draft before committing. List every `UNDECIDED` item, every place the app breaks its own rules, and any claim you could not verify (for example measured contrast). Do not change application code. Commit only after I approve.
````


## Separate governance engine assets from project documents (Story 1.59)

The root `.governance` file records two independent roots: `engine_dir` for the
updateable governance framework and `project_docs_dir` for project-owned records.
Fresh installations use `engine_dir: governance` and
`project_docs_dir: docs/governance`. Engine scripts, templates, dashboard source,
and framework guides are under the engine root. Epics, Stories, ADRs, PRDs,
architecture, design specs, history, generated status, and generated dashboard
output are under the project-documents root. Keep `govern.py` and `.governance`
at repository root. Both configured directories must be safe, non-overlapping,
root-relative paths; nested paths and spaces are supported.

For an installation from the previous `docs_dir` / `scripts_dir` layout, use the
one-shot migration before running `update-governance`. First preview the split:

```bash
./govern.py migrate-directories --engine-dir governance --project-docs-dir docs/governance
```

Review the inventory and hashes. The migration classifies known engine assets and
governed project records; it stops on files with ambiguous ownership or destination
collisions. Resolve each ambiguous path using repeatable `--include` or `--exclude`
options, then run the same command with `--apply`. Excluded files remain in place
for manual review. Do not change the stamp paths by hand before applying the move.

The durable `.governance-directory-transaction.json` journal records original
contents and recovery state. Keep it until verification. If interrupted, use
`./govern.py migrate-directories --resume --apply`; to undo, use
`./govern.py migrate-directories --rollback --apply`. Recovery refuses intervening
edits rather than overwriting them. A repeated successful migration is a no-op.
## Migrating legacy document IDs (Story 5.4)

Use this after governance is installed and the current Git worktree has an initialized
workspace ID. The ID migration is separate from directory relocation: it keeps the
configured documentation root and migrates governed document identities inside it.
It now migrates every numbered type, including Design Specs, UX Designs, Handoffs,
and PR reports, to the workspace-qualified working filename and records
`origin_workspace_id`. The shared ID is still the form committed or proposed in a
pull request. The migration is opt-in: preview and review every mapping before
applying it. `DESIGN.md` remains a fixed-name singleton; unnumbered architecture
and user-guide documents remain outside this migration.

1. Preview the complete mapping and save a reviewable report outside the repository:

   ```bash
   ./govern.py migrate-document-ids --report /tmp/document-id-migration.json
   ```

2. Review every source and destination path/ID, Story-to-Epic relationship, and
   unresolved reference in the JSON. A dry run does not change repository files.
   Resolve any reported ambiguity or collision before proceeding; the command never
   guesses a target.
3. Apply only the reviewed plan. The command recomputes the mapping and compares it
   with the report, including source-content hashes; if the plan is stale, it refuses
   before writing:

   ```bash
   ./govern.py migrate-document-ids --apply --report /tmp/document-id-migration.json
   ```

4. The command stages the resulting tree and validates status synchronization,
   dashboard generation, link targets, and documentation lint before publication.
   On success it updates frontmatter, filenames, Epic directories, Markdown links,
   Story tables, and README indexes; preserves document content and Git history; then
   regenerates status/dashboard views. A second dry run should report no operations.
5. If apply is interrupted, retain
   `.governance-document-ids-transaction.json`. Do not hand-edit or delete it. After
   restoring any intervening edits elsewhere, choose one recovery action:

   ```bash
   ./govern.py migrate-document-ids --resume --apply
   ./govern.py migrate-document-ids --rollback --apply
   ```

   Recovery validates journaled file contents. A successful resume or rollback
   removes the journal. Rollback restores the complete pre-migration contents and
   paths; it does not rewrite Git history.

`DESIGN.md`, architecture/user-guide files, templates, and already canonical
documents remain unchanged. Legacy prefix-only design documents without a numeric
sequence receive the next available number from current files and Git history.
