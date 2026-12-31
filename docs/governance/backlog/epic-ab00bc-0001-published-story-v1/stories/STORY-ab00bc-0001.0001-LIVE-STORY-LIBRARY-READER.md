---
id: "STORY-ab00bc-0001.0001"
epic_id: "EPIC-ab00bc-0001"
title: "Live Story Library, Reader & Listening"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0001-published-story-v1/EPIC-ab00bc-0001-PUBLISHED-STORY-V1.md"
origin_workspace_id: "ab00bc"
release: "R1"
branch: "auto/story-ab00bc-1-1-live-story-library-reader-listen"
target_branch: ""
review_url: ""
---

# Story ab00bc-1.1 — Live Story Library, Reader & Listening

> **Parent Epic:** [Epic ab00bc-1 — Published Story V1 on iOS](../EPIC-ab00bc-0001-PUBLISHED-STORY-V1.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI learner on iOS, I want to browse stories published from LearnCI Studio and read or listen to them so that I can use new stories in the app.

---

## 2. Scope & Technical Requirements
- [x] **Cross-repository dependency**: Requires the `LearnCI_Backend` migration `20261230135800_add_published_package_json_to_stories.sql` on the target Backend. LearnCI Studio Story 3.13 produces the rows and media. Develop and verify against a local Supabase stack; applying the migration to production is a separate, operator-approved step.
- [x] **Contract models**: Add Swift `Codable` models for the full V1 package under `LearnCI/Models/PublishedStory/`, validated against the vendored fixtures. LearnCI Studio's `Contracts` models may be used as a reference and copied; do not reference that repository from the build.
- [x] **Library**: List rows where `published_package_json` is not null and the row is public or owned by the signed-in user. Select only `id`, `user_id`, `pipeline_id`, `title`, `language`, `native_language`, `level`, `remote_cover_path`, `is_public`, `created_at`, `updated_at`, and the book type read from `published_package_json->metadata->>story_type`. Load the full package only when a story is opened. Each card shows the cover, title, language name, CEFR level (`0` = L0, `1`–`6` = A1–C2), book type, and a **Private** label on the owner's private stories. Provide language and book-type filters. Sync summaries into a new SwiftData model through `SyncManager`, replacing the legacy story pull. Remove cached stories that are no longer available. A failed story sync does not stop the remaining sync steps.
- [x] **Loading and validation**: Load the row by ID and validate `published_package_json` before rendering. Check `published_format_version` first so an unsupported version gets its own message. Ignore unknown optional fields and capabilities. A missing, invalid, or unsupported package shows an error that the story cannot be opened, with a way back to the library. Log the row ID and error kind without story content. Never fall back to legacy columns. Cache the last valid package per row and refetch it when `updated_at` changes.
- [x] **Shared adapter**: Provide one adapter that exposes ordered reading pages from `layout.spine`, chapters, scenes, text units, speakers and portraits, images, and audio for the package's target language. Resolve images from the panel or scene, then the chapter, then the cover. Treat IDs as opaque and convert token ranges from Unicode code points.
- [x] **Media**: Resolve package paths of the form `<bucket>/<object key>` against the configured Backend's public storage URL. Accept only the configured media bucket (default `audio-stories`) and reject traversal segments. Resolve the library's `remote_cover_path` inside that same bucket. A missing or failed image or audio file shows a placeholder or message and leaves the text readable. Cache downloaded audio by its `content_hash`.
- [x] **Reader**: Render front matter, prologue, chapter intros, scenes, epilogue, and back matter in `layout.spine` order. Join text units into paragraphs using `paragraph_start`, label dialogue with the speaker, and let the learner show or hide native-language translations. Skip `vocabulary` and `quiz` spine entries until the study Story. Every book type opens in this shared reader; Audio Stories open on listening. Opening a story shows an overview with its cover, description, and **Read** and **Listen** actions.
- [x] **Listening**: Play continuously in reading order: the intro track for a chapter intro, then the chapter track, or else scene tracks, or else ordered spoken-unit clips. Play sound cues at their anchors only when playing individual clips. Highlight the active text unit, and the active word when `word_timings` exist, using track `offsets`. Let the learner play one text unit from its clip. Hide listening controls when the package has no recorded audio. Support play, pause, and previous and next section, and keep audio playing in the background with lock-screen controls.
- [x] **Remove legacy stories**: Delete the legacy `Story` and `StoryChapter` models, `StoryDTO` and `PushStoryDTO`, `StoryReaderDataAdapter`, the legacy readers and study path in `Views/StoryMaker/`, in-app story and video generation (`StoryManager`, `StoryGeneratorView`, `VideoGeneratorSheet`), and their tests. Keep shared components that other features use, such as word lookup and player controls, by moving them out. Bundled flashcard decks, including story-mode decks, stay.
- [x] **Other entry points**: Point Dashboard and Input links at the new library. Hide story resume, story study, and CarPlay story entries until later Stories restore them. Saved study words from legacy stories remain readable, without source audio when it cannot be resolved. Profile actions that refresh stories or clear downloaded media operate on the new cache.
- [x] **Local Backend override**: Read the Supabase URL and public key from `AppConfig`. In Debug builds only, allow launch arguments to point the app at a local Supabase stack. Release builds always use production.
- [x] **Out of scope**: Dedicated book-type readers, saved progress, the guided study path, quizzes, saved words from stories, CarPlay, full-story downloads, and games.
- [x] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md) and the existing look of the story library. Use standard SwiftUI navigation, support Dynamic Type and VoiceOver labels, and hide the tab bar inside the reader.
- [x] **Compatibility stance**: follows project phase (`pre-release`). Replace the legacy story layer. Cached legacy stories and their study state are discarded; accounts, activity history, podcasts, and saved words are kept.
- [x] **Invariants**: Use `@Observable` managers and keep DTOs separate from SwiftData models. Do not read `story_pipeline`, call AI services for stories, or add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 1.1.1**: Add contract models, validation, and the shared adapter.
- [x] **Task 1.1.2**: Add the summary model and sync, and the package and media caches.
- [x] **Task 1.1.3**: Build the library, overview, and shared reader.
- [x] **Task 1.1.4**: Build synchronized playback with background audio.
- [x] **Task 1.1.5**: Remove the legacy story layer and rewire Dashboard, Learn, saved words, Profile, the mini player, and CarPlay.
- [x] **Task 1.1.6**: Add the Debug-only Backend override.
- [x] **Task 1.1.7**: Add unit tests for all six fixtures, invalid and unsupported packages, Unicode ranges, media paths, playback order, highlighting, and sync isolation.
- [x] **Task 1.1.8**: Prepare a local Supabase stack in a temporary directory from a schema-only copy of the tables the app needs, plus the package migration, a test user, and a public `audio-stories` bucket. Seed it with a package and media published by LearnCI Studio, one legacy row, and one row whose package is invalid. Verify the flow in the simulator.
- [x] **Task 1.1.9**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 1.1.10**: Documentation reconciliation — create `docs/governance/architecture/01-PUBLISHED-STORIES.md`, add it to that folder's `README.md`, and update `AGENTS.md` and `agent-os/standards/data-sync.md` where they describe the legacy story DTOs.
- [x] **Task 1.1.11**: Session handoff — record delivery evidence in Section 6.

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
- [x] **Edge Cases & Error Handling**: Verify an empty library, loss of network, a story unpublished after sync, an invalid package, missing media, a story without audio, and upgrading over an install that has cached legacy stories.
- [x] **State & Resource Teardown**: Confirm story audio and podcast audio do not play over each other and that observers are released.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- The **LearnCI Story 1.1** simulator is open in Device Hub, running a Debug build signed in as **Tester** and connected to a local test Backend. The implementing agent leaves both running. Keep the app running during the walkthrough, because relaunching it from its icon connects to production.
- The Backend holds **what a fun weekend** (public, with cover and recorded audio), **Le Marché** (private to the test learner, no audio), **Broken Package** (public, invalid content), and **Legacy Story** (no published package), and **Someone Else's Private Story** (owned by another account).

### Step-by-Step Verification Flow
1. **Open the library**:
   - **Action**: Tap **Input**, then **Stories**.
   - **Expected Outcome**: **what a fun weekend** (Story Book, Spanish, A2), **Le Marché** (Dialog Story, French, A1), and **Broken Package** (Story Book, Spanish, A2) appear in that order with covers. Only **Le Marché** is labeled **Private**. **Legacy Story** and **Someone Else's Private Story** are absent.
2. **Read a story**:
   - **Action**: Tap **what a fun weekend**, tap **Read** on the overview, and tap the **Show Translations** icon (the two speech bubbles left of the list icon at the top right).
   - **Expected Outcome**: The overview shows the cover, description, **Read**, and **Listen**. In the reader the tab bar is hidden and the story opens at **About This Book** with its cover image. The icon turns blue and English translations appear in gray below the Spanish text.
3. **Listen along**:
   - **Action**: Tap the pink **Play** button at the bottom right, listen for a few seconds, go to the Home Screen with the Device Hub Home control, wait a few seconds, and tap the **LearnCI** icon.
   - **Expected Outcome**: Recorded audio plays, the active line is highlighted in yellow with the spoken word in orange, and the button changes to **Pause**. Audio continues on the Home Screen, and on return the highlight has moved further along.
4. **Check the error screen**:
   - **Action**: Tap **Pause**, tap the back arrow at the top left twice to reach the library, tap **Broken Package**, then tap **Back to Library**.
   - **Expected Outcome**: **This Story Can't Be Opened** appears with the message "This story's content is incomplete or damaged." The button returns to the library.
5. **Check the rest of the app**:
   - **Action**: Tap **Dashboard**, then **Learn**.
   - **Expected Outcome**: Both tabs load without errors. Dashboard shows a **Stories** card subtitled **Read & Listen**. On Learn, **Continue Listening** mentions only podcasts and videos. Neither tab shows legacy story entries.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-30`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: The legacy story layer is replaced by a read-only Published Story V1 client, described in [`01-PUBLISHED-STORIES.md`](../../../architecture/01-PUBLISHED-STORIES.md).
  - `LearnCI/Models/PublishedStory/`: full V1 models, validator, `PublishedStoryAdapter`, playback plan, media resolver, DTOs, and the `PublishedStorySummary` SwiftData model.
  - `LearnCI/Managers/PublishedStory*.swift`: library sync through `SyncManager`, package and media caches, and `PublishedStoryPlayer`, which shares audio focus and lock-screen commands with `AudioManager`.
  - `LearnCI/Views/PublishedStory/`: library with filters, overview, shared reader, and player bar. Dashboard, Input, Profile, saved words, Learn, CarPlay, and the mini player were rewired.
  - `AppConfig` accepts `-supabaseURL`, `-supabaseKey`, and `-supabaseMediaBucket` in Debug builds only.
  - `AudioPlayerBar` and `WordLookupSheet` moved to `Views/Components/`. A missing `import SwiftData` in `LearningCardFrontView.swift`, which broke the build before this Story, was added.
- **Gates passed**: `./scripts/sync-contracts.sh` succeeded with no changes. The `LearnCITests` suite passed. `./govern.py lint-docs` reported zero drift. The AI Self-Audit covered diff hygiene, docs, edge cases, and audio teardown.
- **Test evidence**:
  - `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: 32 tests, 0 failures. 28 are new and cover the six fixtures, invalid and unsupported packages, Unicode ranges, media paths, playback order, highlighting, audio focus, caching, and sync isolation.
  - Simulator walkthrough against a local Supabase stack (`/tmp/learnci-ios-1-1`, port 57321) seeded with a LearnCI Studio package and its 119 media files: library, filters, overview, translations, playback and highlighting, section jumps, single-line playback, background audio, mini player, Audio Story opening on listening, hidden controls without audio, and accessibility text sizes.
  - Edge cases in the simulator: empty library, unreachable Backend (saved list and cached story still open), story unpublished after sync, invalid package, and missing images and audio.
  - Upgrade: installing over the previous build dropped cached `Story` and `StoryStudyState` rows and kept activity, podcast, and saved-word rows.
- **Test plan vs actual**: Prerequisites name the simulator and seeded titles, as planned. Step 1 lists the exact titles and badges. Steps 2 and 3 describe where the icon-only translation and play controls are and what the highlight looks like. Step 4 was added to cover the invalid-package error. The former step 4 is now step 5 and mentions the Dashboard **Stories** card. Before operator review: Prerequisites name Device Hub, the **Tester** account, the relaunch caveat, and the other account's private story that was also seeded. Step 1 adds that hidden story, the list order, and the **Broken Package** badges. Step 2 adds the overview and the icon's appearance. Step 3 names the Device Hub Home control and how to see that playback continued. Step 4 names the back arrow and the error text. Step 5 gives concrete signs that legacy entries are gone.
- **Known gaps / deferred**:
  - The `published_package_json` migration was applied to production on 2026-12-30 with operator approval. The production library stays empty until a story is published there from LearnCI Studio.
  - The local Supabase stack and simulator were left running for verification. Relaunch with `/tmp/learnci-ios-1-1/launch.sh`; stop the stack afterward with `supabase stop --no-backup` in `/tmp/learnci-ios-1-1/backend`.
  - Lock-screen commands and exclusive audio focus were checked through code and unit tests; the simulator has no lock-screen player.
  - Only images with a `storage_path` or `cover_art_path` are shown; bare `url` fields are ignored.
  - A persisted playback queue that held a legacy story item is dropped once on upgrade.
- **Next story guidance**: For Story ab00bc-1.2, stop skipping `.quiz` entries in `PublishedStoryAdapter` and read `package.learningManifest.questions`. Tests read fixtures through `PublishedStoryFixture`.

- **Reviewed revision**: `e04a2a45f2eacfd9f4d3f30fd1d782ff0dfc8adb`

### Integration Evidence
- Reviewed revision: `e04a2a45f2eacfd9f4d3f30fd1d782ff0dfc8adb`
- Integration mode: `ancestry`
- Integration commit: `b07d9bb323d2095184a62242d6f094d53ba7b6d4` on `claude/dreamy-goldberg-wj5h22` (target resolved from Release R1)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -quiet -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests -resultBundlePath /tmp/learnci-closeout-1-1.xcresult` — passed: 32 tests, 0 failures
- Merge authorization: Alan Glass
