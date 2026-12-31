---
id: "STORY-ab00bc-0003.0002"
epic_id: "EPIC-ab00bc-0003"
title: "Story Listening Challenge"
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

# Story ab00bc-3.2 — Story Listening Challenge

> **Parent Epic:** [Epic ab00bc-3 — Vocabulary Games](../EPIC-ab00bc-0003-VOCABULARY-GAMES.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to fill in missing words while listening to story sentences so that I practice understanding spoken language.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the story games flow from [Story ab00bc-3.1](STORY-ab00bc-0003.0001-STORY-VOCABULARY-GAMES.md).
- [ ] **Exercises**: Build one card per `learning_manifest.cloze` entry in the target language whose text unit has the `audio_cloze` capability and a recorded clip. Use the entry ID as the card ID and keep the entry's answer and wrong answers on the card.
- [ ] **Blanking**: Blank only the token range the entry references, including answers that span several tokens. `ClozeManager` uses this prepared challenge for story cards and keeps its current behavior for bundled decks.
- [ ] **Answers**: Use the published wrong answers. Studio publishes two or three, so show the answer plus the available wrong answers and offer only option counts the deck supports. Never pad with random words.
- [ ] **Audio**: Play the recorded sentence. Offer **Word then Sentence** only when every card has word timings for its answer. Drop a card whose audio fails to download.
- [ ] **Availability**: Add Listening Challenge to the story's games when at least 3 exercises are usable. It can be offered even when the vocabulary deck is too small for other games.
- [ ] **Out of scope**: Text-only fill-in-the-blank and typed answers.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse `AudioClozeGameView` and its settings. Support Dynamic Type and VoiceOver labels.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 3.2.1**: Build cloze cards from the package.
- [ ] **Task 3.2.2**: Let `ClozeManager` use prepared challenges.
- [ ] **Task 3.2.3**: Limit Listening Challenge settings for story decks and add the game to eligibility.
- [ ] **Task 3.2.4**: Add unit tests for repeated words, multi-token answers, Unicode ranges, missing audio, and two wrong answers.
- [ ] **Task 3.2.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 3.2.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 3.2.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/05-VOCABULARY-GAMES.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [ ] **Task 3.2.8**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a story without audio, a failed download, a word repeated in one sentence, and a long sentence.
- [ ] **State & Resource Teardown**: Confirm audio stops when moving on or leaving the game.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with at least three cloze exercises and recorded audio, and one story without audio. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Start the game**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, tap **Games**, **Whole Story**, **Listening Challenge**, and **Play Now**.
   - **Expected Outcome**: A recorded sentence plays and the text shows one blank.
2. **Answer**:
   - **Action**: Tap the correct word.
   - **Expected Outcome**: The answer is marked correct and the next sentence follows.
3. **Check a story without audio**:
   - **Action**: Go back to the library, open the second story, and tap **Games**.
   - **Expected Outcome**: **Listening Challenge** is not listed.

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
