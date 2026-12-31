---
id: "STORY-ab00bc-0006.0001"
epic_id: "EPIC-ab00bc-0006"
title: "Story Scene Study"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0006-guided-study/EPIC-ab00bc-0006-GUIDED-STUDY.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-1.1
branch: "claude/story-ab00bc-6-1-story-scene-study"
target_branch: "main"
review_url: ""
---

# Story ab00bc-6.1 — Story Scene Study

> **Parent Epic:** [Epic ab00bc-6 — Guided Study](../EPIC-ab00bc-0006-GUIDED-STUDY.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to study a published story scene by scene, reading it and looping its audio, so that I can work through the story as focused input.

---

## 2. Scope & Technical Requirements
- [x] **Dependency**: Builds on the adapter, caches, overview, reader, and story player from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md). Every book type uses this shared scene path, including Story Books.
- [x] **Chunks**: Build an ordered list of study chunks from adapter pages whose kind is `prologue`, `scene`, or `epilogue` and that have at least one text unit. Skip front matter, chapter intros, and back matter. Identify each chunk by the published row ID and opaque `scene_id`.
- [x] **Entry points**: Add **Study** to the story overview. After a story is in Study Mode, that action becomes **Resume**. Show a progress line such as **Studying · Scene N of M**, with **Remove**. List active story study rows under **Learn → Studying** and on the Dashboard **Studying** card, mixed with videos and podcasts by last-studied time. Opening a story row resumes that story's study session.
- [x] **Session shell**: Hide the tab bar. Show the story title, the current scene, a scene picker, and a stage rail. **Save & Exit** keeps Study Mode active. Completing a scene offers **Next Scene** or wrap-up for the day. Completing the last scene can finish the story and leave Study Mode.
- [x] **Read**: Show the scene image, optional translations, and the scene's text units in reading order. When the scene has audio, play it with unit and word highlighting from the story player. Track elapsed reading time toward a 5-minute target. **Continue** is always available, with a confirmation before leaving the stage.
- [x] **Listen**: Offer this stage only when the scene has recorded audio. Loop the scene track, or else ordered unit clips, four times. Hide the transcript by default and offer **Show Text**. **Continue** is always available. Stories or scenes without audio skip from **Read** to the next scene.
- [x] **Progress**: Store study state locally in SwiftData, outside the package. Keep one active row per learner and published row ID, plus per-scene stage progress. Key durable references by opaque scene and text-unit IDs and by `content_revision`. Resume at the saved scene and stage. Removing a story from Study Mode clears its scene progress and keeps saved words. Discard progress for an unpublished story when it is opened.
- [x] **Revisions**: When `content_revision` or `updated_at` changes, keep progress for scene IDs that still exist. If the current scene is gone, resume at the next remaining scene, or finish the story if none remain.
- [x] **Activity**: Completing **Read** or **Listen** logs `UserActivity` with the matching type, at least one minute, and a comment naming the story and scene.
- [x] **Out of scope**: Look Up and Shadow ([Story ab00bc-6.2](STORY-ab00bc-0006.0002-STORY-SCENE-LOOKUP-SHADOW.md)), word lookup and saving in the reader ([Story ab00bc-2.2](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md)), quizzes, flashcards, games, grammar review, dialogue practice, saved reading position, and syncing study state across devices.
- [x] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse `PublishedStoryPlayer`, published-story images, and the overview action layout. Use a stage rail, a bottom primary action, and the existing Studying row style. Support Dynamic Type and VoiceOver labels.
- [x] **Compatibility stance**: follows project phase (`pre-release`). Legacy story study state was already discarded in Story 1.1. Do not restore those rows.
- [x] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Only one audio source plays at a time. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 6.1.1**: Add local story study state, per-scene progress, and the story study store.
- [x] **Task 6.1.2**: Build study chunks from the adapter and the session coordinator for Read and Listen.
- [x] **Task 6.1.3**: Build the session shell, Read stage, Listen stage, scene picker, and wrap-up.
- [x] **Task 6.1.4**: Add Study, Resume, and Remove to the overview, and list stories under Studying and on the Dashboard.
- [x] **Task 6.1.5**: Add unit tests for chunk selection, skip-Listen without audio, resume, revision handling, unpublished stories, and unchanged YouTube and podcast Studying rows.
- [x] **Task 6.1.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [x] **Task 6.1.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 6.1.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/03-GUIDED-STUDY.md`, creating it and its `README.md` row if it does not exist, and update `docs/governance/architecture/01-PUBLISHED-STORIES.md`.
- [x] **Task 6.1.9**: Session handoff — record delivery evidence in Section 6.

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
- [x] **Edge Cases & Error Handling**: Verify a story without audio, a missing scene image, a missing translation, leaving a session partway through, and opening a story that was unpublished after study started.
- [x] **State & Resource Teardown**: Confirm leaving study stops story audio and does not interrupt an unrelated podcast or video.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- The **LearnCI Story 1.1** simulator is open in Device Hub, running a Debug build of this branch signed in as **Learner Tester** and connected to the local test Backend (`http://127.0.0.1:57321`, badge **TEST**). The implementing agent leaves both running. Keep the app running during the walkthrough, because relaunching it from its icon may connect to production.
- The Backend holds **what a fun weekend** (Story Book, recorded audio, 11 scenes) and the audio-less **Le Marché** (Dialog Story, 6 scenes). Neither is in Study Mode when you start.

### Step-by-Step Verification Flow
1. **Start studying**:
   - **Action**: On **Dashboard**, tap the **Stories** card, tap **what a fun weekend**, and tap **Study**.
   - **Expected Outcome**: The overview shows **Study** beside **Read**, **Listen**, and **Episodes**. Study opens on the **Prologue** at **Read**, with the story title, **Scene 1 of 11**, a **Read | Listen** stage rail, and no tab bar.
2. **Read a scene**:
   - **Action**: Tap **Play Audio**, then tap **Show Translations** (top right) and back off. Then tap **Continue** and tap **Continue** in the **Leave Read?** dialog.
   - **Expected Outcome**: The scene image and text are visible, and the line being spoken is highlighted word by word. Translations appear while the toggle is on. The reading time counts up toward 5:00. The rail marks **Read** done and shows **Listen** as the current stage.
3. **Loop the scene audio**:
   - **Action**: Tap **Play**, tap **Show Text**, then tap **Continue** and tap **Continue** in the **Leave Listen?** dialog.
   - **Expected Outcome**: Audio plays and **Play 1 of 4** shows. The transcript is hidden until **Show Text**, which reveals it with highlighting. The session shows **Scene 1 complete** with **Next Scene** and **Wrap Up for Today**.
4. **Resume later**:
   - **Action**: Tap **Next Scene**, then tap **Save & Exit**. The overview now shows **Resume** and **Studying · Scene 2 of 11** with **Remove**. Tap the **Learn** tab, scroll to **Studying**, tap it, and tap the story row.
   - **Expected Outcome**: **Learn → Studying** lists **what a fun weekend** with **Story · Studying · Scene 2 of 11**. Opening it returns to **Scene 2 of 11** at **Read**. The Dashboard **Studying** card (above **Learning Stats**) reads **1 item in Study Mode** with **1 story**.
5. **Check a story without audio**:
   - **Action**: Tap **Save & Exit** (this returns to the **Studying** list), tap the **Dashboard** tab, tap the **Stories** card, open **Le Marché**, tap **Study**, tap **Continue**, and tap **Continue** in the **Leave Read?** dialog.
   - **Expected Outcome**: The rail shows only **Read**, with no **Listen** stage and no **Play Audio**. The session shows **Scene 1 complete** with **Next Scene** and **Wrap Up for Today**.
6. **Remove from Study Mode**:
   - **Action**: Tap **Wrap Up for Today**, tap **Remove** on the overview, and tap **Remove** in the dialog. Then tap **Stories** (back), open **what a fun weekend**, tap **Remove**, and tap **Remove** in the dialog.
   - **Expected Outcome**: The overview shows **Study** again, and **Learn → Studying** no longer lists the stories.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Story scene study for every book type. New `StoryStudyState` and `StoryStudySceneProgress` SwiftData models (registered in the app schema), `StoryStudyStore` and `StoryStudySession` (`@Observable`, injected from `LearnCIApp.swift`), `StoryStudyChunk` (prologue, scene, and epilogue pages with text, read through the adapter), `PublishedStoryPlaybackPlan.sceneItems` and `PublishedStoryPlayer.attachStudy` with loop counting (`Mode.study`), and the session views in `StoryStudyViews.swift` (shell, stage rail, Read, Listen, scene picker, wrap-up). **Study**, **Resume**, the progress line, and **Remove** are on the overview. Stories appear under **Learn → Studying** (`StudyingEntry.merge`) and in the Dashboard **Studying** card. Read and Listen completion log `UserActivity`. Revisions keep progress for surviving scene IDs. Unavailable stories discard their study rows when opened. `PublishedStoryParagraphView` is now internal so study reuses its highlighting. Docs: new `architecture/03-GUIDED-STUDY.md` (and README row), updated `01-PUBLISHED-STORIES.md`. Compatibility stance: `pre-release`; no migrations, shims, or restored legacy rows.
- **Gates passed**: `./scripts/sync-contracts.sh` (synchronized). Unit tests green (below). Self-audit: diff reviewed for stray debug code (none); edge cases covered by tests (no audio, revisions, unpublished, resume) and by hand (no audio story, leaving mid-session with **Save & Exit**); a missing scene image shows no image block, a missing translation hides the toggle for that scene; leaving stops story audio only when the story player is in study mode for that story, so podcast and video playback are untouched. `./govern.py lint-docs` is run at close-out.
- **Test evidence**: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: TEST SUCCEEDED, 106 tests (14 new in `StoryStudyTests`: chunk selection, Listen skipped without audio, activity logging, resume, wrap-up, remove, three revision cases, unpublished discard, Studying list ordering with unchanged media rows). Simulator walkthrough on **LearnCI Story 1.1** against the existing local Supabase stack (port 57321): Study, Read with audio highlighting, Listen with **Play 1 of 4** and **Show Text**, **Next Scene**, **Save & Exit**, **Resume**, Dashboard and **Learn → Studying** rows, the audio-less **Le Marché**, and **Remove**. Not exercised by hand: finishing all scenes, a revision changing while studying, and an unpublished story (covered by unit tests only), and the four-loop repeat to completion.
- **Test plan vs actual**: Prerequisites name the simulator, account, stack, and exact titles. Step 1 starts from the Dashboard **Stories** card (the path walked) and names **Episodes** on the overview. Step 2 adds **Play Audio** and the **Leave Read?** dialog. Step 3 adds **Play 1 of 4** and the **Leave Listen?** dialog. Step 4 now includes **Next Scene** first (Save & Exit on scene 2), the overview **Resume**, progress line, and the Dashboard card. Step 5 names **Le Marché**. Step 6 (Remove) is new. Operator-verification pass: step 5 now says Save & Exit returns to the Studying list and gives the route back to the library (Dashboard → Stories), and step 6 spells out removing both stories from their overviews; both were observed in the simulator. No other changes.
- **Known gaps / deferred**: Look Up and Shadow (Story ab00bc-6.2). The Read audio plays once on request, not automatically. The overview keeps its existing tab bar. The four-pass loop was observed for the first pass only, and the loop counter in `PublishedStoryPlayer` has no automated test.

- **Reviewed revision**: `4741ff58991f4f7b8318d3e5c2102e5f3674beb5`

### Integration Evidence
- Reviewed revision: `4741ff58991f4f7b8318d3e5c2102e5f3674beb5`
- Integration mode: `ancestry`
- Integration commit: `2b207b45b6038924bcca60f93a5c351bbd0ab063` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests` — passed: o .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session

Test session results, code coverage, and logs:
	/Users/alanglass/Library/Developer/Xcode/DerivedData/LearnCI-gngpotimmxuwyodiofhucrvkaiov/Logs/Test/Test-LearnCI-2026.12.31_15-56-08--0500.xcresult

** TEST SUCCEEDED **

Testing started
- Merge authorization: Alan Glass
