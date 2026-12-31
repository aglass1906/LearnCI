---
id: "STORY-ab00bc-0003.0003"
epic_id: "EPIC-ab00bc-0003"
title: "Word Order & Scene Ordering Games"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0003-vocabulary-games/EPIC-ab00bc-0003-VOCABULARY-GAMES.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-3.1
---

# Story ab00bc-3.3 — Word Order & Scene Ordering Games

> **Parent Epic:** [Epic ab00bc-3 — Vocabulary Games](../EPIC-ab00bc-0003-VOCABULARY-GAMES.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to put shuffled words and scenes back in order so that I practice sentence structure and follow the plot.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the story games flow from [Story ab00bc-3.1](STORY-ab00bc-0003.0001-STORY-VOCABULARY-GAMES.md).
- [ ] **Word Order**: Use text units with the `word_order` capability and 3–12 tokens, excluding units whose tokens are all identical. Show the shuffled tokens and the translation as a hint. The learner taps tokens to build the sentence and taps a placed token to remove it. Compare by token text so repeated words are interchangeable. After a correct answer, show the original sentence and play its clip when available.
- [ ] **Scene Ordering**: Offer this when the `scene_ordering` capability exists. Each round uses 3–5 consecutive scenes of one chapter, shown with their title, image, and first line. The learner drags scenes into order or uses move controls. Skip chapters with fewer than 3 scenes.
- [ ] **Session**: Add both as game types available only for story decks, inside the shared lifecycle with scoring, `GameFeedbackManager`, results, and `UserActivity` logging. Play up to 10 rounds. Shuffle so the starting order is never already correct.
- [ ] **Checking**: **Check** marks the result. After a wrong answer the learner can retry once, then sees the correct order.
- [ ] **Out of scope**: Ordering games for bundled decks and timed leaderboards.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Match the look of the existing games. Every drag action also has a tap or accessibility action. Support Dynamic Type and VoiceOver labels.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 3.3.1**: Add exercise generation for both games.
- [ ] **Task 3.3.2**: Add the two game types and their view models.
- [ ] **Task 3.3.3**: Build both game views and connect them to `ActiveSessionView`.
- [ ] **Task 3.3.4**: Add unit tests for selection, shuffling, repeated tokens, languages without spaces, and scoring.
- [ ] **Task 3.3.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 3.3.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 3.3.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/05-VOCABULARY-GAMES.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [ ] **Task 3.3.8**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify no eligible sentences, chapters with fewer than 3 scenes, missing images, and missing translations.
- [ ] **State & Resource Teardown**: Confirm timers and audio stop when leaving a game.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with short sentences and a chapter of at least three scenes. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Play Word Order**:
   - **Action**: Tap **Input**, then **Stories**, then the story, tap **Games**, **Whole Story**, **Word Order**, and **Play Now**.
   - **Expected Outcome**: Shuffled words and a translation hint appear.
2. **Check a sentence**:
   - **Action**: Tap the words in the correct order and tap **Check**.
   - **Expected Outcome**: The sentence is marked correct and the score increases.
3. **Play Scene Ordering**:
   - **Action**: Tap the stop button, then **Return to Menu**, select **Scene Ordering**, and tap **Play Now**.
   - **Expected Outcome**: Shuffled scenes from one chapter appear.
4. **Get it wrong**:
   - **Action**: Tap **Check** with the scenes out of order twice.
   - **Expected Outcome**: The first try allows a retry and the second shows the correct order.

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
