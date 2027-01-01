---
id: "STORY-ab00bc-0003.0003"
epic_id: "EPIC-ab00bc-0003"
title: "Word Order & Scene Ordering Games"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0003-vocabulary-games/EPIC-ab00bc-0003-VOCABULARY-GAMES.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-3.1
branch: "claude/story-ab00bc-3-3-word-order-scene-ordering-games"
target_branch: "main"
review_url: ""
---

# Story ab00bc-3.3 — Word Order & Scene Ordering Games

> **Parent Epic:** [Epic ab00bc-3 — Vocabulary Games](../EPIC-ab00bc-0003-VOCABULARY-GAMES.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to put shuffled words and scenes back in order so that I practice sentence structure and follow the plot.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the story games flow from [Story ab00bc-3.1](STORY-ab00bc-0003.0001-STORY-VOCABULARY-GAMES.md).
- [ ] **Word Order**: Use text units with the `word_order` capability and 3–12 tokens, excluding units whose tokens are all identical. Show the shuffled tokens and the translation as a hint. The learner taps tokens to build the sentence and taps a placed token to remove it. Compare by token text so repeated words are interchangeable. After a correct answer, show the original sentence and play its clip when available. Game settings: sentence audio (auto-play, tap to play, off), the translation hint (show, tap to reveal, hide) and playing the clip after the answer.
- [ ] **Scene Ordering**: Offer this when the `scene_ordering` capability exists. Each round uses 3–5 consecutive scenes of one chapter, shown with their title, image, and first line. The learner drags scenes into order or uses move controls. Skip chapters with fewer than 3 scenes. Game settings: pictures, first line, and a speaker button on each scene that plays the recording of its first line.
- [ ] **Session**: Add both as game types available only for story decks, inside the shared lifecycle with scoring, `GameFeedbackManager`, results, and `UserActivity` logging. Play up to 10 rounds. Shuffle so the starting order is never already correct.
- [ ] **Checking**: **Check** marks the result. After a wrong answer the learner can retry once, then sees the correct order.
- [ ] **Out of scope**: Ordering games for bundled decks and timed leaderboards.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Match the look of the existing games. Every drag action also has a tap or accessibility action. Support Dynamic Type and VoiceOver labels.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 3.3.1**: Add exercise generation for both games.
- [x] **Task 3.3.2**: Add the two game types and their view models.
- [x] **Task 3.3.3**: Build both game views and connect them to `ActiveSessionView`.
- [x] **Task 3.3.4**: Add unit tests for selection, shuffling, repeated tokens, languages without spaces, and scoring.
- [x] **Task 3.3.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [x] **Task 3.3.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 3.3.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/05-VOCABULARY-GAMES.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/game-engine.md`.
- [x] **Task 3.3.8**: Session handoff — record delivery evidence in Section 6.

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
- [x] **Edge Cases & Error Handling**: Verify no eligible sentences, chapters with fewer than 3 scenes, missing images, and missing translations.
- [x] **State & Resource Teardown**: Confirm timers and audio stop when leaving a game.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account (**Tess**) on the local test Backend, the `learnci-ios-10-1-test` Supabase stack (TEST environment). It already holds **TEST Story: Listening Audio** (Spanish), which has sentences with the `word_order` capability (9 in **Epilogue**, 4 in **Back Matter**), the `scene_ordering` capability, and two chapters with three scenes each (**The Hidden Clue** and **Unraveling the Mystery**). No data has to be added.
- A Debug build in the simulator **LearnCI Story 10.1** connected to that Backend. The checked-in `Config/BackendEnvironments.json` points TEST at a different stack, so build with `BACKEND_ENVIRONMENTS_FILE` set to a file whose TEST entry targets `http://127.0.0.1:58421` (this build is already installed). The environment badge under your name should read TEST.
- Sound output unmuted to hear the recordings (auto-play at the start of a Word Order round, the scene speaker buttons, and the clip after an answer). I could not hear any of them when I ran this.

### Step-by-Step Verification Flow
1. **Open the story games**:
   - **Action**: On the **Dashboard**, tap the **Stories** card, open **TEST Story: Listening Audio**, scroll down, tap **Games**, then tap **Whole Story, 7 words**. Scroll **Choose a Game**.
   - **Expected Outcome**: **Word Order** and **Scene Ordering** are listed with the other games. (Back on the story's **Games** list, **Back Matter, 4 sentences** offers only **Word Order**, because that chapter has no scenes.)
2. **Play Word Order**:
   - **Action**: Select **Word Order**, tap **Play Now**, then tap the words in the right order. Sentences come in random order, so use the hint; for example "Entonces, los cuatro amigos se sientan y reflexionan sobre su amistad." is the answer to "Then, the four friends sit and reflect on their friendship." Tap one placed word to take it back, then tap it again. Tap **Check**.
   - **Expected Outcome**: The screen shows a translation hint and shuffled words, with **Check** disabled until every word is placed. A tapped word moves up into **Your sentence** and a tapped placed word goes back down. After **Check** the sentence turns green with **Correct!**, the original sentence (with its punctuation) appears, the top-right count goes up by one, and **Continue** shows the next sentence. With the default settings a speaker button sits above the hint, and the recorded sentence plays by itself about half a second after a round appears (only for sentences that have a clip). Tap the speaker to hear it again.
3. **Get Word Order wrong**:
   - **Action**: On the next sentence, place every word in a wrong order and tap **Check**, then tap **Check** again without changing anything.
   - **Expected Outcome**: The first **Check** shows "Not quite. Rearrange the words and check again." and lets you keep editing. The second shows **The correct order** in red with the right sentence, and the count does not go up.
4. **Play Scene Ordering**:
   - **Action**: Tap the **X** at the top left, then **Return to Menu**, select **Scene Ordering**, and tap **Play Now**.
   - **Expected Outcome**: A round shows a chapter title ("Unraveling the Mystery" or "The Hidden Clue") and three scenes, each with a picture, a title, and its first line, in a shuffled order, with up and down buttons and a drag handle on each.
5. **Reorder and check**:
   - **Action**: Tap the up and down buttons on a scene, then drag a scene by its handle to a new place. Tap **Check** with the scenes out of order, then tap **Check** again.
   - **Expected Outcome**: The buttons and the drag both move the scene. The first **Check** shows "Not quite. Rearrange the scenes and check again." and the second shows **This is the correct order** with the scenes numbered 1 to 3 and **Continue**. When you arrange the scenes correctly and tap **Check**, the round is marked **Correct!** in green instead.
6. **Finish**:
   - **Action**: Tap **Continue** to reach the next round, then tap the **X**.
   - **Expected Outcome**: The results screen appears for **Scene Ordering** with the time played, and the dashboard clock at the top has gone up.
7. **Word Order settings**:
   - **Action**: Return to the game list, select **Word Order**, tap **Configure**, then **Next** on Session Options. On **Game Settings** set **Translation Hint** to **Hint** and **Sentence Audio** to **Tap to Play**, tap **Next**, and check the **Review** list, then tap **Start**. Tap the blurred hint.
   - **Expected Outcome**: **Game Settings** shows **Sentence Audio** (Auto-play, Tap to Play, Off), **Play After Answer**, and **Translation Hint** (Show, Hint, Hide). **Review** lists the chosen Audio, Translation and Play After Answer. In the game the translation is blurred with "Translation (tap to show)" until you tap it, and the sentence no longer plays by itself; the speaker button still plays it. With **Hide** the hint box is missing, and with **Off** the speaker button is missing.
8. **Scene Ordering settings**:
   - **Action**: Select **Scene Ordering**, tap **Configure**, **Next**. Turn **Show Pictures** off, tap **Next**, check **Review**, tap **Start**, and tap a scene's speaker button. Repeat with **Show First Line** and **Speaker Button on Each Scene** off.
   - **Expected Outcome**: **Game Settings** shows **Show Pictures**, **Show First Line** and **Speaker Button on Each Scene**, all on by default. **Review** shows Pictures "Hidden". In the game the scene pictures are gone, each scene has a speaker button that plays its first line (tapping another scene switches to it), and turning the options off removes the first line text or the buttons. Reordering and **Check** work as before.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2027-01-01`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Word Order and Scene Ordering for published stories, each playing its own deck like Listening Challenge. `PublishedStoryOrderingDeckBuilder` builds one Word Order card per text unit with the `word_order` capability and 3 to 12 tokens, excluding units whose tokens are all the same word (token text, or its Unicode code-point range when empty), and Scene Ordering rounds of 3 to 5 consecutive scenes per chapter when the story has `scene_ordering`, as evenly as `roundSizes` allows (chapters with fewer than 3 scenes make none). `GameConfiguration.GameType` gains `.wordOrder` and `.sceneOrdering`; `StoryGameProfile` keeps each deck to its own game; `PublishedStoryGameDeckBuilder.ownDecks` and the games flow prepare the vocabulary, listening, and both ordering decks together, and a scope is offered when any of them has content. `OrderingGameViewModels.swift` holds `OrderingRules` (never-correct shuffle by text or ID, two attempts, 10 rounds) and the two `@Observable` round models. `WordOrderGameView` (tap to place and remove, translation hint, recorded sentence at the start and after an answer when present; settings for audio, hint and play after answer) and `SceneOrderGameView` (list in edit mode: optional pictures and first line, speaker button per scene, drag handle plus move buttons and VoiceOver actions) plug into `ActiveSessionView`; `GameSessionViewModel` caps ordering sessions at 10 rounds and drops the smart queue. `OrderingConfigView` is the settings page for both games (fixed defaults on `GameConfiguration`, not tied to the preset; audio choices appear only when the story has recordings). `PublishedStoryFlashcardPreparer` downloads scene pictures and first-line recordings per round and limits a shared clip to the card's own unit. Docs: `05-VOCABULARY-GAMES.md` and `game-engine.md`. Compatibility stance: no legacy handling (pre-release); nothing persisted or migrated, no backend change, no runtime AI calls.
- **Gates passed**: `./scripts/sync-contracts.sh` ran. `xcodebuild test ... -only-testing:LearnCITests` passes. `./govern.py lint-docs` passes. Self-audit: `git diff` reviewed, no debug output or commented-out code added; edge cases are unit tested (no eligible sentences, chapters with fewer than 3 scenes, missing capability, repeated tokens, languages without spaces, missing clip) and seen in the simulator (chapter with no scenes offers only Word Order); missing scene pictures show a placeholder (covered by the builder and preparer, not seen); missing translations hide the hint; audio stops when `WordOrderGameView` disappears (not heard, as in Story ab00bc-3.2); UI pattern followed (`ios-swiftui.md`, matches the other games, every drag has a tap or accessibility action, Dynamic Type text styles, VoiceOver labels); architecture and standards docs reconciled.
- **Test evidence**: `xcodebuild build` (Debug, iPhone 17) succeeded. `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: 201 tests, 0 failures (22 new in `StoryOrderingGamesTests`, 4 of them for the settings and scene audio; the 24 in `StoryListeningChallengeTests` ran for the first time, see Known gaps). Simulator run on the `learnci-ios-10-1-test` stack as Tess: **Word Order** listed for the whole story and for Epilogue and Back Matter; a full correct round (green, original sentence, **Continue**); a wrong round with the retry message and then the correct order in red; **Game Settings** for both games (toggling Pictures off showed "Hidden" in **Review** and removed the pictures; Word Order **Hint** blurred the translation until tapped; speaker buttons present and tapping one did not crash); **Scene Ordering** played with three scenes, up and down buttons, and a drag of the handle; wrong checks gave the retry message and then the numbered correct order; **Continue** reached the next round (three rounds exist); the X ended the session on the results screen and the time was logged. Not observed: hearing any recording (auto-play, clip after answer, scene speaker), a correctly ordered Scene Ordering round (covered by unit tests), VoiceOver, and Dynamic Type at large sizes.
- **Test plan vs actual**: Step 1 now goes through the **Dashboard** Stories card (the **Input** tab has no Stories entry), opens the story before **Games**, and names the whole-story list entry; it also notes that **Back Matter** offers only Word Order. The original Step 2 is split into Step 2 (play and correct) and Step 3 (wrong answer), because Word Order shows the original sentence and count change only after **Check**, and a wrong Word Order round needs two **Check** taps. The original Step 3 is now Step 4 and starts with the **X**, then **Return to Menu**, since the stop control is an X. The original Step 4 is now Step 5 and also covers the move buttons and the drag, and Step 6 (results) is new. Step 2 now says sentences come in random order and shows the hint for the example answer. Steps 7 and 8 are new and step 2 mentions the auto-played sentence, because the games now have their own settings pages with audio (Word Order: auto-play sentence audio, translation hint modes, play after answer; Scene Ordering: pictures, first line, per-scene speaker button); they were added at your request after the first review. Prerequisites now also ask for sound on, and name the existing test story and its chapters instead of asking for a new one, because it already has word-order sentences, the scene-ordering capability, and two chapters with three scenes.
- **Known gaps / deferred**: The session goal is limited by the story's vocabulary deck when the settings open (the test story shows 0/7 for Word Order and 0/3 for Scene Ordering), not by the ordering deck; this is how Listening Challenge already behaved and is not changed here. `StoryListeningChallengeTests.swift` from Story ab00bc-3.2 was never part of the Xcode test target, so its tests did not run; it also did not compile (`TextUnitKind.narration`). It is now in the target and fixed, and one of its assertions changed because the ordering games keep a story without recorded audio playable. Scene pictures are decorative, so a round is not dropped when its pictures fail to download. Scene Ordering has no per-chapter setting. The Review screen still says "Smart Queue" although ordering sessions always use random order. Auto-play cannot be tested by ear here, and Scene Ordering does not narrate the whole round after **Check** (an idea for a follow-up).

- **Reviewed revision**: `f350b008ebb525a143dce6725257063ace3ca609`

### Integration Evidence
- Reviewed revision: `f350b008ebb525a143dce6725257063ace3ca609`
- Integration mode: `ancestry`
- Integration commit: `8f76ff3464dc0eabaf2aade878cd79110cea4d0a` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests` — passed: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Auth State Change Event: initialSession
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

Test session results, code coverage, and logs:
	/Users/alanglass/Library/Developer/Xcode/DerivedData/LearnCI-dceacmkqefbrgmehpkkcncafbnlj/Logs/Test/Test-LearnCI-2027.01.01_10-42-43--0500.xcresult

** TEST SUCCEEDED **

Testing started
- Merge authorization: Alan Glass
