---
id: "STORY-ab00bc-0006.0002"
epic_id: "EPIC-ab00bc-0006"
title: "Story Scene Look Up & Shadow"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0006-guided-study/EPIC-ab00bc-0006-GUIDED-STUDY.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-6.1
  - STORY-ab00bc-2.2
branch: "claude/story-ab00bc-6-2-story-scene-look-up-shadow"
target_branch: "main"
review_url: ""
---

# Story ab00bc-6.2 — Story Scene Look Up & Shadow

> **Parent Epic:** [Epic ab00bc-6 — Guided Study](../EPIC-ab00bc-0006-GUIDED-STUDY.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to look up words from a scene and shadow its lines so that I can keep the vocabulary and practice saying the language.

---

## 2. Scope & Technical Requirements
- [x] **Dependency**: Builds on the scene study session from [Story ab00bc-6.1](STORY-ab00bc-0006.0001-STORY-SCENE-STUDY.md) and the story-aware word lookup and saving from [Story ab00bc-2.2](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md).
- [x] **Stage rail**: Extend the session so each scene runs **Read → Listen → Look Up → Shadow**. Skip **Listen** and **Shadow** when the scene has no recorded audio. After **Look Up**, a scene with audio goes to **Shadow**; a scene without audio completes.
- [x] **Look Up**: Show the current scene's text units with tappable published vocabulary, reusing `WordLookupSheet` and `SaveForStudyControl` from Story 2.2. Words without a published entry stay untappable. After the learner saves words, offer a short review of those words, or **Skip Review**. **Continue** remains available when nothing was saved.
- [x] **Shadow**: Offer this stage only when the scene has recorded audio and at least one unit has the `shadowing` capability. Show one card per paragraph, or per text unit when a paragraph has no grouped units. Each card can play the unit clip, record the learner, and play the recording back. Recordings stay on this device and are private to the learner. Ask for microphone access in the app. The learner can skip the stage when access is denied or there is no audio.
- [x] **Progress**: Persist Look Up and Shadow on the per-scene progress from Story 6.1, including words marked in the session and shadowed line IDs. Resume at the saved stage.
- [x] **Activity**: Completing **Look Up** or **Shadow** logs `UserActivity` as flashcards or shadowing, matching the earlier story study path.
- [x] **Out of scope**: Reader lookup outside study ([Story ab00bc-2.2](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md)), AI lookup for words without a published entry, grammar review, dialogue practice, pronunciation scoring, and syncing recordings or study state across devices.
- [x] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the Story 6.1 stage rail, bottom action, `WordLookupSheet`, and `SaveForStudyControl`. Support Dynamic Type and VoiceOver labels.
- [x] **Compatibility stance**: follows project phase (`pre-release`). Existing saved words are kept.
- [x] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Only one audio source plays at a time. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 6.2.1**: Extend the session coordinator and stage rail for Look Up and Shadow.
- [x] **Task 6.2.2**: Build the Look Up stage with published vocabulary, saving, and the short review.
- [x] **Task 6.2.3**: Build the Shadow stage with clip playback, recording, and playback of the learner's take.
- [x] **Task 6.2.4**: Persist Look Up and Shadow progress and log activity.
- [x] **Task 6.2.5**: Add unit tests for stage skipping without audio or the `shadowing` capability, vocabulary lookup without AI, saved-word resume, and microphone denial.
- [x] **Task 6.2.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [x] **Task 6.2.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 6.2.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/03-GUIDED-STUDY.md`.
- [x] **Task 6.2.9**: Session handoff — record delivery evidence in Section 6.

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
- [x] **Edge Cases & Error Handling**: Verify a word without a published entry, a scene without audio, denied microphone access, and leaving Shadow while a recording is in progress.
- [x] **State & Resource Teardown**: Confirm clip playback and recording stop when leaving Shadow.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- The **LearnCI Story 1.1** simulator is open in Device Hub, running a Debug build of this branch signed in as **Learner Tester** and connected to the local test Backend (`http://127.0.0.1:57321`, badge **TEST**). The implementing agent leaves both running. Keep the app running during the walkthrough, because relaunching it from its icon may connect to production.
- The Backend holds **what a fun weekend** (Story Book, recorded audio, published vocabulary, units marked for shadowing, 11 scenes) and **A Quiet Morning (no audio)** (Story Book, published vocabulary, no recorded audio, 11 scenes). Neither is in Study Mode when you start. The Look Up and Shadow checks use scene 3, **Discovering the Book**, where **libro** and **baile** are published words. **libro** is already saved from the agent's check, so save **baile**.
- The simulator's microphone permission is reset, so the first **Record** shows the system prompt. Tap **Allow**, and speak toward the Mac's microphone.

### Step-by-Step Verification Flow
1. **Reach Look Up**:
   - **Action**: On **Dashboard**, tap the **Stories** card, tap **what a fun weekend**, and tap **Study**. Tap **Scene picker** (top right) and choose **3. Discovering the Book**. Tap **Continue** and tap **Continue** in the **Leave Read?** dialog, then again for **Leave Listen?**.
   - **Expected Outcome**: The stage rail reads **Read | Listen | Look Up | Shadow** with **Read** and **Listen** marked done and **Look Up** current. The scene text appears with **libro** and **baile** underlined; other words are not tappable.
2. **Save a word**:
   - **Action**: Tap **baile**, tap **Mark for study**, tap **Done**, then tap **Review**.
   - **Expected Outcome**: The lookup sheet shows the published translation. After closing it, **baile** turns orange and **1 word saved in this scene** appears with **Review** and **Skip Review**. **Review** lists **baile** with its translation and a **Done Reviewing** button.
3. **Shadow a line**:
   - **Action**: Tap **Continue** and tap **Continue** in the **Leave Look Up?** dialog (it says you saved 1 word). On **Shadow**, tap **Play** and wait for it to stop or tap **Stop**. Tap **Record**, tap **Allow** on the microphone prompt, say a few words, and tap **Stop**. Tap **Mine**.
   - **Expected Outcome**: **Play** plays the scene's spoken lines in order and shows **Stop** while playing. **Record** shows **Recording…** and a red **Stop**. After stopping, **Mine** is enabled and plays your recording.
4. **Finish the scene**:
   - **Action**: Tap **Finish Scene** and tap **Continue** in the **Leave Shadow?** dialog.
   - **Expected Outcome**: The dialog says **You recorded 1 of 1 lines.** The session shows **Scene 3 complete** with all four stages marked done, **Next Scene**, and **Wrap Up for Today**.
5. **Check a story without audio**:
   - **Action**: Tap **Wrap Up for Today**, tap **Remove** on the overview and tap **Remove** in the dialog. Tap **Stories** (back), open **A Quiet Morning (no audio)**, tap **Study**, pick **3. Discovering the Book** in **Scene picker**, tap **Continue** and tap **Continue** in the **Leave Read?** dialog.
   - **Expected Outcome**: The rail reads **Read | Look Up** only, with no **Listen** or **Shadow**. **Look Up** underlines **libro** and **baile**, and the bottom button reads **Finish Scene**.
6. **Clean up**:
   - **Action**: Tap **Save & Exit**, tap **Remove** on the overview and tap **Remove** in the dialog. Then open **what a fun weekend** again; if it shows **Remove**, remove it too.
   - **Expected Outcome**: Both overviews show **Study** again and **Learn → Studying** lists neither story.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Each scene now runs **Read → Listen → Look Up → Shadow**. `StoryStudyStage` gained `lookUp` and `shadow`; `StoryStudyChunk.stages` adds **Look Up** always and **Shadow** only with scene audio and at least one `shadowCards` entry (paragraph units that have a clip and the `shadowing` capability, via new `PublishedStoryAdapter.unitHasCapability`). `StoryStudySceneProgress` stores Look Up and Shadow seconds and completion, saved lemmas (`markedWords`), and shadowed unit IDs. `StoryStudySession` records them (`setWordMarked`, `markShadowed`), resumes at the saved stage, and logs `UserActivity` as `flashcards` or `shadowing`. New `ShadowRecorder` (`@Observable`; microphone request, record, take playback, takes in a temporary folder deleted on leaving the stage). New `StoryStudyLookUpShadowViews.swift` holds both stages; Look Up reuses `PublishedStoryParagraphView`, `WordLookupSheet`, and the Story 2.2 save path (no AI enrichment), with a short review and **Skip Review**. The stage rail scrolls horizontally when it does not fit, and the last stage's bottom action reads **Finish Scene**. Doc: `architecture/03-GUIDED-STUDY.md` updated. No Backend change, no migration, no legacy shim (`pre-release`; saved words are untouched).
- **Gates passed**: `./scripts/sync-contracts.sh` (synchronized). `xcodebuild test ... -only-testing:LearnCITests`: TEST SUCCEEDED. `./govern.py lint-docs` is run at close-out (below). Self-audit: diff reviewed, no debug prints or commented-out code; edge cases: a word without a published entry stays untappable (test and simulator), a scene without audio has no **Listen** or **Shadow** (test and simulator), denied microphone shows a notice with **Open Settings**, **Play** still works and **Finish Scene** skips the stage (simulator), leaving Shadow mid-recording stops the recorder and discards the take (`onDisappear` teardown; not exercised by hand because the microphone was not granted); teardown also stops clip playback and take playback.
- **Test evidence**: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: TEST SUCCEEDED, 113 tests (7 new in `StoryStudyTests`: Shadow skipped without the capability, shadow cards limited to clip units with the capability, stage order and completion without Shadow, published vocabulary without AI and untappable tokens, saved-word and shadowed-line resume, microphone denial, leaving Shadow with nothing recording; existing Read/Listen tests updated for the new stages). Simulator walkthrough on **LearnCI Story 1.1** against the local Supabase stack (port 57321): Read, Listen, Look Up (published words underlined, lookup sheet, save, orange saved state, **Review**), Shadow (cards, **Play**, microphone prompt, denial notice), **Finish Scene**, resume at the saved stage after relaunching, and **A Quiet Morning (no audio)** (**Read | Look Up** only). Not exercised by hand: recording and **Mine** playback (the microphone prompt is left for the operator), the review after **Skip Review**, and leaving Shadow mid-recording.
- **Test plan vs actual**: Prerequisites now name the simulator, account, stack, the two stories, scene 3 as the scene with published words, and that **libro** is already saved. The audio-less story is **A Quiet Morning (no audio)**, a copy of the weekend story with its audio and podcast episodes removed, seeded on the local test stack. The existing audio-less **Le Marché** (Dialog Story, 6 published vocabulary entries) would also qualify, but it was not walked through, so this plan uses the seeded Story Book that shares scene 3 with the audio story. Step 1 starts from the Dashboard **Stories** card, uses **Scene picker** to reach scene 3 (the prologue has no published words), and names the **Leave Read?** and **Leave Listen?** dialogs. Step 2 uses **baile**, adds **Mark for study** and **Done**, and names **Done Reviewing**. Step 3 adds the **Leave Look Up?** dialog, **Stop**, **Recording…**, and the microphone **Allow** prompt. Step 4 adds the **Leave Shadow?** dialog text and the all-done rail. Step 5 now removes the first story first and picks scene 3 in the second. Step 6 (clean up) is new. Operator-verification pass: the handoff left **what a fun weekend** in Study Mode at scene 4 (a Remove tap had not landed); it was removed and the Dashboard now shows no **Studying** card, so the prerequisite "neither is in Study Mode" holds. The earlier note that **Le Marché** had no usable vocabulary was unchecked and wrong, and is corrected above. No step actions or expected outcomes changed.
- **Known gaps / deferred**: Recordings are not kept after leaving Shadow, and there is no pronunciation scoring. A Shadow card plays every shadowable unit of its paragraph in sequence; a long paragraph plays as one card. Simulator audio output and microphone capture depend on the Mac and were not verified by ear.


- **Reviewed revision**: `7bf67ab93e601edae8b71a6d2061b5e68f00ed2d`

### Integration Evidence
- Reviewed revision: `7bf67ab93e601edae8b71a6d2061b5e68f00ed2d`
- Integration mode: `ancestry`
- Integration commit: `c5ec059c4e4be5bdbf7d705cb8dee649f253b70d` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests` — passed: G: Session is NIL
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
2026-12-31 16:18:58.843919-0500 LearnCI[72354:77697087] [player] <<<< Async >>>> signalled err=-12785 at <>:3762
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
	/Users/alanglass/Library/Developer/Xcode/DerivedData/LearnCI-ggpglaxnmjuqhheesgdqmsacekek/Logs/Test/Test-LearnCI-2026.12.31_16-18-17--0500.xcresult

** TEST SUCCEEDED **

Testing started
- Merge authorization: Alan Glass
