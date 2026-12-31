---
id: "STORY-ab00bc-0002.0001"
epic_id: "EPIC-ab00bc-0002"
title: "Story Flashcard Decks"
type: "story-spec"
status: "in_review"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-1.1
---

# Story ab00bc-2.1 — Story Flashcard Decks

> **Parent Epic:** [Epic ab00bc-2 — Flashcards & Review](../EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md)  
> **Status:** 🟧 In Review<br>
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to study flashcards made from a story's vocabulary so that I can review new words in the context where I met them.

---

## 2. Scope & Technical Requirements
- [x] **Dependency**: Builds on the adapter, caches, overview, and reader from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md).
- [x] **Deck builder**: Add a deck builder on top of the shared adapter that turns `learning_manifest.vocabulary` for the target language into a `CardDeck`, for the whole story or one chapter. Map the lemma to `wordTarget`, the translation to `wordNative`, and the first occurrence's text and translation to `sentenceTarget` and `sentenceNative`. Skip entries without a translation. Merge entries with the same lemma into one card. Derive the deck ID from the row ID and chapter ID, and each card ID from the vocabulary ID.
- [x] **Source reference**: Give `LearningCard` an optional source reference holding `published_story_id` (the row ID), canonical `story_id`, `content_revision`, `language_code`, `chapter_id`, `scene_id`, `text_unit_id`, the unit's `content_hash`, and optional `token_id`, `vocabulary_id`, and `spoken_unit_id`. Bundled deck JSON without it must still decode.
- [x] **Long passages**: When a text unit holds several sentences, use only the sentence around the occurrence if the target and translated text split into the same number of sentences and word timings cover that sentence or the unit has no audio. Otherwise keep the whole unit.
- [x] **Card media**: Sentence audio is the occurrence's spoken-unit clip. Word audio is the time range of that token's `word_timings` inside the clip, and is absent without timings. The image is the one the adapter resolves for the scene. Register these with a shared resolver so `AudioManager.resolveAudioURL` and `DataManager.resolveURL` find them by folder and file name, and extend `AudioManager` to play a time range and continue a sequence afterward.
- [x] **Preparation**: Download the deck's media into the story media cache before the session, showing progress and allowing cancel. A file that fails to download leaves that card without it.
- [x] **Entry point**: Add a **Flashcards** action to the story overview when the `flashcards` capability and at least one usable card exist. It opens a chooser for **Whole Story** or one chapter, with card counts. Register the deck with `DataManager.registerVirtualDeck` and open `GameView` limited to flashcards.
- [x] **Session behavior**: Keep the story deck selected through setup, and do not overwrite the learner's last selected bundled deck. Speak the back of the card in the package's native language. Hide the save control on story cards until [Story ab00bc-2.2](STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md) adds story-aware saving.
- [x] **Out of scope**: Saved words, long-term scheduling, games, listing story decks in the deck browser, and limiting cards to scenes already read.
- [x] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the existing flashcard setup, session, and results screens. Support Dynamic Type and VoiceOver labels.
- [x] **Compatibility stance**: follows project phase (`pre-release`). New card and deck fields are optional so bundled decks keep decoding.
- [x] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 2.1.1**: Add the deck builder and the optional source reference.
- [x] **Task 2.1.2**: Add shared media resolution and time-range playback.
- [x] **Task 2.1.3**: Add the overview action, chapter chooser, and media preparation.
- [x] **Task 2.1.4**: Adapt `GameView` and `GameSessionViewModel` for story decks.
- [x] **Task 2.1.5**: Add unit tests for all six fixtures, duplicate lemmas, missing translations, long passages, media resolution, and bundled deck decoding.
- [x] **Task 2.1.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [x] **Task 2.1.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 2.1.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/02-FLASHCARDS-REVIEW.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [x] **Task 2.1.9**: Session handoff — record delivery evidence in Section 6.

---

## 4. Acceptance Gates & AI Self-Audit

### Automated Verification Gates
- [x] `./scripts/sync-contracts.sh`
- [x] `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`
- [x] `./govern.py lint-docs`

### AI Self-Audit & Defect Remediation (Mandatory for Code Changes)
> *The AI agent MUST complete this audit and resolve all issues prior to setting the story to `in_review` or submitting work. Agents stop at `in_review`. Only an operator verifies into `closing`; completion requires integrated checks and separately authorized integration.*
- [x] **Diff Hygiene**: Inspect `git diff` to verify only intended files/lines were touched. Ensure no leftover debugging statements, temporary prints, or commented-out code.
- [x] **Defect & Regression Triage**: Investigate and fix any newly failing tests, compilation errors, or linter warnings immediately. Never bypass or silence failing checks.
- [x] **Documentation Reconciliation**: Verify that relevant design specs (`docs/governance/design-specs`) and architecture docs (`docs/governance/architecture`) were updated to reflect actual shipped behavior, contracts, and flags.
- [x] **Handoff Document Maintenance**: Record test evidence and next-story guidance in Section 6.
- [x] **Edge Cases & Error Handling**: Verify a story without vocabulary, a story without audio, missing media, loss of network during preparation, and an L0 story.
- [x] **State & Resource Teardown**: Confirm leaving the session stops card audio and that starting a session stops story playback.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- The **LearnCI Story 1.1** simulator is open in Device Hub, running a Debug build connected to the local TEST Backend at `127.0.0.1:57321`. The implementing agent leaves both running. If the app is relaunched from the Home Screen icon, it can leave TEST; reopen it through that Debug launch so the header shows **TEST**.
- If the app is on the sign-in screen, tap **Use Password Instead** and sign in as the test learner. The header then shows **Learner Tester**.
- The Backend holds **what a fun weekend** (Story Book, Spanish, A2, with vocabulary, images, and recorded audio with word timings) and **A Quiet Day** (Story Book, Spanish, with no vocabulary). The library currently lists **A Quiet Day** above **what a fun weekend**.

### Step-by-Step Verification Flow
1. **Choose a deck**:
   - **Action**: Tap **Input**, then **Stories**, then **what a fun weekend**, then tap **Flashcards**.
   - **Expected Outcome**: The overview shows **Read**, **Listen**, and **Flashcards**. The chooser lists **Whole Story** with 3 cards, **Gathering at the Library** with 2 cards, **The Hidden Clue** with 2 cards, and **Unraveling the Mystery** with 3 cards.
2. **Start studying**:
   - **Action**: Tap **Whole Story**, then **Use Game Defaults**, then **Start Study**. If the scene image is blurred, tap **Show Image**.
   - **Expected Outcome**: Session Options and the summary show 3 cards. The session shows **0 / 3 cards**. The first card shows one of **libro**, **baile**, or **fin de semana**, with a Spanish sentence and a story image. Recorded word and sentence audio plays.
3. **Check the translation**:
   - **Action**: Tap the card.
   - **Expected Outcome**: The back shows the English word and the English sentence meaning of the card from step 2.
4. **Finish**:
   - **Action**: Tap **Easy** on each card.
   - **Expected Outcome**: **Session Complete!** appears after the three cards.
5. **Check a story without vocabulary**:
   - **Action**: Tap **Return to Deck**, tap the back arrow until the library is showing, then open **A Quiet Day**.
   - **Expected Outcome**: The overview has **Read** and **Listen**, and no **Flashcards** action.

### Operator Sign-Off
- [ ] **Human Verification Verified By**: `[Operator Name / Handle]`
- [ ] **Verification Date**: `YYYY-MM-DD`
- [ ] **Outcome**: Pass / Needs Revision

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Story overviews now offer **Flashcards** when the package has usable vocabulary. Choosing **Whole Story** or a chapter builds a virtual deck on the device and studies it in the existing flashcard session. The behavior is described in [`02-FLASHCARDS-REVIEW.md`](../../../architecture/02-FLASHCARDS-REVIEW.md).
  - `PublishedStoryFlashcardDeckBuilder` turns adapter vocabulary into a whole-story or chapter `CardDeck`, merging lemmas and extracting long-passage sentences.
  - `LearningCard` gained an optional source reference. Bundled deck JSON without it still decodes. `CardDeck.nativeLanguage` is set for story decks.
  - `StoryCardMediaCatalog` and `PublishedStoryFlashcardPreparer` resolve and download scene images and spoken-unit clips. `AudioManager` can play a time range and continue the card sequence.
  - `GameView` opens the story deck locked to flashcards, clamps the card goal to the deck size, hides save on story cards, and does not overwrite the last bundled deck.
- **Gates passed**: `./scripts/sync-contracts.sh` succeeded. The `LearnCITests` suite passed. The AI Self-Audit covered diff hygiene, docs, edge cases, and audio teardown. `./govern.py lint-docs` reported zero drift.
- **Test evidence**:
  - `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: 63 tests, 0 failures, including the 13 `PublishedStoryFlashcardTests`. No-vocabulary, no-audio, failed media download, and L0 deck building are covered there.
  - Simulator walkthrough on **LearnCI Story 1.1** against the local TEST Backend: overview **Flashcards**, chapter counts, Whole Story session of 3 cards, card image and recorded audio, translation, **Session Complete!**, and **A Quiet Day** with no **Flashcards**.
  - After the card-goal clamp, Session Options, the summary, and the live session all showed 3 cards.
- **Test plan vs actual**: Step 2 originally required the first card to be **libro**. Smart Queue can start on any of the three lemmas, so the step now accepts **libro**, **baile**, or **fin de semana**, and asks that setup and the session show 3 cards. Step 3 now checks the English meaning of whichever card appeared. Prerequisites name Device Hub, **Learner Tester**, the Home Screen relaunch caveat, and the two seeded titles.
- **Known gaps / deferred**:
  - Saved words, long-term scheduling, games, listing story decks in **Input → Flashcards**, and limiting cards to scenes already read are left to later Stories.
  - The review summary still labels the session grading style **Quiz** even though the default Smart Queue uses SRS grading.
  - The local Backend and simulator were left running for verification.
- **Next story guidance**: Story ab00bc-2.2 should add story-aware saving using `LearningCard.sourceReference`, and can restore the save control on story cards.
- **Reviewed revision**: [Recorded by operator verification]
