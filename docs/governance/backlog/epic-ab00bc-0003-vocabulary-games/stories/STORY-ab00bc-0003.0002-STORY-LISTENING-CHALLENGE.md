---
id: "STORY-ab00bc-0003.0002"
epic_id: "EPIC-ab00bc-0003"
title: "Story Listening Challenge"
type: "story-spec"
status: "in_review"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0003-vocabulary-games/EPIC-ab00bc-0003-VOCABULARY-GAMES.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-3.1
branch: "claude/story-ab00bc-3-2-story-listening-challenge"
target_branch: "main"
review_url: ""
---

# Story ab00bc-3.2 — Story Listening Challenge

> **Parent Epic:** [Epic ab00bc-3 — Vocabulary Games](../EPIC-ab00bc-0003-VOCABULARY-GAMES.md)  
> **Status:** 🟧 In Review<br>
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
- A signed-in test account on a local test Backend (a TEST-environment Supabase stack) holding two published stories, which the implementing agent could not create (see section 6): **TEST Story: Listening Audio**, a Spanish story with at least three `learning_manifest.cloze` entries whose text units have the `audio_cloze` capability and recorded audio (the `audio_story` contract fixture in `LearnCITests/Fixtures/Contracts/fixtures/` is such a package), and **TEST Story: Listening No Audio**, a story with no recorded audio. The exact titles must be confirmed by whoever publishes them.
- A Debug build in the simulator connected to that Backend, built with `BACKEND_ENVIRONMENTS_FILE` set to a file whose TEST entry targets that stack. The environment badge under your name should read the stack you chose.

### Step-by-Step Verification Flow
1. **Open the story games**:
   - **Action**: On the **Dashboard**, tap the **Stories** card, open **TEST Story: Listening Audio**, scroll down and tap **Games**, then tap **Whole Story**.
   - **Expected Outcome**: **Choose a Game** lists **Listening Challenge**, with the story's title under **Play Now**.
2. **Check the settings**:
   - **Action**: Select **Listening Challenge**, tap **Configure**, then **Next** on the session options.
   - **Expected Outcome**: **Number of Options** offers only 2 and 3 options (the story publishes two wrong answers per sentence). **Audio Sequence** offers **Word then Sentence** only if every sentence has word timings.
3. **Start the game**:
   - **Action**: Go back to **Choose a Game** and tap **Play Now**.
   - **Expected Outcome**: A recorded sentence plays and the text shows one blank. The speaker button replays it.
4. **Answer**:
   - **Action**: Tap a wrong word, then the correct word.
   - **Expected Outcome**: The wrong word turns red and the card shakes; the correct word is marked correct (green) and a **Continue** button appears. Tap **Continue**: the next sentence plays and its blank is shown.
5. **Check a story without audio**:
   - **Action**: Tap the close button to leave the game, tap **Done**, go back to the library, open **TEST Story: Listening No Audio**, and look for **Games**.
   - **Expected Outcome**: **Listening Challenge** is not offered (if the story has other playable games, **Games** lists them without it).

### Operator Sign-Off
- [ ] **Human Verification Verified By**: `[Operator Name / Handle]`
- [ ] **Verification Date**: `YYYY-MM-DD`
- [ ] **Outcome**: Pass / Needs Revision

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Listening Challenge for published stories. `PublishedStoryClozeDeckBuilder` builds one card per `learning_manifest.cloze` entry (entry ID as card ID) whose text unit has `audio_cloze` and a recorded clip; only the referenced token range (Unicode code points, several tokens allowed) is blanked and the published wrong answers are kept (`PreparedCloze` on `LearningCard`). `ClozeManager` uses that prepared challenge for story cards and never pads with random words; bundled decks are unchanged. `StoryGameProfile` adds the 3-exercise threshold, option counts limited to the fewest wrong answers, and **Word then Sentence** only when every card has answer timings; `AudioClozeConfigView` follows it. `PublishedStoryGameDeckBuilder`/`PublishedStoryGamesFlowView` prepare the vocabulary and listening decks together and pass the listening deck to `GameView` through the new `gameDecks`, so a story with too few words for other games can still offer Listening Challenge. `PublishedStoryFlashcardPreparer` times multi-token answers, limits a shared clip to the card's own unit, and drops the card when its audio fails. `AudioClozeGameView` gained VoiceOver labels and stops audio when it disappears. Docs: `05-VOCABULARY-GAMES.md` and `game-engine.md`.
- **Gates passed**: `./scripts/sync-contracts.sh` ran. `xcodebuild test -only-testing:LearnCITests` passes. `./govern.py lint-docs` is run at close-out. Self-audit: `git diff` reviewed, no debug output added; edge cases (story without audio, failed download, repeated word, long sentence, Unicode, multi-token) are covered by unit tests, except that a long sentence was not checked visually on screen; audio teardown is by `onDisappear` and was not heard in the simulator; architecture and standards docs reconciled.
- **Test evidence**: `xcodebuild build` (Debug, iPhone 17) succeeded. `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: 155 tests, 0 failures (16 new in `StoryListeningChallengeTests`).
- **Test plan vs actual**: Written from the code, not from a simulator run. Step 1 now goes through the **Dashboard** Stories card (the **Input** tab has no Stories entry, as found in Story ab00bc-3.1) and no longer taps **Listening Challenge** and **Play Now** in one step; step 2 (settings) is new; the answer step now includes a wrong tap and the **Continue** button, because a correct answer does not advance by itself; the no-audio step now says **Listening Challenge** is not offered even when other games are, and starts with the close button and **Done**; prerequisites name placeholder titles for stories that must still be published.
- **Known gaps / deferred**: Task 3.2.5 is not done: no local Supabase stack was seeded with the two test stories and the flow was not run in the simulator, because writing test stories needs direct database access, which was blocked in this session. The whole flow is therefore verified by unit tests and a successful build only. The sentence shown and played is the whole text unit, not one sentence of a longer paragraph. When a clip voices several text units, playback is limited to the card's own unit by word timings.
- **Reviewed revision**: [Recorded by operator verification]
