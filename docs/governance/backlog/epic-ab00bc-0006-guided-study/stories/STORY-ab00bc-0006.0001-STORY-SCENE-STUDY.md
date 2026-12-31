---
id: "STORY-ab00bc-0006.0001"
epic_id: "EPIC-ab00bc-0006"
title: "Story Scene Study"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0006-guided-study/EPIC-ab00bc-0006-GUIDED-STUDY.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-1.1
---

# Story ab00bc-6.1 — Story Scene Study

> **Parent Epic:** [Epic ab00bc-6 — Guided Study](../EPIC-ab00bc-0006-GUIDED-STUDY.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to study a published story scene by scene, reading it and looping its audio, so that I can work through the story as focused input.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the adapter, caches, overview, reader, and story player from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md). Every book type uses this shared scene path, including Story Books.
- [ ] **Chunks**: Build an ordered list of study chunks from adapter pages whose kind is `prologue`, `scene`, or `epilogue` and that have at least one text unit. Skip front matter, chapter intros, and back matter. Identify each chunk by the published row ID and opaque `scene_id`.
- [ ] **Entry points**: Add **Study** to the story overview. After a story is in Study Mode, that action becomes **Resume**. Show a progress line such as **Studying · Scene N of M**, with **Remove**. List active story study rows under **Learn → Studying** and on the Dashboard **Studying** card, mixed with videos and podcasts by last-studied time. Opening a story row resumes that story's study session.
- [ ] **Session shell**: Hide the tab bar. Show the story title, the current scene, a scene picker, and a stage rail. **Save & Exit** keeps Study Mode active. Completing a scene offers **Next Scene** or wrap-up for the day. Completing the last scene can finish the story and leave Study Mode.
- [ ] **Read**: Show the scene image, optional translations, and the scene's text units in reading order. When the scene has audio, play it with unit and word highlighting from the story player. Track elapsed reading time toward a 5-minute target. **Continue** is always available, with a confirmation before leaving the stage.
- [ ] **Listen**: Offer this stage only when the scene has recorded audio. Loop the scene track, or else ordered unit clips, four times. Hide the transcript by default and offer **Show Text**. **Continue** is always available. Stories or scenes without audio skip from **Read** to the next scene.
- [ ] **Progress**: Store study state locally in SwiftData, outside the package. Keep one active row per learner and published row ID, plus per-scene stage progress. Key durable references by opaque scene and text-unit IDs and by `content_revision`. Resume at the saved scene and stage. Removing a story from Study Mode clears its scene progress and keeps saved words. Discard progress for an unpublished story when it is opened.
- [ ] **Revisions**: When `content_revision` or `updated_at` changes, keep progress for scene IDs that still exist. If the current scene is gone, resume at the next remaining scene, or finish the story if none remain.
- [ ] **Activity**: Completing **Read** or **Listen** logs `UserActivity` with the matching type, at least one minute, and a comment naming the story and scene.
- [ ] **Out of scope**: Look Up and Shadow ([Story ab00bc-6.2](STORY-ab00bc-0006.0002-STORY-SCENE-LOOKUP-SHADOW.md)), word lookup and saving in the reader ([Story ab00bc-2.2](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md)), quizzes, flashcards, games, grammar review, dialogue practice, saved reading position, and syncing study state across devices.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse `PublishedStoryPlayer`, published-story images, and the overview action layout. Use a stage rail, a bottom primary action, and the existing Studying row style. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). Legacy story study state was already discarded in Story 1.1. Do not restore those rows.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Only one audio source plays at a time. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 6.1.1**: Add local story study state, per-scene progress, and the story study store.
- [ ] **Task 6.1.2**: Build study chunks from the adapter and the session coordinator for Read and Listen.
- [ ] **Task 6.1.3**: Build the session shell, Read stage, Listen stage, scene picker, and wrap-up.
- [ ] **Task 6.1.4**: Add Study, Resume, and Remove to the overview, and list stories under Studying and on the Dashboard.
- [ ] **Task 6.1.5**: Add unit tests for chunk selection, skip-Listen without audio, resume, revision handling, unpublished stories, and unchanged YouTube and podcast Studying rows.
- [ ] **Task 6.1.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 6.1.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 6.1.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/03-GUIDED-STUDY.md`, creating it and its `README.md` row if it does not exist, and update `docs/governance/architecture/01-PUBLISHED-STORIES.md`.
- [ ] **Task 6.1.9**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a story without audio, a missing scene image, a missing translation, leaving a session partway through, and opening a story that was unpublished after study started.
- [ ] **State & Resource Teardown**: Confirm leaving study stops story audio and does not interrupt an unrelated podcast or video.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one Story Book that has recorded audio in at least two scenes, and a second story with no recorded audio. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Start studying**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, and tap **Study**.
   - **Expected Outcome**: The overview shows **Study** beside **Read** and **Listen**. Study opens on the first scene at **Read**, with the story title, **Scene 1 of N**, and the stage rail.
2. **Read a scene**:
   - **Action**: Read the scene, turn on translations if the control is shown, then tap **Continue** and confirm.
   - **Expected Outcome**: The scene text is visible. Translations appear when shown. The session moves to **Listen**.
3. **Loop the scene audio**:
   - **Action**: Play the audio, tap **Show Text**, then tap **Continue** and confirm.
   - **Expected Outcome**: Recorded audio plays. **Show Text** reveals the scene transcript. The session offers **Next Scene** or wrap-up.
4. **Resume later**:
   - **Action**: Tap **Save & Exit**, go to **Learn**, tap **Studying**, and open the story row.
   - **Expected Outcome**: The story appears in **Studying**. Opening it returns to the saved scene.
5. **Check a story without audio**:
   - **Action**: Go back to the library, open the second story, tap **Study**, finish **Read**, and tap **Continue**.
   - **Expected Outcome**: There is no **Listen** stage. The session offers the next scene or wrap-up.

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
