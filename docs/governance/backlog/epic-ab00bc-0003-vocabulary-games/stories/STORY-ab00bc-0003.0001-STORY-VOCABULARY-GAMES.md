---
id: "STORY-ab00bc-0003.0001"
epic_id: "EPIC-ab00bc-0003"
title: "Story Vocabulary Games"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0003-vocabulary-games/EPIC-ab00bc-0003-VOCABULARY-GAMES.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-2.1
---

# Story ab00bc-3.1 — Story Vocabulary Games

> **Parent Epic:** [Epic ab00bc-3 — Vocabulary Games](../EPIC-ab00bc-0003-VOCABULARY-GAMES.md)  
> **Status:** ✅ Completed  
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
- [x] **Task 3.1.1**: Add eligibility rules and fill `supportedModes`.
- [x] **Task 3.1.2**: Add locked-deck mode to `GameView` and the **Games** action to the overview.
- [x] **Task 3.1.3**: Add deterministic wrong answers and limit game options for story decks.
- [x] **Task 3.1.4**: Fix image loading in the games and enable Story Mode for story decks.
- [x] **Task 3.1.5**: Add unit tests for thresholds, wrong-answer selection, shared images, and unchanged bundled-deck behavior.
- [x] **Task 3.1.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [x] **Task 3.1.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 3.1.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/05-VOCABULARY-GAMES.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [x] **Task 3.1.9**: Session handoff — record delivery evidence in Section 6.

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
- A signed-in test account on a local test Backend (the `learnci-ios-10-1-test` Supabase stack, TEST environment) with two stories: **TEST Story: Games Seven Words** (seven distinct words, recorded audio, scene images) and **TEST Story: Games Two Words** (two words).
- A Debug build in the simulator connected to that Backend. The checked-in `Config/BackendEnvironments.json` points TEST at a different stack, so build with `BACKEND_ENVIRONMENTS_FILE` set to a file whose TEST entry targets the `learnci-ios-10-1-test` API (the simulator `LearnCI Story 10.1` already has such a build). The environment badge under your name should read the stack you chose.
- Both test stories exist only in that stack's database (they are not in a seed file); a database reset removes them.

### Step-by-Step Verification Flow
1. **Open story games**:
   - **Action**: On the **Dashboard**, tap the **Stories** card, open **TEST Story: Games Seven Words**, scroll down and tap **Games**. The chooser lists **Whole Story, 7 words** and its chapters; tap **Whole Story**.
   - **Expected Outcome**: **Choose a Game** lists Memory Match, Multiple Choice, Column Connect, Word Crush, Word Rain, and Story Mode, with the story's title under **Play Now**.
2. **Play Multiple Choice**:
   - **Action**: Select **Multiple Choice**, tap **Play Now**, and answer a question.
   - **Expected Outcome**: Each question is a story sentence with a word to translate, and the answers are translations of words from this story. Only one answer is correct; a wrong answer is asked again later.
3. **Switch games**:
   - **Action**: Finish the game so the results screen appears, tap **Return to Menu**, select **Word Crush**, then tap **Play Now**.
   - **Expected Outcome**: The board uses words from the same story.
4. **Try Story Mode**:
   - **Action**: Finish the game so the results screen appears, tap **Return to Menu**, select **Story Mode**, and tap **Play Now**.
   - **Expected Outcome**: Words appear in story order with their sentences.
5. **Check a small story**:
   - **Action**: Tap **Done**, go back to the library, open **TEST Story: Games Two Words**, tap **Games**, then **Whole Story**.
   - **Expected Outcome**: Only **Story Mode** is offered.
6. **Try the other games** (optional):
   - **Action**: Open **TEST Story: Games Seven Words** > **Games** > **Whole Story**, then play **Memory Match** (default picture mode), **Column Connect**, and **Word Rain** with **Play Now**.
   - **Expected Outcome**: Memory Match shows 3 pairs of story scene images and words, fully inside the cards, with a goal of 3 words. Column Connect runs three rounds (words, images, audio) using the story's words. Word Rain shows "Tap the word for:" with falling story words; a correct tap scores and a miss costs a heart.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: A **Games** action on the story overview opens a chooser (whole story or chapter), downloads media, then opens `GameView` locked to a story deck (`PublishedStoryGamesFlowView`, `PublishedStoryGameDeckBuilder`). `StoryGameProfile` holds the eligibility thresholds and option limits. Multiple Choice uses deterministic text wrong answers that exclude the answer, duplicate meanings, and words in the question sentence. Picture games use one card per scene image, Column Connect rounds depend on content, Memory Match images load through the shared resolver, and Story Mode plays in story order. Details: `docs/governance/architecture/05-VOCABULARY-GAMES.md`.
- **Gates passed**: `./govern.py lint-docs` passes. The unit suite passes. Docs reconciled (`05-VOCABULARY-GAMES.md`, architecture `README.md`, `game-engine.md`). Self-audit of edge cases is covered by unit tests (too few words, duplicate translations, no audio or images); a long phrase on small tiles was not checked visually. `./scripts/sync-contracts.sh` was not run.
- **Test evidence**: `xcodebuild test -only-testing:LearnCITests` on iPhone 17: 132 tests, 0 failures (19 new in `PublishedStoryGameTests`). Simulator run on the TEST stack with an existing signed-in account: whole-story chooser (7 words plus 3 chapters), all six games listed with the story title, Multiple Choice played with story sentences and answers, Word Crush board built from story words, Story Mode played in order with image and audio and logged time, and the two-word story offered only Story Mode. Memory Match (picture mode: 3 pairs from the story's scene images, goal 3), Column Connect (all three rounds: words, images, audio; audio not heard), and Word Rain (story words fall, a correct tap scores) were also played in the simulator.
- **Test plan vs actual**: Steps 3 and 4 no longer say "tap the stop button": the navigation bar, and its stop button, are hidden while a game runs, so the learner finishes the game and taps **Return to Menu** on the results screen. Step 1 now goes through the **Dashboard** Stories card (the **Input** tab has no Stories entry) and names the Seven Words story, since the library's first story is Two Words. Step 5 now starts with **Done**, step 6 covers the other three games, and the prerequisites name the test stories, the environment build and where the stories live. Playing Memory Match in picture mode showed the session goal still said 7 words with only 3 image pairs, and scene images overflowed the card, so the goal is now capped to the available cards and the image is cropped to the card. Playing Multiple Choice showed that a sentence can contain several vocabulary words, so wrong answers now exclude words found in the question sentence.
- **Known gaps / deferred**: No way to stop a game mid-session (existing behavior for every game). The Multiple Choice tile still says "4 options" even when fewer are offered. Long phrases on small tiles were not checked. Column Connect's header counts links across rounds (for example 4 / 7 at the start of the three-pair image round). The two test stories were derived from the existing test story and are not in a seed file.

- **Reviewed revision**: `c5ec059c4e4be5bdbf7d705cb8dee649f253b70d`

### Integration Evidence
- Reviewed revision: `c5ec059c4e4be5bdbf7d705cb8dee649f253b70d`
- Integration mode: `ancestry`
- Integration commit: `7a752e262e01e396bb10b7c07b68b205110bc49a` on `main` (target resolved from Project default)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests` — passed: on
DEBUG: Session is NIL
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
2026-12-31 17:12:31.752787-0500 LearnCI[98930:77977064] [player] <<<< FigFilePlayer >>>> signalled err=-12864 at <>:10696
2026-12-31 17:12:31.753006-0500 LearnCI[98930:77977064] [player] <<<< FigFilePlayer >>>> signalled err=-12864 at <>:10696

Test session results, code coverage, and logs:
	/Users/alanglass/Library/Developer/Xcode/DerivedData/LearnCI-fsgitofmhwbvkefaluqeyxphcqhh/Logs/Test/Test-LearnCI-2026.12.31_17-11-49--0500.xcresult

** TEST SUCCEEDED **

Testing started
- Merge authorization: Alan Glass
