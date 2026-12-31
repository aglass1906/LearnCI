---
id: "STORY-ab00bc-0004.0001"
epic_id: "EPIC-ab00bc-0004"
title: "Story Podcast Episodes"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0004-podcasts/EPIC-ab00bc-0004-PODCASTS.md"
origin_workspace_id: "ab00bc"
release: ""
depends_on:
  - STORY-ab00bc-1.1
---

# Story ab00bc-4.1 — Story Podcast Episodes

> **Parent Epic:** [Epic ab00bc-4 — Podcasts](../EPIC-ab00bc-0004-PODCASTS.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to listen to a story as a list of podcast episodes so that I can pick a chapter and listen without reading.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the adapter, caches, overview, and reader from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md).
- [ ] **Episodes**: Extend the shared adapter to expose `podcast.episodes` that have audio. Order them by where their text appears in `layout.spine`, because Studio writes back-matter episodes before the chapters. Map each audio asset to its intro, chapter, or scene track, or else its spoken-unit clip, so highlighting data is kept. When several tracks share an asset, prefer the one in the episode's chapter.
- [ ] **Entry point**: Add an **Episodes** action to the story overview when the `podcast` capability and at least one playable episode exist. It lists each episode's title, kind, and duration.
- [ ] **Playback**: Play episodes through the story playback controller from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md). Treat an episode made of several files as one timeline for position, duration, and seeking. Advance to the next episode automatically. Provide play, pause, 15-second skip, previous and next episode, and playback speed.
- [ ] **Player**: Host playback in `UnifiedPlayerView`, mapping episodes onto one continuous timeline so its chapter list works. Leave unsupported actions such as the sleep timer and CarPlay hidden.
- [ ] **Transcript**: The **Transcript** control shows the episode's text with the active line highlighted and optional translations.
- [ ] **Background**: Keep playing in the background with the episode title, story title, and artwork on the lock screen. If [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md) kept the mini player for stories, it reopens this player.
- [ ] **Out of scope**: Saved listening position, downloads, listing in **Input → Podcasts** ([Story ab00bc-4.2](STORY-ab00bc-0004.0002-STORY-AUDIO-IN-PODCASTS.md)), and CarPlay.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the shared player components in `Views/Components/Player/`. Support Dynamic Type and VoiceOver labels.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 4.1.1**: Expose ordered, playable episodes through the adapter.
- [ ] **Task 4.1.2**: Add episode timelines and continuous playback to the story controller.
- [ ] **Task 4.1.3**: Build the episode list, player, and transcript.
- [ ] **Task 4.1.4**: Add unit tests for ordering, multi-file seeking, shared assets, and episodes without audio.
- [ ] **Task 4.1.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 4.1.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 4.1.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/04-PODCASTS.md`, creating it and its `README.md` row if it does not exist.
- [ ] **Task 4.1.8**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a story without audio, a failed audio file, seeking across files, the end of the last episode, and an interruption.
- [ ] **State & Resource Teardown**: Confirm starting an episode stops podcast audio and that observers are released.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with recorded audio in several chapters and one story without audio. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Open episodes**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, then tap **Episodes**.
   - **Expected Outcome**: Episodes appear in reading order with durations.
2. **Play an episode**:
   - **Action**: Tap the first chapter episode.
   - **Expected Outcome**: The player opens and recorded audio plays.
3. **Follow along**:
   - **Action**: Tap **Transcript**.
   - **Expected Outcome**: The episode text appears with the active line highlighted.
4. **Change episodes**:
   - **Action**: Close the transcript, tap the next-episode control, then go to the Home Screen.
   - **Expected Outcome**: The next episode plays and continues in the background.
5. **Check a story without audio**:
   - **Action**: Return to the library and open the second story.
   - **Expected Outcome**: The overview has no **Episodes** action.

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
