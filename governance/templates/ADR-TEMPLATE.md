---
id: ADR-<workspace>-####
title: "[Short, Descriptive Title of Decision]"
type: adr
status: proposed # proposed | accepted | rejected | superseded
date: YYYY-MM-DD
deciders:
  - System Architects / Lead Engineers
# epic_id: EPIC-<workspace>-#### # Optional
consulted:
  - Claude Code / Antigravity / Team
# related_docs: # Optional: repository-relative paths to other dashboard-supported documents
#   - docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md
---

# ADR <workspace>-#### — [Short, Descriptive Title of Decision]

> **Category:** Architecture Decision Record  
> **Status:** 🟦 Proposed <!-- or ✅ Accepted -->  
> **Index:** [`docs/governance/adr/README.md`](README.md)  
> **Applies to:** [`EPIC-<workspace>-####-<SLUG>.md`](../backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md)

---

## 1. Context & Problem Statement
[Describe the context, problem statement, and forces at play. What changed? What architectural conflict or performance/isolation limit did we encounter?]

---

## 2. Decision Drivers & Invariants
* **Driver 1**: [Requirement or constraint that influences the decision]
* **Driver 2**: [Requirement or constraint that influences the decision]
* **Driver 3**: [Requirement or constraint that influences the decision]

---

## 3. Considered Options
1. **Option 1**: [Description of Option 1]
   - *Pros*: ...
   - *Cons*: ...
2. **Option 2**: [Description of Option 2]
   - *Pros*: ...
   - *Cons*: ...
3. **Option 3 (Chosen)**: [Description of Option 3]
   - *Pros*: ...
   - *Cons*: ...

---

## 4. Decision Outcome
**Chosen Option**: Option 3 because [clear, concise rationale explaining non-obvious trade-offs].

### Key Architectural Invariants Established
1. [Invariant 1]
2. [Invariant 2]

---

## 5. Consequences & Trade-offs
* **Positive Consequences**:
  - [What becomes easier, safer, or faster?]
* **Negative Consequences / Mitigations**:
  - [What becomes harder? How do we mitigate it?]

---

## 6. Implementation & Compliance Lineage
* **Parent Epic**: [`EPIC-<workspace>-####-<SLUG>.md`](../backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md)
* **Stories Enforcing this ADR**:
  - [`Story N.M`](../backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md)
