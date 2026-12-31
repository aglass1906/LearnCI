---
id: "STORY-ab00bc-0001.0002"
epic_id: "EPIC-ab00bc-0001"
title: "Chapter Comprehension Quizzes"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0001-published-story-v1/EPIC-ab00bc-0001-PUBLISHED-STORY-V1.md"
origin_workspace_id: "ab00bc"
release: ""
depends_on:
  - STORY-ab00bc-1.1
---

# Story ab00bc-1.2 — Chapter Comprehension Quizzes

> **Parent Epic:** [Epic ab00bc-1 — Published Story V1 on iOS](../EPIC-ab00bc-0001-PUBLISHED-STORY-V1.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to answer comprehension questions after each chapter so that I can check how much of the story I understood.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the adapter, caches, overview, and reader from [Story ab00bc-1.1](STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md).
- [ ] **Questions**: Extend the shared adapter to expose `learning_manifest.questions` for each chapter in the target language, with the native-language version from `by_language` when present. Use each question's own `options` and `correct_index`. These questions have fixed answers, so they get a dedicated quiz screen and do not go through `MultipleChoiceManager`.
- [ ] **Entry points**: Render the `quiz` spine entries that [Story ab00bc-1.1](STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md) skips as a **Check Understanding** card after the chapter. Add a **Quiz** action to the story overview that lists chapters with questions. Show both only when the `comprehension` capability and at least one question exist.
- [ ] **Answering**: Show one question at a time. After the learner chooses an option, mark the correct answer, show the explanation when present, and offer **Next**. Shuffle the displayed options while tracking the correct one, because published questions often list it first. Finish with a score and **Try Again**.
- [ ] **Translations**: Let the learner show the native-language prompt, options, and explanation when the question has them.
- [ ] **Results**: Keep answers in memory for the session, keyed by question ID. Saving results across launches waits for the learner-state work in this Epic.
- [ ] **Out of scope**: Saved results, review sessions across stories, and vocabulary games.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Use full-width answer buttons, show right and wrong with an icon and text as well as color, and reuse `GameFeedbackManager` for feedback. Support Dynamic Type and VoiceOver labels.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 1.2.1**: Expose chapter questions and quiz spine entries through the adapter.
- [ ] **Task 1.2.2**: Build the quiz flow, scoring, and translation toggle.
- [ ] **Task 1.2.3**: Add the in-reader card and the overview action.
- [ ] **Task 1.2.4**: Add unit tests for question selection, shuffled answers, missing translations, and stories without questions.
- [ ] **Task 1.2.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 1.2.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 1.2.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/01-PUBLISHED-STORIES.md`, creating it and its `README.md` row if it does not exist.
- [ ] **Task 1.2.8**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify a story without questions, a chapter without questions, a missing translation or explanation, and leaving a quiz partway through.
- [ ] **State & Resource Teardown**: Confirm opening a quiz from the reader pauses story audio.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story that has comprehension questions in at least two chapters and one story without questions. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Open a chapter quiz**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, tap **Read**, scroll to the end of the first chapter, and tap **Check Understanding**.
   - **Expected Outcome**: The first question for that chapter appears with its answer options.
2. **Answer a question**:
   - **Action**: Tap an option, then tap **Next**.
   - **Expected Outcome**: The correct answer is marked and an explanation appears before the next question opens.
3. **Finish the quiz**:
   - **Action**: Answer the remaining questions.
   - **Expected Outcome**: A score appears with **Try Again**.
4. **Check a story without questions**:
   - **Action**: Go back to the library and open the second story.
   - **Expected Outcome**: The overview has no **Quiz** action.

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
