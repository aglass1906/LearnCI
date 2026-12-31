---
id: "STORY-ab00bc-0002.0002"
epic_id: "EPIC-ab00bc-0002"
title: "Save Words & Sentences from Stories"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-2.1
---

# Story ab00bc-2.2 — Save Words & Sentences from Stories

> **Parent Epic:** [Epic ab00bc-2 — Flashcards & Review](../EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to save words and sentences while reading a story so that I can come back to them later.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on the deck builder, source reference, and media resolution from [Story ab00bc-2.1](STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md).
- [ ] **Cross-repository dependency**: Requires a `LearnCI_Backend` migration that adds nullable source-reference storage to `saved_study_words`, keeping its owner-only access. Develop and verify against a local Supabase stack; applying the migration to production is a separate, operator-approved step.
- [ ] **Word lookup**: In the reader, tapping a word that has a published vocabulary entry opens `WordLookupSheet` with its lemma, translation, part of speech, and a save control. Words without an entry are not tappable. The Studio spec suggests the existing AI lookup for those words, but this project's Epic rule forbids runtime AI for stories.
- [ ] **Saving**: Save a vocabulary word or a whole text unit through `SavedStudyWordManager` with source type `story`, the row ID as `sourceId`, and the source reference. Store the text, translation, and context as a snapshot. Pass `enrich: false`. Saving the same lemma again from the same story updates the existing item and keeps the earlier context. Restore the save control on story flashcards using the same path.
- [ ] **Saved item**: In **Saved Study Words**, a story item plays its clip, resolved from the current package by spoken-unit ID, and offers **Open in Story**, which opens the reader at that text unit.
- [ ] **Review**: The existing review deck for saved words includes story items with their audio and images. A saved sentence becomes a card with the target text on the front and the translation on the back.
- [ ] **Revisions**: When the package has a newer revision, keep items whose unit is unchanged or moved. Mark an item whose unit content hash changed as **Updated in story** and let the learner accept the new text. When the unit or story is gone, keep the snapshot, mark the source unavailable, and hide **Open in Story** and source audio. Never attach an item to a different unit.
- [ ] **Out of scope**: AI lookup for words without a published entry, and long-term scheduling.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Reuse `WordLookupSheet`, `SaveForStudyControl`, and the existing saved-word list and detail screens. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). Existing saved words, including those from legacy stories, are kept and have no source reference.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 2.2.1**: Add the source reference to `SavedStudyWord`, its DTO, and sync.
- [ ] **Task 2.2.2**: Add word lookup and sentence saving to the reader, and story-aware saving to flashcards.
- [ ] **Task 2.2.3**: Add source audio, **Open in Story**, and revision handling to saved items.
- [ ] **Task 2.2.4**: Include story items in the saved-word review deck.
- [ ] **Task 2.2.5**: Add unit tests for deduplication, no AI enrichment, sync round trips, and unchanged, moved, edited, and deleted units.
- [ ] **Task 2.2.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 2.2.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 2.2.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/02-FLASHCARDS-REVIEW.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/data-sync.md`.
- [ ] **Task 2.2.9**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify saving offline, a story without audio, a missing translation, a very long sentence, and an unpublished story.
- [ ] **State & Resource Teardown**: Confirm clip playback stops when leaving a saved item.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A signed-in test account on a local test Backend with one story with vocabulary and recorded audio, and a second story whose saved word came from a text unit that has since been removed. Before review, the implementing agent fills in the exact titles.
- A Debug build in the simulator connected to that Backend.

### Step-by-Step Verification Flow
1. **Save a word**:
   - **Action**: Tap **Input**, then **Stories**, then the first story, tap **Read**, tap a highlighted word, and save it.
   - **Expected Outcome**: The lookup sheet shows the translation and the save control changes to saved.
2. **Save a sentence**:
   - **Action**: Close the sheet and save a sentence from the reader.
   - **Expected Outcome**: That sentence is marked as saved.
3. **Find the saved items**:
   - **Action**: Go to **Learn**, tap **Saved Study Words**, and tap **Stories**.
   - **Expected Outcome**: Both items appear.
4. **Return to the story**:
   - **Action**: Open the saved word, play its audio, and tap **Open in Story**.
   - **Expected Outcome**: The recorded clip plays and the reader opens at that sentence.
5. **Check a removed source**:
   - **Action**: Go back and open the word saved from the second story.
   - **Expected Outcome**: The saved text is still shown, the source is marked unavailable, and **Open in Story** is absent.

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
