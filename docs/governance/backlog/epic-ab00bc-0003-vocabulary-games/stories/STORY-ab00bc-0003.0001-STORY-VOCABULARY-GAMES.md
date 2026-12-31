---
id: "STORY-ab00bc-0003.0001"
epic_id: "EPIC-ab00bc-0003"
title: "Story Vocabulary Games"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0003-vocabulary-games/EPIC-ab00bc-0003-VOCABULARY-GAMES.md"
origin_workspace_id: "ab00bc"
release: ""
depends_on:
  - STORY-ab00bc-2.1
---

# Story ab00bc-3.1 — Story Vocabulary Games

> **Parent Epic:** [Epic ab00bc-3 — Vocabulary Games](../EPIC-ab00bc-0003-VOCABULARY-GAMES.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to play vocabulary games with words from a story so that practice feels connected to what I read.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the deck builder, media resolution, and chapter chooser from [Story ab00bc-2.1](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md).
- [ ] **Entry point**: Add a **Games** action to the story overview. After choosing the whole story or a chapter, open `GameView` at game selection with only the supported games. Hide the action when no game is supported.
- [ ] **Locked deck**: Add a locked-deck mode to `GameView`. It keeps the story deck through setup and **Return to Menu**, hides deck and tag selection, never falls back to a bundled deck, and does not overwrite the learner's saved game type or last deck.
- [ ] **Eligibility**: Count cards with distinct words and distinct translations. Offer Memory Match and Column Connect from 3 cards, Multiple Choice from 3, Word Rain from 3, Word Crush from 6, and Story Mode from 1. Limit Word Crush grid sizes, Word Rain word counts, and Multiple Choice option counts to what the deck supports. Record these thresholds in one place. Stories can be small: one Studio test publication had seven vocabulary entries but only three distinct words.
- [ ] **Multiple Choice**: Choose wrong answers deterministically for each card, preferring the same part of speech and a similar CEFR level, and excluding the answer and duplicate meanings. Use text answers. Offer **Audio Only** only when every card has recorded audio.
- [ ] **Images and audio**: Several words can share one scene image. Offer picture modes in Memory Match and Word Crush, and the image round in Column Connect, only when enough cards have distinct images, using one card per image. Offer the Column Connect audio round only when every card has word audio. Route `MemoryGameView` and `LinkerGameView` image loading through the shared resolver.
- [ ] **Story Mode**: `GameView` and `GameSelectionView` currently filter out Story Mode. Allow it for story decks only, in reading order, with the translation available as a hint.
- [ ] **Out of scope**: Listening Challenge ([Story ab00bc-3.2](STORY-ab00bc-0003.0002-STORY-LISTENING-CHALLENGE.md)), ordering games ([Story ab00bc-3.3](STORY-ab00bc-0003.0003-ORDERING-GAMES.md)), comprehension questions ([Story ab00bc-1.2](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0002-CHAPTER-COMPREHENSION-QUIZZES.md)), and curated game banks.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the existing game selection, setup, and results screens. Support Dynamic Type and VoiceOver labels.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 3.1.1**: Add eligibility rules and fill `supportedModes`.
- [ ] **Task 3.1.2**: Add locked-deck mode to `GameView` and the **Games** action to the overview.
- [ ] **Task 3.1.3**: Add deterministic wrong answers and limit game options for story decks.
- [ ] **Task 3.1.4**: Fix image loading in the games and enable Story Mode for story decks.
- [ ] **Task 3.1.5**: Add unit tests for thresholds, wrong-answer selection, shared images, and unchanged bundled-deck behavior.
- [ ] **Task 3.1.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 3.1.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 3.1.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/03-VOCABULARY-GAMES.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [ ] **Task 3.1.9**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a deck with too few words, duplicate translations, a story without audio or images, and long phrases on small tiles.
- [ ] **State & Resource Teardown**: Confirm leaving a game stops audio and timers.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with at least six vocabulary words and recorded audio, and one story with two vocabulary words. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Open story games**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, tap **Games**, then **Whole Story**.
   - **Expected Outcome**: Game selection lists the available games and shows the story's title.
2. **Play Multiple Choice**:
   - **Action**: Select **Multiple Choice**, tap **Play Now**, and answer a question.
   - **Expected Outcome**: The question and answers use words from the story.
3. **Switch games**:
   - **Action**: Tap the stop button, then **Return to Menu**, select **Word Crush**, then tap **Play Now**.
   - **Expected Outcome**: The board uses words from the same story.
4. **Try Story Mode**:
   - **Action**: Tap the stop button, then **Return to Menu**, select **Story Mode**, and tap **Play Now**.
   - **Expected Outcome**: Words appear in story order with their sentences.
5. **Check a small story**:
   - **Action**: Go back to the library, open the second story, and tap **Games**.
   - **Expected Outcome**: Only **Story Mode** is offered.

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
