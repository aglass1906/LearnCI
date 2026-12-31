---
id: "STORY-ab00bc-0002.0003"
epic_id: "EPIC-ab00bc-0002"
title: "Spaced Review Schedule"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-2.1
  - STORY-ab00bc-2.2
---

# Story ab00bc-2.3 — Spaced Review Schedule

> **Parent Epic:** [Epic ab00bc-2 — Flashcards & Review](../EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want flashcards I have studied to come back when they are due so that I remember words over time.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on story decks from [Story ab00bc-2.1](STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md) and saved story items from [Story ab00bc-2.2](STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md).
- [ ] **Cross-repository dependency**: Requires a new owner-only `LearnCI_Backend` table for review schedules. Develop and verify against a local Supabase stack; applying the migration to production is a separate, operator-approved step.
- [ ] **Schedule records**: Add a SwiftData model, DTO, and `SyncManager` steps for one record per learner, language, and normalized lemma. Saved items without a lemma use their normalized text. Store the due date, interval, ease, review count, and last review time. The same lemma in two stories shares one record.
- [ ] **Scheduling**: Use the first grade given to each card in a session. Start with an SM-2 style schedule: **Again** is due in 10 minutes and resets the interval, **Hard** grows it slightly, **Good** moves to 1 day, then 3 days, then multiplies by the ease, and **Easy** grows faster. Keep the algorithm in one pure type with an injectable clock. `SmartSessionManager` still orders cards within the session.
- [ ] **Scope of cards**: Schedule story deck cards and all saved study words. Bundled decks keep their current behavior.
- [ ] **Review entry**: Add a **Due for Review** card to the Dashboard and a **Review Due** action to **Saved Study Words**, each showing the due count. A review session takes due cards first, oldest first. When nothing is due, show when the next card is due.
- [ ] **Card content**: Build review cards from saved study words and from story decks the learner has studied. Remember studied story decks by row ID and chapter ID on the device, and rebuild them from the current package. Skip cards whose story is unavailable without deleting their schedule.
- [ ] **Story decks**: When studying a story deck, put due cards first, then new cards, then the rest.
- [ ] **Out of scope**: Scheduling for bundled decks, game results affecting the schedule, notifications, and review on the web.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Use `LayoutCardView` on the Dashboard and the existing flashcard session for review. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). This adds new data only. Existing saved words start unscheduled.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 2.3.1**: Add the scheduling algorithm and the schedule model.
- [ ] **Task 2.3.2**: Add sync for schedules.
- [ ] **Task 2.3.3**: Record grades from `GameSessionViewModel` and order session cards by due date.
- [ ] **Task 2.3.4**: Add the Dashboard card and the **Review Due** action.
- [ ] **Task 2.3.5**: Add unit tests for each grade, repeated grades in one session, shared lemmas, unavailable stories, and sync conflicts.
- [ ] **Task 2.3.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 2.3.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 2.3.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/02-FLASHCARDS-REVIEW.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/data-sync.md`.
- [ ] **Task 2.3.9**: Session handoff — record delivery evidence in Section 6.

---

## 4. Acceptance Gates & AI Self-Audit

### Automated Verification Gates
- [ ] `./scripts/sync-contracts.sh`
- [ ] `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`
- [ ] `./govern.py lint-docs`

### AI Self-Audit & Defect Remediation (Mandatory for Code Changes)
> *The AI agent MUST complete this audit and resolve all issues prior to setting the story to `in_review` or submitting work. Agents stop at `in_review`. Only an operator verifies into `closing`; completion requires integrated checks and separately authorized integration.*
- [ ] **Diff Hygiene**: Inspect `git diff` to verify only intended files/lines were touched. Ensure no leftover debugging statements, temporary prints, or commented-out code.
- [ ] **Defect & Regression Triage**: Investigate and fix any newly failing tests, compilation errors, or linter warnings immediately. Never bypass or silence failing checks.
- [ ] **Documentation Reconciliation**: Verify that relevant design specs (`docs/governance/design-specs`) and architecture docs (`docs/governance/architecture`) were updated to reflect actual shipped behavior, contracts, and flags.
- [ ] **Handoff Document Maintenance**: Record test evidence and next-story guidance in Section 6.
- [ ] **Edge Cases & Error Handling**: Verify no due cards, offline grading, a deleted saved word, an unpublished story, and two devices grading the same word.
- [ ] **State & Resource Teardown**: Confirm grades given before leaving a session early are kept.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with vocabulary and several saved study words that are already due. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **See due cards**:
   - **Action**: Open **Dashboard**.
   - **Expected Outcome**: The **Due for Review** card shows the number of due cards.
2. **Review them**:
   - **Action**: Tap the card and start the session, then grade every card **Easy**.
   - **Expected Outcome**: The due cards appear and the session ends with **Session Complete!**.
3. **Confirm the schedule**:
   - **Action**: Return to **Dashboard**, then close and reopen the app.
   - **Expected Outcome**: No cards are due and the next review time is shown.
4. **Check Saved Study Words**:
   - **Action**: Tap **Learn**, then **Saved Study Words**.
   - **Expected Outcome**: **Review Due** shows that nothing is due.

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
