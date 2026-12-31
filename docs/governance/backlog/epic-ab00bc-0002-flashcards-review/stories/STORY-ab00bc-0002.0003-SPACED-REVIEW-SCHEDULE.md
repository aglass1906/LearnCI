---
id: "STORY-ab00bc-0002.0003"
epic_id: "EPIC-ab00bc-0002"
title: "Spaced Review Schedule"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md"
origin_workspace_id: "ab00bc"
release: "R1"
depends_on:
  - STORY-ab00bc-2.1
  - STORY-ab00bc-2.2
branch: "claude/story-ab00bc-2-3-spaced-review-schedule"
target_branch: "main"
review_url: ""
---

# Story ab00bc-2.3 — Spaced Review Schedule

> **Parent Epic:** [Epic ab00bc-2 — Flashcards & Review](../EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want flashcards I have studied to come back when they are due so that I remember words over time.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on story decks from [Story ab00bc-2.1](STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md) and saved story items from [Story ab00bc-2.2](STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md).
- [ ] **Cross-repository dependency**: Requires a new owner-only `LearnCI_Backend` table for review schedules. Develop and verify against a local Supabase stack; applying the migration to production is a separate, operator-approved step.
- [ ] **Schedule records**: Add a SwiftData model, DTO, and `SyncManager` steps for one record per learner, language, and normalized lemma. Saved items without a lemma use their normalized text. Store the due date, interval, ease, review count, and last review time. The same lemma in two stories shares one record.
- [ ] **Scheduling**: Use the first grade given to each card in a session. Start with an SM-2 style schedule: **Again** is due in 10 minutes and resets the interval, **Hard** grows it slightly, **Good** moves to 1 day, then 3 days, then multiplies by the ease, and **Easy** grows faster. Keep the algorithm in one pure type with an injectable clock. `SmartSessionManager` still orders cards within the session.
- [ ] **Scope of cards**: Schedule story deck cards and all saved study words. Bundled decks keep their current behavior.
- [ ] **Review entry**: Add a **Due for Review** card to the Dashboard and a **Review Due** action to **Saved Study Words**, each showing the due count. A review session takes due cards first, oldest first. When nothing is due, show when the next card is due.
- [ ] **Card content**: Build review cards from saved study words and from story decks the learner has studied. Remember studied story decks by row ID and chapter ID on the device, and rebuild them from the current package. Skip cards whose story is unavailable without deleting their schedule.
- [ ] **Story decks**: When studying a story deck, put due cards first, then new cards, then the rest.
- [ ] **Out of scope**: Scheduling for bundled decks, game results affecting the schedule, notifications, and review on the web.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Use `LayoutCardView` on the Dashboard and the existing flashcard session for review. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). This adds new data only. Existing saved words start unscheduled.
- [ ] **Invariants**: Use `@Observable` managers, read story content only through the shared adapter, and make no runtime AI calls. Treat package IDs as opaque. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 2.3.1**: Add the scheduling algorithm and the schedule model.
- [ ] **Task 2.3.2**: Add sync for schedules.
- [ ] **Task 2.3.3**: Record grades from `GameSessionViewModel` and order session cards by due date.
- [ ] **Task 2.3.4**: Add the Dashboard card and the **Review Due** action.
- [ ] **Task 2.3.5**: Add unit tests for each grade, repeated grades in one session, shared lemmas, unavailable stories, and sync conflicts.
- [ ] **Task 2.3.6**: Prepare a local Supabase stack with the test content described in Section 5 and verify the flow in the simulator.
- [ ] **Task 2.3.7**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 2.3.8**: Documentation reconciliation — record the shipped behavior in `docs/governance/architecture/02-FLASHCARDS-REVIEW.md`, creating it and its `README.md` row if it does not exist, and update `agent-os/standards/data-sync.md`.
- [ ] **Task 2.3.9**: Session handoff — record delivery evidence in Section 6.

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
- [ ] **Edge Cases & Error Handling**: Verify no due cards, offline grading, a deleted saved word, an unpublished story, and two devices grading the same word.
- [ ] **State & Resource Teardown**: Confirm grades given before leaving a session early are kept.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- The implementing agent leaves a disposable local Supabase stack running (API `http://127.0.0.1:61521`) with a learner account `learner23@example.test`; its password is in `/tmp/learnci-ios-2-3/creds` (outside the repo). Start it with `supabase start --workdir /tmp/learnci-ios-2-3/stack -x studio,imgproxy,edge-runtime,vector,logflare,mailpit,supavisor` and stop it with `supabase stop --workdir /tmp/learnci-ios-2-3/stack`. The stack includes the `review_schedules` table from `LearnCI_Backend/supabase/migrations/20261231150000_create_review_schedules.sql`.
- The account is a Spanish learner. It has one story, **REVIEW A: El Libro del Fin de Semana**, and six saved study words: **mesa**, **casa**, **perro**, **gato**, **ventana** and **pájaro**. The first five are due, oldest first in that order (mesa has waited three days, ventana one hour). **pájaro** is not due for about three days.
- A Debug build in the simulator bundled with that Backend, already installed on the iPhone 17 simulator: `xcodebuild build -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath /tmp/learnci-ios-2-3/dd BACKEND_ENVIRONMENTS_FILE=/tmp/learnci-ios-2-3/BackendEnvironments.json`, then install and launch `/tmp/learnci-ios-2-3/dd/Build/Products/Debug-iphonesimulator/LearnCI.app`. Sign in with the learner account (**Use Password Instead**); the app starts on onboarding, so complete it with any name, keep **Spanish**, and tap **Continue** and **Build My Plan** with the defaults. Wait a few seconds on the Dashboard for the first sync.

### Step-by-Step Verification Flow
1. **See due cards**:
   - **Action**: Open **Dashboard**.
   - **Expected Outcome**: The **Due for Review** card shows **5 cards due** and "Oldest first". (The sixth saved word, pájaro, is not counted.)
2. **Review them**:
   - **Action**: Tap the **Due for Review** card. The **Review Due** screen shows **5 cards due**; tap **Start Review**, then **Next**, **Use Defaults** and **Start**. The cards appear one at a time. Tap **Easy, Done** on each of the five.
   - **Expected Outcome**: The cards come in the order mesa, casa, perro, gato, ventana (the oldest due first), and the session ends with **Session Complete!** showing 5 cards learned.
3. **Confirm the schedule**:
   - **Action**: Tap **Return to Deck**, then tap **Back**. Then close the app completely and reopen it.
   - **Expected Outcome**: **Return to Deck** shows **Nothing due** and **Next review in 2 days** (or 3, depending on the time of day: it is pájaro's due time). Back on **Dashboard**, before and after reopening, the **Due for Review** card shows **Nothing due** and the same next review time.
4. **Check Saved Study Words**:
   - **Action**: Tap **Learn**, scroll to **Saved Study Words** and tap it.
   - **Expected Outcome**: The **Review Due** row at the top reads **None due**. Tapping it opens **Review Due** with **Nothing due** and the next review time.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Spaced review for story deck cards and saved study words. `ReviewScheduler` is one pure SM-2 style type with an injectable clock (Again 10 minutes and reset; Hard x1.2, at least half a day; Good 1 day, 3 days, then x ease; Easy at least 4 days or x ease x1.3). `ReviewSchedule` (SwiftData) holds one record per user, language and normalized lemma, so the same lemma from two stories shares one; `ReviewScheduleDTO` and two `SyncManager` steps (pull and merge, then push) sync it with `review_schedules`. `GameSessionViewModel` reports the first grade each scheduled card gets in a Flashcards or Story Mode session, and orders such sessions due first, then new, then the rest; `SmartSessionManager` still orders within the session. The Dashboard shows **Due for Review** and Saved Study Words shows **Review Due**; both open `ReviewDueView`, which builds due cards with `ReviewDeckBuilder` (saved words first, then story decks the learner studied, remembered as `StudiedStoryDeck` and rebuilt from the current package) and shows when the next card is due. Counts and sessions cover the learner's current language. Main files: `ReviewScheduler.swift`, `ReviewSchedule.swift`, `ReviewScheduleManager.swift`, `ReviewDeckBuilder.swift`, `ReviewDueView.swift`, `GameSessionViewModel.swift`, `GameView.swift`, `SyncManager.swift`, `SavedStudyWordsView.swift`, `DashboardView.swift`. Backend migration `20261231150000_create_review_schedules.sql` in `LearnCI_Backend`. Architecture `02-FLASHCARDS-REVIEW.md` and `data-sync.md` updated. Compatibility: follows `pre-release`; new data only, existing saved words start unscheduled.
- **Gates passed**: Tasks 2.3.1-2.3.9 done. `./scripts/sync-contracts.sh` ok. `xcodebuild test -only-testing:LearnCITests` passed. `./govern.py lint-docs` zero drift. Self-audit: diff touched only intended files (the unrelated Epic 3 documents and Xcode user data in the working tree were left out of the commit); no debug output added. Edge cases: no due cards (screen says Nothing due and when the next is; unit test for the summary), offline grading (`record` only writes locally; a failed push leaves the record unsynced for the next sync), a deleted saved word and an unpublished story (not counted, schedule kept; tests), two devices grading one word (the later review wins; merge tests), leaving a session early (grades are saved on tap; walked in the simulator: after three of five Easy grades and the X, the screen showed 2 cards due).
- **Test evidence**: `xcodebuild test -only-testing:LearnCITests` → 155 tests, 0 failures (23 new in `ReviewScheduleTests`: each grade, repeated grades in a session, shared lemmas, ordering, unavailable stories, sync merge, payload). Simulator walkthrough on iPhone 17 against the local stack: Dashboard card showed 5 due; cards came mesa, casa, perro, gato, ventana; **Session Complete!**; after the relaunch the card read Nothing due, Next review in 2 days; the stack's `review_schedules` rows read back through the REST API showed the five reviewed words at review count 3, interval 4 days, ease 2.65 and pájaro unchanged. Story decks: studied **The Hidden Clue** (2 cards), graded both Easy, forced their due dates on the stack, relaunched, and the Dashboard showed 2 cards due; the review card for "baile" showed its image, word and sentence audio and sentence rebuilt from the package.
- **Test plan vs actual**: Prerequisites now name the stack, account, story, the six saved words and which are due, and the sign-in and onboarding steps. Step 2: the Dashboard card opens a **Review Due** screen first, so the steps now include **Start Review**, **Next**, **Use Defaults**, **Start**, and name the **Easy, Done** button and the expected card order. Step 3: **Return to Deck** lands on the **Review Due** screen (Nothing due plus the next review time), so the steps go through it before the Dashboard, and the next review time reads "in 2 days" or "in 3 days" by time of day. Step 4: the path now goes through **Learn** and a scroll, and the expected outcome names the **None due** label and the screen it opens.
- **Known gaps / deferred**: The `review_schedules` migration is not applied to production and is uncommitted in `LearnCI_Backend`. Story-deck cards coming due was verified in the simulator by forcing due dates on the local stack, not in the operator walkthrough, which cannot wait for real due dates. Counts and sessions use the learner's current language only, so due cards in another language are not offered until the learner switches. A review session takes at most the card goal chosen in Session Options (it starts at the due count, capped at the default goal); cards beyond it stay due. If two devices push the same word within one sync, the later push wins without comparing review times again. Bundled decks and game results do not affect the schedule, as specified.

- **Reviewed revision**: `7dae62c4e2ec41d6ad3cf3471412aa90bc495123`

### Integration Evidence
- Reviewed revision: `7dae62c4e2ec41d6ad3cf3471412aa90bc495123`
- Integration mode: `ancestry`
- Integration commit: `dbbb386eebf6134cafd07156de0e286ea0ef85f6` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `bash -c "xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests && ./govern.py lint-docs"` — passed: efaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session
DEBUG: Defaulting to .unauthenticated due to nil session

Test session results, code coverage, and logs:
	/Users/alanglass/Library/Developer/Xcode/DerivedData/LearnCI-hcfjrkndmvjsgxedooodealhhoay/Logs/Test/Test-LearnCI-2026.12.31_17-47-25--0500.xcresult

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
  • Epics:         8
  • Stories:       10
Mode:              LINT / CHECK ONLY
================================================================================

================================================================================
Summary: Checked 18 files. Found 0 with template drift.
SUCCESS: All checked files conform to canonical templates.
- Merge authorization: Alan Glass
