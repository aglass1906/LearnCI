---
id: "STORY-ab00bc-0002.0002"
epic_id: "EPIC-ab00bc-0002"
title: "Save Words & Sentences from Stories"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-2.1
branch: "claude/story-ab00bc-2-2-save-words-sentences-from-storie"
target_branch: "main"
review_url: ""
---

# Story ab00bc-2.2 — Save Words & Sentences from Stories

> **Parent Epic:** [Epic ab00bc-2 — Flashcards & Review](../EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md)  
> **Status:** ✅ Completed  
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
- The implementing agent leaves a disposable local Supabase stack running (API `http://127.0.0.1:59421`) with a learner account `learner22@example.test`; its password is in `/tmp/learnci-ios-2-2/creds` (outside the repo). Start it with `supabase start --workdir /tmp/learnci-ios-2-2/stack -x studio,imgproxy,edge-runtime,vector,logflare,mailpit,supavisor` and stop it with `supabase stop --workdir /tmp/learnci-ios-2-2/stack`.
- The stack holds two stories: **SAVE A: El Libro del Fin de Semana** (vocabulary and recorded audio) and **SAVE B: La Pista Perdida**. The account already has one saved word, "pista", from SAVE B, whose text unit no longer exists in that story.
- A Debug build in the simulator bundled with that Backend: `xcodebuild build -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath /tmp/learnci-ios-2-2/dd BACKEND_ENVIRONMENTS_FILE=/tmp/learnci-ios-2-2/BackendEnvironments.json`, then install and launch `/tmp/learnci-ios-2-2/dd/Build/Products/Debug-iphonesimulator/LearnCI.app`. Sign in with the learner account; if onboarding appears, complete it with any name.

### Step-by-Step Verification Flow
1. **Save a word**:
   - **Action**: Tap **Input**, then **Stories**, then **SAVE A: El Libro del Fin de Semana**, tap **Read**, open **The Hidden Clue** from the contents button, scroll to "Lira sugirió que deben mirar más profundo en el libro…", tap the underlined word "libro", and tap **Mark for study**.
   - **Expected Outcome**: The lookup sheet shows "libro", noun, "book"; the button changes to **Saved for study** and the word turns orange in the text.
2. **Save a sentence**:
   - **Action**: Tap **Done**. In the "Feeling the Pressure" paragraph tap the star, then choose "Nico se sintió presionado…".
   - **Expected Outcome**: The star fills in orange; the menu marks that sentence as saved.
3. **Find the saved items**:
   - **Action**: Go to **Learn**, scroll to **Saved Study Words**, tap it, and tap **Stories**.
   - **Expected Outcome**: The sentence and "libro" appear, with the seeded "pista".
4. **Return to the story**:
   - **Action**: Open "libro", tap the speaker beside the sentence to play its audio, scroll to **Source**, and tap **Open in Story**.
   - **Expected Outcome**: The recorded clip plays and the reader opens on that sentence, highlighted.
5. **Check a removed source**:
   - **Action**: Close the reader, go back and open "pista".
   - **Expected Outcome**: The saved text and translation are shown, the source reads "Source unavailable", and **Open in Story** is absent.
6. **Review**:
   - **Action**: Go back and tap **Review 3 Words**, tap **Next**, tap **Use Defaults**, then tap **Start**. Card order is a smart queue, so the first card may be any of the three.
   - **Expected Outcome**: Each card shows the item's text. The "libro" card shows an image (tap **Show Image**) and plays the word and sentence audio. Every card's top-right control reads **Saved** (orange star); the "pista" card has no image or audio. Close the review with the X.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Words and sentences saved from a story reader or a story flashcard carry a source reference (story row, language, chapter, scene, text unit, content hash, token or vocabulary, spoken unit) plus a text snapshot. The reader underlines words with vocabulary and opens `WordLookupSheet`; saved items show in **Saved Study Words**, play their clip and image from the current package, open the story at the sentence, offer to accept updated text, and show "Source unavailable" when the unit is gone. Review decks include story items. `SavedStudyWordDTO.source_reference` syncs the reference; the Backend migration is `20261231120000_add_source_reference_to_saved_study_words.sql` in `LearnCI_Backend`. Main files: `SavedStudyWord.swift`, `PublishedStoryStudyItems.swift`, `PublishedStorySavedItems.swift`, `PublishedStoryAdapter.swift`, `PublishedStoryReaderView.swift`, `SavedStudyWordsView.swift`, `LearningCardFrontView.swift`, `SyncManager.swift`. Architecture `02-FLASHCARDS-REVIEW.md` and `data-sync.md` updated. Compatibility: follows `pre-release`; the one exception is that legacy story-word clips (`sourceUrl`, no reference) keep their old path.
- **Gates passed**: Section 3 tasks 2.2.1–2.2.9 implemented. Save from reader and card produce the same item (test). Dedupe keeps earlier context (test). Reference never resolves to another unit, story or language (test). No AI enrichment for story saves (test). Sentence keyed by unit, so long text is safe (test). Reference survives a fresh fetch and a sync round trip (tests). Walkthrough steps 1–6 run on the simulator against the local stack.
- **Test evidence**: `./scripts/sync-contracts.sh` ok; `xcodebuild test -only-testing:LearnCITests` → 84 tests, 0 failures (21 new in `PublishedStorySavedItemTests`); simulator walkthrough on iPhone 17; `./govern.py lint-docs` run after the final edit.
- **Test plan vs actual**: Step 1 now names the underlined word, the chapter to open and the lookup button label; step 6 (review deck) was added and then corrected after a device run (the actual button sequence, variable card order, and the saved star, which showed **Save** until a fix in this branch); prerequisites now name the stories, the account and the stack commands.
- **Known gaps / deferred**: The migration is not applied to production and is uncommitted in `LearnCI_Backend`. "Updated in story" shows only in the detail view, not list rows, and the clip is hidden until updated text is accepted (the accept flow is covered by unit tests, not walked on device). Story-card saves have no part of speech. The legacy story-word clip path remains for items without a reference.

- **Reviewed revision**: `4ac51c172d3a11bada144867d72e4f6a1a7e3f3b`

### Integration Evidence
- Reviewed revision: `4ac51c172d3a11bada144867d72e4f6a1a7e3f3b`
- Integration mode: `ancestry`
- Integration commit: `64db0b9cb2fd225e89a14878dda64b58854c3e85` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `bash -c "xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests && ./govern.py lint-docs"` — passed: cated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Auth State Change Event: initialSession
DEBUG: Session is NIL
DEBUG: Defaulting to .unauthenticated due to nil session

Test session results, code coverage, and logs:
	/Users/alanglass/Library/Developer/Xcode/DerivedData/LearnCI-eybipghusmblzuaqscsiiivsqevc/Logs/Test/Test-LearnCI-2026.12.31_15-06-44--0500.xcresult

** TEST SUCCEEDED **

Testing started
Zero drift detected: STATUS.md, BACKLOG.md, and README views match Story specs.
================================================================================
Agent OS Universal Documentation Reconciler & Linter
Scope Filters:
  • Target:        all
  • Status Filter: ['in_progress', 'planned']
  • Epic Filter:   ALL
Matched:
  • Epics:         9
  • Stories:       10
Mode:              LINT / CHECK ONLY
================================================================================

================================================================================
Summary: Checked 19 files. Found 0 with template drift.
SUCCESS: All checked files conform to canonical templates.
- Merge authorization: Alan Glass
