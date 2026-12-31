---
id: STORY-<workspace>-####.####
epic_id: EPIC-<workspace>-####
title: "[Story Title]"
type: story-spec # story-spec | story-issue | story-bug
status: planned # planned | in_progress | in_review | closing | completed
surfaces:
  - app
parent_epic: "docs/governance/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md"
# design_spec: "docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md" # Optional local working path
# adrs:
#   - docs/governance/adr/ADR-<workspace>-####-<slug>.md
# related_docs: # Optional: repository-relative paths to other dashboard-supported documents
#   - docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md
# release: the Release (R1, from docs/governance/backlog/ROADMAP.md) this Story targets; blank = unscheduled. Set with `./govern.py set-story-release`.
release: ""
# branch: optional feature branch, named <prefix>/story-X-Y-short-name; prefix comes from .governance story_branch_prefix or the AI model name when unset.
# target_branch: optional integration target; resolve from project configuration or operator direction, never assume main/master.
# review_url: optional credential-free http(s) pull/merge request link; blank for local-only integration.
# depends_on: # Optional: predecessor Story ids (STORY-<workspace>-####.####); drives the dashboard Kanban order
#   - STORY-<workspace>-####.####
---

# Story X.Y — [Story Title]

> **Parent Epic:** [Epic N — [Epic Title]](../EPIC-<workspace>-####-<SLUG>.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
[As a [role], I want [capability] so that [benefit]. Concrete 1-2 sentence description.]

---

## 2. Scope & Technical Requirements
- [ ] **Surface 1 (e.g. application)**: [Components, state, navigation, event handling]
- [ ] **Surface 2 (e.g. service)**: [Interfaces, state transitions, background work]
- [ ] **Surface 3 (e.g. data store)**: [Records, access rules, indexes, migrations]
- [ ] **UI pattern** *(keep only when `surfaces:` includes a UI surface such as `app` or `web`; otherwise delete this line)*: [Link the `design_spec` above and `DESIGN.md` if the project has one, and state the interaction pattern as a reviewable criterion — e.g. for a management screen: "Show records in a compact list or table; put actions on each row; provide an Add button that opens a dedicated form"]
- [ ] **Compatibility stance**: [Defaults to the project's `lifecycle_phase` in `.governance` (`pre-release`, `beta`, `live`, `maintenance`; see AGENTS.md). Write `follows project phase`, or state and justify an exception, e.g. migrating the operator's own local data. Delete this line if the Story touches no schema, API, file format or persisted data]
- [ ] **Invariants**: [Boundary rules, performance constraints, error handling]

---

## 3. Atomic Tasks
- [ ] **Task X.Y.1**: [Concrete technical task 1 — e.g. data model and persistence changes]
- [ ] **Task X.Y.2**: [Concrete technical task 2 — e.g. request or event handling]
- [ ] **Task X.Y.3**: [Concrete technical task 3 — e.g. user interface integration]
- [ ] **Task X.Y.4**: [Concrete technical task 4 — e.g. Automated test coverage & live verification]
- [ ] **Task X.Y.5**: [Reconcile the Section 5 verification steps with what shipped and record a Test plan vs actual note in Section 6]
- [ ] **Task X.Y.6**: [Documentation reconciliation — update relevant design spec in docs/governance/design-specs/ or architecture spec in docs/governance/architecture/ with shipped behavior, contracts, and flags]
- [ ] **Task N.M.7**: [Session handoff — update docs/governance/history/handoffs/HANDOFF-<workspace>-####-<slug>.md with test evidence and next steps]

---

## 4. Acceptance Gates & AI Self-Audit

### Automated Verification Gates
- [ ] `[Test command 1 — e.g. your test runner + target]`
- [ ] `[Build / compile command — e.g. make build]`
- [ ] `[Lint / type-check — e.g. make lint or mypy]`

### AI Self-Audit & Defect Remediation (Mandatory for Code Changes)
> *The AI agent MUST complete this audit and resolve all issues prior to setting the story to `in_review` or submitting work. Agents stop at `in_review`. Only an operator verifies into `closing`; completion requires integrated checks and separately authorized integration.*
- [ ] **Diff Hygiene**: Inspect `git diff` to verify only intended files/lines were touched. Ensure no leftover debugging statements, temporary prints, or commented-out code.
- [ ] **Defect & Regression Triage**: Investigate and fix any newly failing tests, compilation errors, or linter warnings immediately. Never bypass or silence failing checks.
- [ ] **Documentation Reconciliation**: Verify that relevant design specs (`docs/governance/design-specs`) and architecture docs (`docs/governance/architecture`) were updated to reflect actual shipped behavior, contracts, and flags.
- [ ] **Handoff Document Maintenance**: Updated `docs/governance/governance/history/handoffs/HANDOFF-<workspace>-####-<slug>.md` with test evidence and next-story guidance.
- [ ] **Edge Cases & Error Handling**: Verify null/nil safety, error boundary captures, network timeouts, and boundary condition inputs.
- [ ] **State & Resource Teardown**: Confirm scratch databases, temp files, ephemeral worktrees, and test processes have been safely cleaned up.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- [List only prerequisites the operator must provide, such as a signed-in test account or an already-open app. The AI agent handles commands, services, fixtures, and other setup it can perform.]

### Step-by-Step Verification Flow
1. **[Step 1: Initial State & Navigation]**:
   - **Action**: [Navigate from the app's normal entry point using named menus, tabs, or controls. Use a direct URL only for a condition unavailable through navigation, and explain why.]
   - **Expected Outcome**: [Describe the visible state reached]
2. **[Step 2: Trigger Primary Functional Action]**:
   - **Action**: [Describe the exact in-app controls and values to use]
   - **Expected Outcome**: [Describe the visible result]
3. **[Step 3: Verify Persistence & Feedback]**:
   - **Action**: [Use the app to revisit or refresh the relevant view, if persistence is in scope]
   - **Expected Outcome**: [Describe what remains visible]
4. **[Step 4: Edge Case / Failure Path]**:
   - **Action**: [Describe an in-app edge case, when relevant]
   - **Expected Outcome**: [Describe the visible response]

### Operator Sign-Off
- [ ] **Human Verification Verified By**: `[Operator Name / Handle]`
- [ ] **Verification Date**: `YYYY-MM-DD`
- [ ] **Outcome**: Pass / Needs Revision

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: [Behavior, contracts, and files delivered, in a few lines]
- **Gates passed**: [Acceptance gates from Section 4 and how each was satisfied]
- **Test evidence**: [Commands run and their results]
- **Test plan vs actual**: [Each Section 5 step that changed during implementation and why, or "No changes"]
- **Known gaps / deferred**: [Anything intentionally left out, or "None"]
- **Reviewed revision**: [Recorded by operator verification]
