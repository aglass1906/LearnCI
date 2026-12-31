# 15 — Documentation, Backlog & Planning Governance Standard

> **Audience**: System Architects, Engineers, AI Coding Assistants  
> **Status**: Living  
> **Index**: [`docs/governance/architecture/README.md`](README.md)  
> **Master Epic Backlog**: [`BACKLOG.md`](../backlog/BACKLOG.md)  
> **Operational Lifecycles**: [`AGENTS.md`](../../../AGENTS.md)  

---

## 1. Executive Summary & Purpose

This standard enforces deterministic, machine-readable documentation and backlog governance. Because software is developed by autonomous and semi-autonomous AI coding agents operating alongside human engineers, documentation serves as both human communication and **executable context rails**.

This specification governs:
1. **Work Breakdown Taxonomy**: The three-tier hierarchy (**Epic $\rightarrow$ Story $\rightarrow$ Task**), eliminating legacy terms like "Phase", "Slice", "Milestone", and "Sub-phase".
2. **Architecture Lineage**: The traceability chain linking Architecture Decision Records (`docs/governance/adr`), Feature Design Specs (`docs/governance/design-specs`), Epic Execution Plans (`docs/governance/backlog`), and the Master Backlog (`docs/governance/governance/backlog/BACKLOG.md`).
3. **AI Retrieval Optimization**: Structured schemas (YAML frontmatter, predictable section skeletons, directory index tables) enabling token-efficient, high-precision retrieval by LLMs.
4. **Maintenance Cadence**: Deterministic rules governing when and how backlog plans, status dashboards, and handoff records are updated.

---

## 2. The Three-Tier Work Breakdown Model

To prevent semantic drift across autonomous sessions, all work is decomposed into exactly three levels:

```mermaid
flowchart TD
    E["Epic (Initiative / Subsystem / Capability)"]
    E --> S1["Story X.1 (Testable User/Operator Deliverable)"]
    E --> S2["Story X.2 (Testable User/Operator Deliverable)"]
    S1 --> T1["Task: Schema change / data layer"]
    S1 --> T2["Task: Service or API endpoint"]
    S1 --> T3["Task: UI component"]
    S1 --> T4["Task: Automated verification"]
```

### A. Epic (The Initiative / Main Idea)
* **Scope**: A major system capability, subsystem, or architectural evolution.
* **Catalog Home**: Formally cataloged in the Master Epic Backlog (`docs/governance/backlog/README.md`).
* **Identity**: The canonical ID includes the local six-character workspace token and four-digit Epic sequence (e.g. `EPIC-a8f2c3-0026`); prose may use `Epic-26` within that workspace.
* **Canonical Specification**: `docs/governance/governance/backlog/epic-a8f2c3-0026-common-viewer/EPIC-a8f2c3-0026-COMMON-VIEWER.md` (one workspace-namespaced directory per initiative).
* **Exit Gate**: Complete when all child Stories have passed acceptance gates and automated verification.

### B. Story (The Testable Deliverable / User Benefit)
* **Scope**: A vertical slice delivering a cohesive, independently testable user or operator capability.
* **Identity**: Canonical IDs use the Epic's workspace token and four-digit padded components (e.g. `STORY-a8f2c3-0026.0001`); prose may use `Story 26.1` when unambiguous or `Story-a8f2c3-26.1` to name the workspace explicitly.
* **Canonical Specification**: `docs/governance/governance/backlog/epic-a8f2c3-0026-common-viewer/stories/STORY-a8f2c3-0026.0001-SHARED-VIEW.md`.
* **Requirement**: Must deliver verifiable behavior across the relevant application layers (e.g. UI, API, or DB).
* **Terminology Invariant**: 🚫 Replaces all legacy synonyms ("Slice", "Milestone", "Sub-phase").

### C. Task (The Concrete Engineering Work Item)
* **Scope**: Atomic technical implementation unit.
* **Sizing**: 1 PR, 1 commit, 1 migration, 1 UI component update, or 1 test suite addition.
* **Execution**: Carried out by AI agents or developers to fulfill the acceptance criteria of a parent Story.

### Canonical File and Reference Contract

Paths below are relative to the configured project-document root (default `docs/governance`). `####` is a four-digit, zero-padded sequence; `<workspace>` is the six-character local workspace token; `<slug>` is lowercase and hyphen-separated. Numbered IDs are allocated by `./govern.py next-id` and the same Python allocator used by every `new-*` scaffold, migration, and collision resolution. Workspace-qualified IDs are local working identities. The shared ID without the workspace token is the canonical form for checked-in documents and pull-request references. For example, local `STORY-ebe3ae-0005.0006` and shared `STORY-0005.0006` identify the same Story. Every numbered document retains `origin_workspace_id` so a returning document can be distinguished from a collision.

| File Type | File Prefix | Filename template | Description |
|---|---|---|---|
| Epic | `EPIC` | Working: `EPIC-<workspace>-####-<slug>.md` in `epic-<workspace>-####-<slug>/`; shared: `EPIC-####-<slug>.md` | Initiative plan, architecture lineage, and Story breakdown. |
| Story | `STORY` | Working: `STORY-<workspace>-####.####-<slug>.md`; shared: `STORY-####.####-<slug>.md` | Independently verifiable operator or user deliverable; second number is scoped to its Epic. |
| Architecture Decision Record | `ADR` | Working: `ADR-<workspace>-####-<slug>.md`; shared: `ADR-####-<slug>.md` | Durable record of a decision, alternatives, and consequences. |
| Idea Scratchpad | `IDEA` | Working: `IDEA-<workspace>-####-<slug>.md`; shared: `IDEA-####-<slug>.md` | Lightweight back-of-napkin concept before PRD or Epic breakdown. |
| Product Requirements Document | `PRD` | Working: `PRD-<workspace>-####-<slug>.md`; shared: `PRD-####-<slug>.md` | Product goals, requirements, personas, and scope. |
| Feature Design Spec | `SPEC` | Working: `SPEC-<workspace>-####-<slug>.md`; shared: `SPEC-####-<slug>.md` | Feature-level technical design and behavior. |
| UX Design | `UX` | Working: `UX-<workspace>-####-<slug>.md`; shared: `UX-####-<slug>.md` | User flows, layouts, and interaction detail. |
| Session Handoff | `HANDOFF` | Working: `HANDOFF-<workspace>-####-<slug>.md`; shared: `HANDOFF-####-<slug>.md` | Cross-session context, evidence location, and next steps. |
| PR Completion Report | `PR` | Working: `PR-<workspace>-####-<slug>.md`; shared: `PR-####-<slug>.md` | Pull request summary and delivery evidence. |
| Project Design Rules | — | `DESIGN.md` | Fixed-name root guide for reusable project-wide UX rules. |

Use `Epic-N`, `Story-N.M`, and `ADR-N` as concise prose references when they resolve uniquely in the current workspace. Add the workspace token when needed to disambiguate; link to the canonical file when referring to a specific document. The short reference does not replace the canonical ID or filename.

`DocumentIdentity` represents kind, sequence, slug, optional parent identity, workspace ID, and origin workspace. Comparisons separate same-workspace identity from shared-number collisions within the same document type; equal numbers in different types are independent. Matching slugs alone never prove identity. Run `./govern.py resolve-document-identities` after pulling shared numbered documents. It preserves same-origin documents, moves a proven colliding local document to the next number from the shared allocator, updates current workspace-qualified references, and asks for review when provenance is insufficient. Story numbers remain scoped to their parent Epic. It never rewrites Git history.

Scaffold commands create workspace-qualified local working forms. `DocumentIdentity`
can render their shared ID, but there is currently no CLI command that converts a
local working file, its frontmatter, and its references to the shared form. Do not use
`migrate-document-ids` for that purpose: it normalizes legacy documents to the local
working scheme. Until a conversion command is provided, this is a documented tooling
gap; do not imply that scaffolding or migration publishes the shared form automatically.

Story frontmatter `type` is an optional classification: `story-spec` is the default; `story-issue` and `story-bug` are opt-in values selected with `./govern.py new-story --type`. These values do not create new prefixes, IDs, or lifecycle rules. All are reconciled, indexed, migrated, and shown in generated status/dashboard views as Stories; unknown values are not accepted by the scaffold CLI.

---

## 3. Architecture Lineage: ADR $\rightarrow$ Design Spec $\rightarrow$ Epic Plan

No major Epic exists in isolation. Substantive engineering initiatives must document their lineage:

```mermaid
flowchart TD
    ADR["🏛️ Architecture Decision Records (docs/governance/adr/ADR-<workspace>-####-<slug>.md)<br>• Invariants, trade-offs, principles<br>• Immutable append-only log"] 
    SPEC["🎨 Design Specs (docs/governance/design-specs/)<br>• UX flows, component layouts<br>• Protocol payloads & state machines<br>• Living technical reference"]
    
    ADR --> EPIC["📋 Epic Execution Plan (docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md)<br>• Scope & Intent<br>• Explicit links to ADR & Design Spec<br>• Breakdown into testable Stories (X.1, X.2)"]
    SPEC --> EPIC
    
    EPIC --> BACKLOG["🗺️ Master Epic Backlog (docs/governance/backlog/BACKLOG.md)<br>• Platform portfolio & build sequence<br>• High-level goals & exit gates"]
    EPIC --> STATUS["⚡ Living Status Tracker (docs/governance/STATUS.md)<br>• Real-time checklists of Stories<br>• 1-line progress bullets"]
    EPIC --> HANDOFF["📦 Handoff & Evidence (docs/governance/history/handoffs/)<br>• Multi-commit audit trail & test evidence"]
```

1. **Architecture Decision Records (`docs/governance/governance/adr/ADR-<workspace>-####-<slug>.md`)**:
   * Immutable record of fundamental trade-offs and non-obvious design choices.
   * Required when an Epic introduces a new invariant, persistence strategy, or protocol paradigm.
2. **Design Specs (working: `docs/governance/governance/design-specs/SPEC-<workspace>-####-<slug>.md` or `UX-<workspace>-####-<slug>.md`; shared forms omit the workspace token)**:
   * Living technical reference: UI wireframes, UX flows, data contracts, and state machine diagrams.
   * Maintained as living technical truth as features evolve.
3. **Project Design Rules (`DESIGN.md`, repository root)**:
   * Optional, project-owned rulebook of UX principles, layout rules, component conventions and a dated Decision Log; scaffolded by `./govern.py new-design` from `governance/templates/DESIGN-TEMPLATE.md`. Design Specs describe one feature; `DESIGN.md` holds the rules every feature obeys.
   * When a Story adds or changes UI and the file exists, the agent reads and follows it and records new layout decisions in its log. `./govern.py lint-docs` checks its headings when present and never requires it.
4. **Epic Execution Plans (`docs/governance/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`)**:
   * The actionable delivery blueprint linking the ADR and Design Spec to concrete Stories and acceptance gates.

---

## 4. Master Epic Backlog (`docs/governance/governance/backlog/BACKLOG.md`)

The file [`docs/governance/governance/backlog/BACKLOG.md`](../backlog/BACKLOG.md) serves as the authoritative portfolio of all Epics. It organizes work into:
1. **Completed Epics**: Shipped capabilities, proven seams, and closed gates.
2. **Active / In-Progress Epics**: Initiatives currently undergoing implementation or verification.
3. **Prioritized Backlog Epics**: Sequenced future initiatives with stated architectural goals.

---

## 5. AI-Optimized Document Structures

To maximize LLM comprehension and minimize context-window token burn, all new documentation must adhere to structured patterns:

### A. Standard YAML Frontmatter
Every Epic execution plan, Design Spec, and Handoff record must begin with a structured frontmatter header (`---`):

```yaml
---
id: EPIC-a8f2c3-0026
title: Example Initiative
type: epic-plan # epic-plan | design-spec | adr | handoff | architecture-spec
status: in_progress # planned | in_progress | completed | archived
created: 2026-09-13
updated: 2026-09-16
design_spec: docs/governance/design-specs/SPEC-0001-example-spec.md
adrs:
  - docs/governance/adr/ADR-a8f2c3-0010-example-decision.md
related_docs: # Optional ordered list of repository-relative references
  - docs/governance/design-specs/SPEC-0001-example-spec.md
surfaces:
  - app
stories_total: 8
stories_done: 4
---
```

Artifacts represented in the dashboard (Epics, Stories, Ideas, PRDs, Design Specs, and ADRs) may carry an optional `related_docs:` list of repository-relative paths to other dashboard-supported artifacts. It supplements typed relationships such as `design_spec`, `adrs`, `prd`, and `target_epic`; it does not replace them. The dashboard resolves exact paths, preserves list order, ignores missing paths, and avoids showing a second link when the same document already appears through a typed relationship.

### B. Uniform Section Skeleton for Epic Plans (`docs/governance/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`)
AI models parse markdown as semantic trees. Every Epic plan must implement this predictable outline:

```markdown
# Epic X — [Name]

[YAML Frontmatter]

## 1. Executive Summary & Goal
## 2. Architecture Lineage & Invariants (Explicit links to ADRs & Design Specs)
## 3. Story Breakdown & Acceptance Gates
- [`Story 26.1: Title`](./stories/STORY-a8f2c3-0026.0001-TITLE.md) — 1-sentence deliverable summary
- [`Story 26.2: Title`](./stories/STORY-a8f2c3-0026.0002-TITLE.md) — 1-sentence deliverable summary
## 4. Verification & Testing Strategy
- Automated test commands
- Manual verification steps
```

### C. Uniform Section Skeleton for Story Specs (`docs/governance/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md`)
Every Story spec must be an independent document that can be fed into an AI agent's prompt without context thrashing:

```markdown
---
id: STORY-a8f2c3-0026.0001
epic_id: EPIC-a8f2c3-0026
title: [Story Title]
type: story-spec
status: planned # planned | in_progress | in_review | closing | completed
surfaces:
  - app
parent_epic: docs/governance/backlog/epic-a8f2c3-0026-common-viewer/EPIC-a8f2c3-0026-COMMON-VIEWER.md
design_spec: docs/governance/design-specs/SPEC-0001-common-viewer.md
---

# Story X.Y — [Story Title]

> **Parent Epic:** [Epic 26 — Name](../EPIC-a8f2c3-0026-COMMON-VIEWER.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
[Concise description of the user or operator deliverable and why it matters]

---

## 2. Scope & Technical Requirements
- [Surface-by-surface requirements, contracts, protocols, invariants]

---

## 3. Atomic Tasks
- [ ] **Task X.Y.1**: ...
- [ ] **Task X.Y.2**: ...

---

## 4. Acceptance Gates & Verification Evidence
- **Automated Verification**: Exact test commands for your project
- **Manual Verification**: Step-by-step verification instructions
- **Evidence Record**: Verification logs or link to handoff
```

### D. Directory Layout Standard (`docs/governance/backlog`)
Every initiative is grouped in its own `epic-<workspace>-####-<slug>` directory with a child `stories/` directory:

```text
docs/governance/backlog/
├── BACKLOG.md                                    # Master portfolio
├── README.md                                     # Directory API index
├── epic-a8f2c3-0035-common-document-viewer/
│   ├── EPIC-a8f2c3-0035-COMMON-DOCUMENT-VIEWER.md # Epic plan & architecture lineage
│   └── stories/
│       ├── STORY-a8f2c3-0035.0001-SHARED-DOCUMENT-WINDOW.md # Standalone story spec
│       └── ...
└── epic-b74d1e-0001-work-management-core/
    ├── EPIC-b74d1e-0001-WORK-MANAGEMENT-CORE.md
    └── stories/
        ├── STORY-b74d1e-0001.0001-SCHEMA-AND-ACCESS-RULES.md
        └── ...
```

### E. Starter Templates (`governance/templates`)
Canonical starter templates are maintained in [`governance/templates`](../templates/README.md) for immediate use by developers and AI agents:
* [`governance/templates/IDEA-TEMPLATE.md`](../templates/IDEA-TEMPLATE.md): Starter template for lightweight back-of-napkin Idea scratchpads (`docs/governance/ideas/`).
* [`governance/templates/PRD-TEMPLATE.md`](../templates/PRD-TEMPLATE.md): Starter template for Product Requirements Documents (PRDs) and MVP specs.
* [`governance/templates/EPIC-TEMPLATE.md`](../templates/EPIC-TEMPLATE.md): Starter template for new Epic blueprints.
* [`governance/templates/STORY-TEMPLATE.md`](../templates/STORY-TEMPLATE.md): Starter template for standalone Story specifications.
* [`governance/templates/ADR-TEMPLATE.md`](../templates/ADR-TEMPLATE.md): Starter template for Architecture Decision Records.
* [`governance/templates/DESIGN-SPEC-TEMPLATE.md`](../templates/DESIGN-SPEC-TEMPLATE.md): Starter template for Feature Design Specs.
* [`governance/templates/DESIGN-TEMPLATE.md`](../templates/DESIGN-TEMPLATE.md): Starter template for the project's root `DESIGN.md` (UX and layout rules).
* [`governance/templates/HANDOFF-TEMPLATE.md`](../templates/HANDOFF-TEMPLATE.md): Starter template for session handoffs.
* [`governance/templates/PR-TEMPLATE.md`](../templates/PR-TEMPLATE.md): Starter template for Pull Request reports, verification evidence, and delivery audits.

### F. Standardized Directory Index API Tables
Each folder's `README.md` (`docs/governance/backlog/README.md`, `docs/governance/design-specs/README.md`, etc.) acts as an API directory for AI models:

| ID | Document Link | Status | 1-Sentence Summary | Architecture / ADR Anchor |
|---|---|---|---|---|
| **Epic 26** | [`EPIC-a8f2c3-0026-EXAMPLE.md`](./epic-a8f2c3-0026-example/EPIC-a8f2c3-0026-EXAMPLE.md) | 🟨 In Progress | One-sentence summary of the initiative. | [`ADR-10`](../adr/ADR-a8f2c3-0010-example-decision.md) · [`Spec 1`](../design-specs/SPEC-0001-example-spec.md) |

### G. Machine-Parseable Story Checklists in `docs/governance/STATUS.md`
Checklists in `docs/governance/STATUS.md` must follow this regex-friendly format (`^\- \[[ x]\] \*\*Story X\.Y\*\*: [Description]`):

```markdown
- [x] **Story 26.5**: Short human-readable title
- [ ] **Story 26.1**: Another short human-readable title
```

---

## 6. Document Maintenance Cadence & Prohibitions

| Document | Trigger / Cadence | What It Contains | Prohibitions for AI Agents |
|---|---|---|---|
| **`docs/governance/governance/backlog/BACKLOG.md`** | Macro roadmap change | Master Epic catalog: goals, capabilities unlocked, exit criteria. Each Epic's `**Status:**` line is a **generated** view of its Stories. | 🚫 No detailed task lists or commit logs. 🚫 Do not hand-edit the status token. |
| **`docs/governance/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`** | Authored at start of Epic | YAML frontmatter, problem statement, ADR/Design Spec links, complete breakdown of Stories with exit criteria. | 🚫 No living commit logs or scratchpad diffs. |
| **`docs/governance/STATUS.md`** | **Regenerated by `./govern.py sync-status`** | **Entirely generated execution dashboard** (nothing hand-written):<br>1. **Active work**: in-progress Epics and Stories.<br>2. **Rollup Table**: 1 row per Epic; status derived from Stories, summary from Epic frontmatter `summary:`.<br>3. **Epic Checklists**: Checklists of **Stories** (`[ ]` $\rightarrow$ `[x]`). | 🚫 **NEVER** hand-edit this file at all (it is overwritten and its drift fails `./govern.py lint-docs`) — edit the Story `status:` instead. 🚫 **NEVER** write design RFCs, bug post-mortems, or commit diff dumps here. |
| **`docs/governance/governance/history/handoffs/HANDOFF-<workspace>-####-<slug>.md`** | Multi-commit sessions | Cross-Story context, open risks, and next steps for the subsequent agent. Per-Story detail lives in the Story's **Delivery & Evidence** section. Shared IDs omit the workspace token. | 🚫 Do not duplicate full design specs; link to canonical backlog. |

### Status Ownership & Generated Regions

A Story's `status:` is the sole hand-edited work-status value. Everything that restates it is generated by `./govern.py sync-status` and verified by `./govern.py lint-docs` (`generate_status_dashboard.py --check-only`): Epic frontmatter consistency, the whole of `STATUS.md` (which must equal what the generator writes), `BACKLOG.md` epic status lines, and the `docs/governance/backlog/README.md` status and story-count columns. Only contradicting values are rewritten; explicit `archived`/`living` Epic overrides and consistent hand-set values (for example an Epic left `in_progress` after all Stories close, pending operator verification) survive. Commits reference Stories with a `Story: X.Y` trailer, and a Story is closed by writing its `## 6. Delivery & Evidence` section. Only delivery evidence counts toward implementation. A commit that changes only planning documents (Story and Epic specs, handoffs, PRDs, design specs, ADRs, generated status views) still carries its trailer but does not make a `planned` Story drift. For a mixed commit, a Story whose specification is newly added in that commit is a planning reference for that Story. A Story whose existing specification changes only in frontmatter or its title/status/link header before Section 1 is also planning evidence for that Story, even when the same commit contains implementation files for other work. A metadata-only reset to `planned` also retires older delivery evidence for that Story; later delivery commits still count. Other Story references retain the commit's path-based classification. No project-owned commit exception list is needed.
