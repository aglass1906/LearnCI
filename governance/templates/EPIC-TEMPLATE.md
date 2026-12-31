---
id: EPIC-<workspace>-####
title: "[Initiative / Capability Title]"
type: epic-plan
status: planned # planned | in_progress | completed | archived
created: YYYY-MM-DD
updated: YYYY-MM-DD
# prd: "docs/governance/product/PRD-<workspace>-####-<slug>.md" # Optional: the requirements this Epic delivers
# design_spec: "docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md" # Optional local working path
# adrs:
#   - docs/governance/adr/ADR-<workspace>-####-<slug>.md
# related_docs: # Optional: repository-relative paths to other dashboard-supported documents
#   - docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md
surfaces:
  - app
stories_total: 0
stories_done: 0
horizon: "far"
---

# Epic X — [Initiative / Capability Title]

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
[Concise 1-2 paragraph description of the business/user goal, the architectural capability being unlocked, and why it matters.]

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: Links to the PRD (`docs/governance/product`), Feature Design Specs (`docs/governance/design-specs`) and ADRs (`docs/governance/adr`). Create an ADR when the design is a big architecture change.
- **Compatibility stance**: [Defaults to the project's `lifecycle_phase` in `.governance`; write `follows project phase` or state and justify an exception.]
- **Core Invariants**:
  1. [Invariant 1: e.g. data boundary or reliable offline behavior]
  2. [Invariant 2: e.g. interface compatibility or error handling]
  3. [Invariant 3: e.g. consistency between components]

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| **Story N.1** | [Story 1 Title] | 🟦 Planned | `STORY-<workspace>-####.0001-<SLUG>.md` |
| **Story N.2** | [Story 2 Title] | 🟦 Planned | `STORY-<workspace>-####.0002-<SLUG>.md` |

### Mandatory Acceptance Gate for Every Story
Before marking any story complete, the implementing agent must:
1. Self-audit code, schema, and protocol contracts for diff hygiene and defect remediation.
2. Reconcile living design documentation (`docs/governance/design-specs` or `docs/governance/architecture`) to ensure code and specs never diverge.
3. Execute automated tests the project's automated test suite and document the human verification procedure.
4. Record commands, outputs, and verification evidence in the story handoff.

### Two-Tier Documentation Invariant
- **Tier 1 (Story Task — Mandatory)**: Every code story that modifies APIs, schemas, UI states, or invariants must include an atomic task to update the corresponding feature design spec (`docs/governance/design-specs`) or architecture spec (`docs/governance/architecture`).
- **Tier 2 (Epic Story — Large Initiatives)**: For complex multi-story Epics (5+ stories or major architectural initiatives), scope a concluding story (e.g. `Story X.Z — Subsystem Architectural Consolidation, Sequence Diagrams & Runbook`) to synthesize end-to-end system flows and operator runbooks.


---

## 4. Verification & Testing Strategy

### Mandatory 3-Phase Testing Protocol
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
```
