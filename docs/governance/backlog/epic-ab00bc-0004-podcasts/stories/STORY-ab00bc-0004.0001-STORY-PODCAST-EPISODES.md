---
id: "STORY-ab00bc-0004.0001"
epic_id: "EPIC-ab00bc-0004"
title: "Story Podcast Episodes"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0004-podcasts/EPIC-ab00bc-0004-PODCASTS.md"
origin_workspace_id: "ab00bc"
release: ""
depends_on:
  - STORY-ab00bc-1.1
branch: "claude/story-ab00bc-4-1-story-podcast-episodes"
target_branch: "main"
review_url: ""
---

# Story ab00bc-4.1 — Story Podcast Episodes

> **Parent Epic:** [Epic ab00bc-4 — Podcasts](../EPIC-ab00bc-0004-PODCASTS.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to listen to a story as a list of podcast episodes so that I can pick a chapter and listen without reading.

---

## 2. Scope & Technical Requirements
- [x] **Dependency**: Builds on the adapter, caches, overview, and reader from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md).
- [x] **Episodes**: Extend the shared adapter to expose `podcast.episodes` that have audio. Order them by where their text appears in `layout.spine`, because Studio writes back-matter episodes before the chapters. Map each audio asset to its intro, chapter, or scene track, or else its spoken-unit clip, so highlighting data is kept. When several tracks share an asset, prefer the one in the episode's chapter.
- [x] **Entry point**: Add an **Episodes** action to the story overview when the `podcast` capability and at least one playable episode exist. It lists each episode's title, kind, and duration.
- [x] **Playback**: Play episodes through the story playback controller from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md). Treat an episode made of several files as one timeline for position, duration, and seeking. Advance to the next episode automatically. Provide play, pause, 15-second skip, previous and next episode, and playback speed.
- [x] **Player**: Host playback in `UnifiedPlayerView`, mapping episodes onto one continuous timeline so its chapter list works. Leave unsupported actions such as the sleep timer and CarPlay hidden.
- [x] **Transcript**: The **Transcript** control shows the episode's text with the active line highlighted and optional translations.
- [x] **Background**: Keep playing in the background with the episode title, story title, and artwork on the lock screen. If [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md) kept the mini player for stories, it reopens this player.
- [x] **Out of scope**: Saved listening position, downloads, listing in **Input → Podcasts** ([Story ab00bc-4.2](STORY-ab00bc-0004.0002-STORY-AUDIO-IN-PODCASTS.md)), and CarPlay.
- [x] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the shared player components in `Views/Components/Player/`. Support Dynamic Type and VoiceOver labels.
- [x] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 4.1.1**: Expose ordered, playable episodes through the adapter.
- [x] **Task 4.1.2**: Add episode timelines and continuous playback to the story controller.
- [x] **Task 4.1.3**: Build the episode list, player, and transcript.
- [x] **Task 4.1.4**: Add unit tests for ordering, multi-file seeking, shared assets, and episodes without audio.
- [x] **Task 4.1.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [x] **Task 4.1.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 4.1.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/04-PODCASTS.md`, creating it and its `README.md` row if it does not exist.
- [x] **Task 4.1.8**: Session handoff — record delivery evidence in Section 6.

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
- [x] **Edge Cases & Error Handling**: Verify a story without audio, a failed audio file, seeking across files, the end of the last episode, and an interruption.
- [x] **State & Resource Teardown**: Confirm starting an episode stops podcast audio and that observers are released.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- The **LearnCI Story 1.1** simulator is open in Device Hub, running a Debug build signed in as **Learner Tester** and connected to the local test Backend (`http://127.0.0.1:57321`, badge **TEST**). The implementing agent leaves both running. Keep the app running during the walkthrough, because relaunching it from its icon may connect to production.
- The Backend holds **what a fun weekend** (public, 13 episodes with recorded audio in several chapters) and **Le Marché** (private to the test learner, no audio). It also holds **A Quiet Day** (a second story with audio) and **Broken Package**, which this walkthrough does not use.

### Step-by-Step Verification Flow
1. **Open episodes**:
   - **Action**: Tap **Input**, then **Stories**, then **what a fun weekend**, then tap **Episodes** (below **Listen**).
   - **Expected Outcome**: A list of 13 episodes appears with title, kind, and duration. It starts with the reading matter **About This Book**, **Meet the Characters**, and **Setting & Background**, then **Prologue**, **La reunión**, **Gathering at the Library**, and the remaining chapters in story order, then **Epilogue**, and ends with **Cultural Notes** and **Glossary**.
2. **Play an episode**:
   - **Action**: Tap **Gathering at the Library** (the first chapter episode, 01:30).
   - **Expected Outcome**: The dark player opens with the story cover, the title, **Episode 6 of 13 · Gathering at the Library**, a scrubber for all episodes, and **Pause**. Recorded Spanish audio plays. There is no sleep timer or CarPlay button. The speed button reads **1x**; tapping it offers **0.75x** to **1.5x**.
3. **Follow along**:
   - **Action**: Tap **Transcript** (the quote icon at the bottom right of the player).
   - **Expected Outcome**: A sheet titled **Gathering at the Library** shows the episode's Spanish text with the active line highlighted in a pink box. Tapping **Show Translations** (top right) adds the English below the lines.
4. **Change episodes**:
   - **Action**: Tap **Done**, tap the next-episode control (right of **Forward 15 seconds**), then go to the Home Screen with the Device Hub Home control, wait about ten seconds, and tap the **LearnCI** icon.
   - **Expected Outcome**: The title changes to **Descubrimiento de pistas** (**Episode 7 of 13**) and plays. Audio continues on the Home Screen: on return the position has moved on, and when that short episode ends, **The Hidden Clue** starts by itself.
5. **Reopen from the mini player**:
   - **Action**: Tap the back arrow at the top left, then tap the **what a fun weekend** bar above the tab bar.
   - **Expected Outcome**: The episode list shows a speaker icon beside the playing episode and the mini player shows the story title, the episode title, and **Pause**. Tapping the bar opens the same episode player in a sheet. Tap **Done**, then the **X** in the mini player to stop.
6. **Check a story without audio**:
   - **Action**: Tap the back arrow twice to return to the library and open **Le Marché**.
   - **Expected Outcome**: The overview shows **Read** and **Flashcards** only, with no **Episodes** action.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Stories with the `podcast` capability and playable episodes show an **Episodes** action on the overview. `PublishedStoryEpisodePlan` (adapter `episodes`, `hasPlayableEpisodes`) orders episodes by `layout.spine`, maps each audio asset to its intro, chapter, or scene track (preferring the episode's chapter) or else its spoken-unit clip, and drops episodes without audio. `PublishedStoryPlayer` gained an `episodes` mode and playback speed; each episode is one section, so several files seek as one timeline and advance automatically. `PublishedStoryEpisodeListView`, `PublishedStoryEpisodePlayerView` (hosted in `UnifiedPlayerView` with one continuous timeline), and `PublishedStoryEpisodeTranscriptView` are in `Views/PublishedStory/PublishedStoryEpisodeViews.swift`. The mini player reopens the episode player. `PlaybackState.itemNoun` lets the shared player say "Episode" instead of "Chapter". Behavior is recorded in [`04-PODCASTS.md`](../../../architecture/04-PODCASTS.md).
- **Gates passed**: `./scripts/sync-contracts.sh` succeeded. The unit suite passed (92 tests, 0 failures), including 8 new episode tests. `./govern.py lint-docs` is clean. Self-audit: the diff was reviewed file by file (only the new episode files, the player components, the overview, the mini player sheet, the Xcode project entry for the new test file, and docs); no new prints or commented-out code. Edge cases covered by tests or the simulator: a story without audio, a failed audio file, seeking across files, the end of the last episode, and audio focus. Teardown: switching mode or story stops playback and `stop()` releases audio focus and the tick and load tasks.
- **Test evidence**: `./scripts/sync-contracts.sh`; `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests` (TEST SUCCEEDED, 92 tests); `xcodebuild build -configuration Debug` for the **LearnCI Story 1.1** simulator. Simulator walkthrough against the existing local Supabase stack (`learnci-ios-1-1`, port 57321) seeded by Story ab00bc-1.1, which already holds **what a fun weekend** with 13 episodes (reading-matter episodes written first) and the audio-less **Le Marché**: episode list in reading order, playing a chapter, the transcript with translations, next episode, background audio, automatic advance to the following episode, the mini player and its reopened player, and no **Episodes** action on **Le Marché**. Interruption handling reuses the existing `AudioManager` path covered by `testPlayerControlsAndExclusiveAudioFocus`; it was not triggered by hand.
- **Test plan vs actual**: Prerequisites now name the simulator, the **Learner Tester** account, the stack, and the exact titles. Step 1 names the three front-matter episodes first and **Cultural Notes** and **Glossary** last, so reading order is visible. Step 2 names **Gathering at the Library** as the first chapter episode and what the player shows. Step 3 says where **Transcript** is and what the highlight looks like. Step 4 adds **Done**, the Device Hub Home control, and the automatic advance. Step 5 (mini player) is new; the former step 5 is now step 6 and names **Le Marché**. Operator-review pass: section 5 was re-read against commit 37f1b2a, the observed simulator behavior and the running environment; no further changes.
- **Known gaps / deferred**: Saved listening position, downloads, listing under **Input → Podcasts** (Story ab00bc-4.2), and CarPlay remain out of scope. The transcript highlights whole lines, not individual words. Speed is not saved between sessions.

- **Reviewed revision**: `bb69a9807245000f609df3a4303a3fad8f9d5676`

### Integration Evidence
- Reviewed revision: `bb69a9807245000f609df3a4303a3fad8f9d5676`
- Integration mode: `ancestry`
- Integration commit: `3c09c3956eba66991f585d2caadfcd67abf4b0ef` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `./scripts/sync-contracts.sh && xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests && ./govern.py lint-docs` — passed: Syncing contracts to /private/var/folders/dm/3pd3sk9x255_mpjk1l3d9g4w0000gn/T/governance-closeout-7y2vab62/integrated/LearnCITests/Fixtures/Contracts...
Warning: Local LearnCI_Contracts not found. Pull from remote repository if in CI.
✅ Contracts synchronized successfully.
- Merge authorization: Alan Glass
