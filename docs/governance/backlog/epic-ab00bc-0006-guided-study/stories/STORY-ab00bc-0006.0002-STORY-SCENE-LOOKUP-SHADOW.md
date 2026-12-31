---
id: "STORY-ab00bc-0006.0002"
epic_id: "EPIC-ab00bc-0006"
title: "Story Scene Look Up & Shadow"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0006-guided-study/EPIC-ab00bc-0006-GUIDED-STUDY.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-6.1
  - STORY-ab00bc-2.2
---

# Story ab00bc-6.2 — Story Scene Look Up & Shadow

> **Parent Epic:** [Epic ab00bc-6 — Guided Study](../EPIC-ab00bc-0006-GUIDED-STUDY.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to look up words from a scene and shadow its lines so that I can keep the vocabulary and practice saying the language.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the scene study session from [Story ab00bc-6.1](STORY-ab00bc-0006.0001-STORY-SCENE-STUDY.md) and the story-aware word lookup and saving from [Story ab00bc-2.2](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md).
- [ ] **Stage rail**: Extend the session so each scene runs **Read → Listen → Look Up → Shadow**. Skip **Listen** and **Shadow** when the scene has no recorded audio. After **Look Up**, a scene with audio goes to **Shadow**; a scene without audio completes.
- [ ] **Look Up**: Show the current scene's text units with tappable published vocabulary, reusing `WordLookupSheet` and `SaveForStudyControl` from Story 2.2. Words without a published entry stay untappable. After the learner saves words, offer a short review of those words, or **Skip Review**. **Continue** remains available when nothing was saved.
- [ ] **Shadow**: Offer this stage only when the scene has recorded audio and at least one unit has the `shadowing` capability. Show one card per paragraph, or per text unit when a paragraph has no grouped units. Each card can play the unit clip, record the learner, and play the recording back. Recordings stay on this device and are private to the learner. Ask for microphone access in the app. The learner can skip the stage when access is denied or there is no audio.
- [ ] **Progress**: Persist Look Up and Shadow on the per-scene progress from Story 6.1, including words marked in the session and shadowed line IDs. Resume at the saved stage.
- [ ] **Activity**: Completing **Look Up** or **Shadow** logs `UserActivity` as flashcards or shadowing, matching the earlier story study path.
- [ ] **Out of scope**: Reader lookup outside study ([Story ab00bc-2.2](../../epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md)), AI lookup for words without a published entry, grammar review, dialogue practice, pronunciation scoring, and syncing recordings or study state across devices.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse the Story 6.1 stage rail, bottom action, `WordLookupSheet`, and `SaveForStudyControl`. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). Existing saved words are kept.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Only one audio source plays at a time. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 6.2.1**: Extend the session coordinator and stage rail for Look Up and Shadow.
- [ ] **Task 6.2.2**: Build the Look Up stage with published vocabulary, saving, and the short review.
- [ ] **Task 6.2.3**: Build the Shadow stage with clip playback, recording, and playback of the learner's take.
- [ ] **Task 6.2.4**: Persist Look Up and Shadow progress and log activity.
- [ ] **Task 6.2.5**: Add unit tests for stage skipping without audio or the `shadowing` capability, vocabulary lookup without AI, saved-word resume, and microphone denial.
- [ ] **Task 6.2.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 6.2.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 6.2.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/03-GUIDED-STUDY.md`.
- [ ] **Task 6.2.9**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a word without a published entry, a scene without audio, denied microphone access, and leaving Shadow while a recording is in progress.
- [ ] **State & Resource Teardown**: Confirm clip playback and recording stop when leaving Shadow.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one Story Book that has recorded audio, published vocabulary, and units marked for shadowing, and a second story with published vocabulary and no recorded audio. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend. Allow the microphone if the simulator or Mac asks.

### Step-by-Step Verification Flow
1. **Reach Look Up**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, tap **Study**, finish **Read** and **Listen**, and tap **Continue**.
   - **Expected Outcome**: The stage rail includes **Look Up** and **Shadow**. The scene text appears with published words tappable.
2. **Save a word**:
   - **Action**: Tap a published word, save it, close the sheet, then tap **Review** or **Continue**.
   - **Expected Outcome**: The lookup sheet shows the published translation. The saved word appears in the short review, or the session moves on if review is skipped.
3. **Shadow a line**:
   - **Action**: On **Shadow**, play the first card, record, then play the recording.
   - **Expected Outcome**: The unit clip plays, the recording is captured, and **Mine** plays the learner's take.
4. **Finish the scene**:
   - **Action**: Tap **Finish Scene**.
   - **Expected Outcome**: The session offers **Next Scene** or wrap-up.
5. **Check a story without audio**:
   - **Action**: Open the second story, tap **Study**, finish **Read**, and go to **Look Up**.
   - **Expected Outcome**: There is no **Listen** or **Shadow** stage. **Look Up** still lets the learner tap published words.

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
