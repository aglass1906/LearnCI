---
id: "STORY-ab00bc-0003.0002"
epic_id: "EPIC-ab00bc-0003"
title: "Story Listening Challenge"
type: "story-spec"
status: "completed"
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
> **Status:** ✅ Completed  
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
- A signed-in test account (**Tess**) on the local test Backend, the `learnci-ios-10-1-test` Supabase stack (TEST environment), which holds **TEST Story: Listening Audio** (Spanish, recorded audio, six cloze exercises, one of them a two-word answer) and **TEST Story: Listening No Audio** (the same story with no recorded audio). Both exist only in that stack's database; they were derived from **TEST Story: Games Seven Words** and are not in a seed file, so a database reset removes them.
- A Debug build in the simulator **LearnCI Story 10.1** connected to that Backend. The checked-in `Config/BackendEnvironments.json` points TEST at a different stack, so build with `BACKEND_ENVIRONMENTS_FILE` set to a file whose TEST entry targets `http://127.0.0.1:58421` (this build is already installed). The environment badge under your name should read TEST.
- The Mac's sound output unmuted, with the simulator window in front, so you can hear the recorded audio (I could not hear it when I ran this).

### Step-by-Step Verification Flow
1. **Open the story games**:
   - **Action**: On the **Dashboard**, tap the **Stories** card, open **TEST Story: Listening Audio**, scroll down and tap **Games**, then tap **Whole Story, 7 words**.
   - **Expected Outcome**: **Choose a Game** lists **Listening Challenge** among the other games, with the story's title under **Play Now**.
2. **Check the settings**:
   - **Action**: Select **Listening Challenge**, tap **Configure**, then **Next** on **Session Options**.
   - **Expected Outcome**: **Session Options** shows "Max 6 cards available". **Game Settings** offers only **2 Options** and **3 Options** (the story publishes two wrong answers per sentence) and offers **Word then Sentence** because every sentence has word timings.
3. **Start the game**:
   - **Action**: Tap **Use Defaults**, then **Start** on **Review**.
   - **Expected Outcome**: A recorded sentence plays (the word, then the sentence) and the text shows one blank, with three answer buttons. The speaker button replays the audio. Listen for the recorded word followed by the recorded sentence; if nothing is audible, check the Mac's volume before treating it as a failure.
4. **Answer**:
   - **Action**: Tap a wrong word, then the correct word.
   - **Expected Outcome**: The correct word turns green and a **Continue** button appears. Tap **Continue**: the next sentence plays and shows its own blank. (Tap the close button at the top left to stop: the results screen appears and the time is logged.)
5. **Check a story without audio**:
   - **Action**: On the results screen tap **Return to Menu**, then **Done** twice to reach the story, tap **Stories** to go back to the library, open **TEST Story: Listening No Audio**, scroll down, tap **Games**, then **Whole Story, 7 words**.
   - **Expected Outcome**: **Choose a Game** lists the other games but not **Listening Challenge**, and the overview has no **Listen** or **Episodes**.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2027-01-01`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Listening Challenge for published stories. `PublishedStoryClozeDeckBuilder` builds one card per `learning_manifest.cloze` entry (entry ID as card ID) whose text unit has `audio_cloze` and a recorded clip; only the referenced token range (Unicode code points, several tokens allowed) is blanked and the published wrong answers are kept (`PreparedCloze` on `LearningCard`). `ClozeManager` uses that prepared challenge for story cards and never pads with random words; bundled decks are unchanged. `StoryGameProfile` adds the 3-exercise threshold, option counts limited to the fewest wrong answers, and **Word then Sentence** only when every card has answer timings; `AudioClozeConfigView` follows it. `PublishedStoryGameDeckBuilder`/`PublishedStoryGamesFlowView` prepare the vocabulary and listening decks together and pass the listening deck to `GameView` through the new `gameDecks`, so a story with too few words for other games can still offer Listening Challenge. `PublishedStoryFlashcardPreparer` times multi-token answers, limits a shared clip to the card's own unit, and drops the card when its audio fails. `AudioClozeGameView` gained VoiceOver labels and stops audio when it disappears. Docs: `05-VOCABULARY-GAMES.md` and `game-engine.md`.
- **Gates passed**: `./scripts/sync-contracts.sh` ran. `xcodebuild test -only-testing:LearnCITests` passes. `./govern.py lint-docs` passes. Self-audit: `git diff` reviewed, no debug output added; edge cases are covered by unit tests (repeated word, multi-token, Unicode, failed download, missing audio) and in the simulator (story without audio, long sentence); audio teardown is by `onDisappear` and was not heard in the simulator; architecture and standards docs reconciled.
- **Test evidence**: `xcodebuild build` (Debug, iPhone 17) succeeded. `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: 155 tests, 0 failures (16 new in `StoryListeningChallengeTests`). Simulator run on the `learnci-ios-10-1-test` stack (signed in as Tess): **Listening Audio** lists **Listening Challenge**, offers 2 and 3 options and **Word then Sentence**, plays six cards from the cloze deck ("Max 6 cards available" while the story has 7 words), shows a long sentence with one blank and three published options, marks the correct answer green with **Continue** to the next sentence, ends on the results screen with the time logged; **Listening No Audio** does not list it. Not observed: the red and shake on a wrong tap, hearing the audio (the simulator panel showed no sound), and a replay after a correct answer.
- **Test plan vs actual**: Step 1 now goes through the **Dashboard** Stories card (the **Input** tab has no Stories entry) and taps **Whole Story, 7 words**, because the first story in the library is the no-audio one. Step 2 (settings) is new. Steps 3 and 4 are split: **Use Defaults** and **Start** begin the game, and a correct answer does not advance by itself, so **Continue** is tapped. Step 5 now ends with the other games listed without **Listening Challenge** and no **Listen** or **Episodes**, and the route back is **Return to Menu**, **Done** twice, then **Stories**. Prerequisites name the two stories, the stack and the build. The close button at the top left stops a game, unlike in Story ab00bc-3.1. Operator review (2026-01-01): the steps still match the shipped behavior and the test stories are still in the stack; Step 3 now says what to listen for and the prerequisites add unmuted sound, because the audio was never heard during my run.
- **Known gaps / deferred**: The two test stories are derived from **TEST Story: Games Seven Words** with cloze entries generated by a script and are not in a seed file; their wrong answers are arbitrary words from the story, so a few sentences look odd. All six cloze units sit in the story's front matter, so the chapter list also shows a **Front Matter** entry. The sentence shown and played is the whole text unit, not one sentence of a longer paragraph. When a clip voices several text units, playback is limited to the card's own unit by word timings.

- **Reviewed revision**: `52c8bad6356c5bdeaf1422532a7d6d50f5808053`

### Integration Evidence
- Reviewed revision: `52c8bad6356c5bdeaf1422532a7d6d50f5808053`
- Integration mode: `ancestry`
- Integration commit: `ddb75b8329e7794a5aaaec448dc0523f6e7eed86` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests -quiet` — passed: s://docs.swift.org/compiler/documentation/diagnostics/actor-isolated-call>
/var/folders/dm/3pd3sk9x255_mpjk1l3d9g4w0000gn/T/governance-closeout-8u1qfwom/integrated/LearnCI/Views/Components/FavoriteButton.swift:40:13: warning: initialization of immutable value 'userID' was never used; consider replacing with assignment to '_' or removing it [#NoUsage]
38 |         
39 |         // Setup query to watch specific item
40 |         let userID = BackendStorage.currentDefaults.string(forKey: "userID") ?? "" // Fallback or need auth injection
   |             `- warning: initialization of immutable value 'userID' was never used; consider replacing with assignment to '_' or removing it [#NoUsage]
41 |         _favorites = Query(filter: #Predicate<Favorite> {
42 |             $0.consumptionUrl == consumptionUrl // && $0.userID == userID (predicate limitation, handled in logic)

[#NoUsage]: <https://docs.swift.org/compiler/documentation/diagnostics/no-usage>
note: Run script build phase 'Bundle Backend Environments' will be run during every build because the option to run the script phase "Based on dependency analysis" is unchecked. (in target 'LearnCI' from project 'LearnCI')
Testing started
- Merge authorization: Alan Glass
