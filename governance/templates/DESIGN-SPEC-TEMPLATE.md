---
id: SPEC-<workspace>-####
title: "[Feature / Subsystem Design Specification]"
type: design-spec
status: draft # draft | living | accepted | superseded
created: YYYY-MM-DD
updated: YYYY-MM-DD
# epic_id: EPIC-<workspace>-#### # Optional local working reference
# prd: "docs/governance/product/PRD-<workspace>-####-<slug>.md" # Optional: the requirements this design satisfies
# adrs:
#   - docs/governance/adr/ADR-<workspace>-####-<slug>.md
# related_docs: # Optional: repository-relative paths to other dashboard-supported documents
#   - docs/governance/adr/ADR-<workspace>-####-<slug>.md
surfaces:
  - app
---

# Feature Design Spec — [Feature Name]

> **Category:** Technical & UX Design Specification  
> **Status:** 🟦 Draft <!-- or 🟢 Living -->  
> **Index:** [`docs/governance/design-specs/README.md`](README.md)  
> **Requirements (PRD):** [`PRD-<workspace>-####-<slug>.md`](../product/PRD-<workspace>-####-<slug>.md) <!-- Optional: delete if none -->  
> **Associated Epic:** [`EPIC-<workspace>-####-<SLUG>.md`](../backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md)

---

## 1. Executive Summary & Problem Framing
[High-level overview of the feature, target operator workflow, and architectural role.]

---

## 2. User Experience & UI Component Hierarchy
[Visual layout, interaction flows, keyboard shortcuts, and state progression.]

```text
┌─────────────────────────────────────────────────────────────┐
│ Visual Wireframe / Component Hierarchy                      │
└─────────────────────────────────────────────────────────────┘
```

---

## 3. Data Contracts & State Machine

### Example Data or Interface Contract
```json
{
  "op": "feature_operation",
  "payload": {
    "key": "value"
  }
}
```

### State Transitions
```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> InProgress: user_action
    InProgress --> Completed: success
    InProgress --> Failed: error
```

---

## 4. Component-by-Component Technical Requirements
* **Component or layer (`<path>/`)**: Responsibilities, state, and integration points.
* **Service or process (`<path>/`)**: Interfaces, background work, and data access.
* **Data storage (`<path>/`)**: Records, constraints, access rules, and migrations.

---

## 5. Verification Strategy & Acceptance Criteria
* [ ] Unit test assertions
* [ ] Integration regression checks
* [ ] Visual/manual operator verification steps
