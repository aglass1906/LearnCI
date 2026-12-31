---
id: "STORY-ab00bc-0002.0001"
epic_id: "EPIC-ab00bc-0002"
title: "Story Flashcard Decks"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md"
origin_workspace_id: "ab00bc"
release: ""
depends_on:
  - STORY-ab00bc-1.1
---

# Story ab00bc-2.1 — Story Flashcard Decks

> **Parent Epic:** [Epic ab00bc-2 — Flashcards & Review](../EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to study flashcards made from a story's vocabulary so that I can review new words in the context where I met them.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the adapter, caches, overview, and reader from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md).
- [ ] **Deck builder**: Add a deck builder on top of the shared adapter that turns `learning_manifest.vocabulary` for the target language into a `CardDeck`, for the whole story or one chapter. Map the lemma to `wordTarget`, the translation to `wordNative`, and the first occurrence's text and translation to `sentenceTarget` and `sentenceNative`. Skip entries without a translation. Merge entries with the same lemma into one card. Derive the deck ID from the row ID and chapter ID, and each card ID from the vocabulary ID.
- [ ] **Source reference**: Give `LearningCard` an optional source reference holding `published_story_id` (the row ID), canonical `story_id`, `content_revision`, `language_code`, `chapter_id`, `scene_id`, `text_unit_id`, the unit's `content_hash`, and optional `token_id`, `vocabulary_id`, and `spoken_unit_id`. Bundled deck JSON without it must still decode.
- [ ] **Long passages**: When a text unit holds several sentences, use only the sentence around the occurrence if the target and translated text split into the same number of sentences and word timings cover that sentence or the unit has no audio. Otherwise keep the whole unit.
- [ ] **Card media**: Sentence audio is the occurrence's spoken-unit clip. Word audio is the time range of that token's `word_timings` inside the clip, and is absent without timings. The image is the one the adapter resolves for the scene. Register these with a shared resolver so `AudioManager.resolveAudioURL` and `DataManager.resolveURL` find them by folder and file name, and extend `AudioManager` to play a time range and continue a sequence afterward.
- [ ] **Preparation**: Download the deck's media into the story media cache before the session, showing progress and allowing cancel. A file that fails to download leaves that card without it.
- [ ] **Entry point**: Add a **Flashcards** action to the story overview when the `flashcards` capability and at least one usable card exist. It opens a chooser for **Whole Story** or one chapter, with card counts. Register the deck with `DataManager.registerVirtualDeck` and open `GameView` limited to flashcards.
- [ ] **Session behavior**: Keep the story deck selected through setup, and do not overwrite the learner's last selected bundled deck. Speak the back of the card in the package's native language. Hide the save control on story cards until [Story ab00bc-2.2](STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md) adds story-aware saving.
- [ ] **Out of scope**: Saved words, long-term scheduling, games, listing story decks in the deck browser, and limiting cards to scenes already read.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the existing flashcard setup, session, and results screens. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). New card and deck fields are optional so bundled decks keep decoding.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 2.1.1**: Add the deck builder and the optional source reference.
- [ ] **Task 2.1.2**: Add shared media resolution and time-range playback.
- [ ] **Task 2.1.3**: Add the overview action, chapter chooser, and media preparation.
- [ ] **Task 2.1.4**: Adapt `GameView` and `GameSessionViewModel` for story decks.
- [ ] **Task 2.1.5**: Add unit tests for all six fixtures, duplicate lemmas, missing translations, long passages, media resolution, and bundled deck decoding.
- [ ] **Task 2.1.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 2.1.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 2.1.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/02-FLASHCARDS-REVIEW.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [ ] **Task 2.1.9**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a story without vocabulary, a story without audio, missing media, loss of network during preparation, and an L0 story.
- [ ] **State & Resource Teardown**: Confirm leaving the session stops card audio and that starting a session stops story playback.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with vocabulary, images, and recorded audio with word timings, and one story without vocabulary. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Choose a deck**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, then tap **Flashcards**.
   - **Expected Outcome**: A chooser lists **Whole Story** and each chapter with its card count.
2. **Start studying**:
   - **Action**: Tap **Whole Story**, then **Use Game Defaults**, then **Start Study**.
   - **Expected Outcome**: A flashcard shows a word from the story with its sentence and scene image, and the recorded audio plays.
3. **Check the translation**:
   - **Action**: Tap the card.
   - **Expected Outcome**: The translation of the word and sentence appears.
4. **Finish**:
   - **Action**: Tap **Easy** on each card.
   - **Expected Outcome**: **Session Complete!** appears.
5. **Check a story without vocabulary**:
   - **Action**: Go back to the library and open the second story.
   - **Expected Outcome**: The overview has no **Flashcards** action.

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
