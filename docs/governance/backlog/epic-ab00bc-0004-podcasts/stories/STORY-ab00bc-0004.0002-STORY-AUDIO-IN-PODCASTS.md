---
id: "STORY-ab00bc-0004.0002"
epic_id: "EPIC-ab00bc-0004"
title: "Story Audio in the Podcasts Library"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0004-podcasts/EPIC-ab00bc-0004-PODCASTS.md"
origin_workspace_id: "ab00bc"
release: ""
depends_on:
  - STORY-ab00bc-4.1
---

# Story ab00bc-4.2 — Story Audio in the Podcasts Library

> **Parent Epic:** [Epic ab00bc-4 — Podcasts](../EPIC-ab00bc-0004-PODCASTS.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want stories with audio to appear in my Podcasts library so that I can find everything I listen to in one place.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the episode list and player from [Story ab00bc-4.1](STORY-ab00bc-0004.0001-STORY-PODCAST-EPISODES.md).
- [ ] **Availability flag**: Add `published_package_json->learning_manifest->capabilities->story` to the library summary query and store whether it contains `podcast`. Do not download full packages to build the list.
- [ ] **Stories tab**: Add a **Stories** tab beside **New Episodes** and **Shows** in `PodcastListView`. List stories that have audio, newest first, with cover, title, language, and level. Tapping one loads its package and opens the episode list from [Story ab00bc-4.1](STORY-ab00bc-0004.0001-STORY-PODCAST-EPISODES.md).
- [ ] **Empty states**: Show the **Stories** tab even when the learner follows no RSS shows, and keep **Find Podcasts** available. Hide the tab when no story has audio.
- [ ] **Separation**: Read from the story summary model. Do not create `PodcastShow` or `PodcastEpisode` records or include stories in RSS refresh, filters, or timed sessions.
- [ ] **Out of scope**: Mixing story episodes into **New Episodes**, favorites for stories, and resume progress.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Match the existing podcast list rows and segmented tabs. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). The summary model gains one field and refills on the next sync.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 4.2.1**: Add the availability flag to the summary query and model.
- [ ] **Task 4.2.2**: Add the **Stories** tab and handle the no-shows state.
- [ ] **Task 4.2.3**: Connect rows to the episode list.
- [ ] **Task 4.2.4**: Add unit tests for the flag, filtering, and that no RSS records are created.
- [ ] **Task 4.2.5**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 4.2.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 4.2.7**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/04-PODCASTS.md`, creating it and its `README.md` row if it does not exist.
- [ ] **Task 4.2.8**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify no followed shows, no stories with audio, a story unpublished after sync, and loss of network.
- [ ] **State & Resource Teardown**: Confirm switching tabs does not start or duplicate playback.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with recorded audio, one story without audio, and no followed podcasts. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Find story audio**:
   - **Action**: Tap **Input**, then **Podcasts**, then **Stories**.
   - **Expected Outcome**: The story with audio is listed, the story without audio is absent, and **Find Podcasts** is still available.
2. **Listen**:
   - **Action**: Tap the story, then tap an episode.
   - **Expected Outcome**: The story player opens and audio plays.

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
