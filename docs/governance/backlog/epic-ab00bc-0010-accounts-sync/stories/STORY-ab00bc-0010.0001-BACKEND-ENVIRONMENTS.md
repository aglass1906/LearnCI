---
id: "STORY-ab00bc-0010.0001"
epic_id: "EPIC-ab00bc-0010"
title: "Backend Environments (DEV, TEST, PROD)"
type: "story-spec"
status: "completed"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0010-accounts-sync/EPIC-ab00bc-0010-ACCOUNTS-SYNC.md"
origin_workspace_id: "ab00bc"
release: "R0"
depends_on:
  - STORY-ab00bc-1.1
branch: "auto/story-ab00bc-10-1-backend-environments-dev-test-pr"
target_branch: "main"
review_url: ""
---

# Story ab00bc-10.1 — Backend Environments (DEV, TEST, PROD)

> **Parent Epic:** [Epic ab00bc-10 — Accounts, Profile & Sync](../EPIC-ab00bc-0010-ACCOUNTS-SYNC.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI developer testing the iOS app, I want to choose the DEV, TEST, or PROD Backend in a Debug build so that I can review stories published to that environment from LearnCI Studio. Today a Debug build reaches another Backend only through launch arguments, forgets the choice on relaunch, and shares its local database with PROD.

---

## 2. Scope & Technical Requirements
- [x] **Dependency**: Builds on `AppConfig.Backend` and the story caches from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md). Matches the environments planned in LearnCI Studio Story 3.35, `STORY-f02a88-0003.0035-PUBLISH-ENVIRONMENTS` in `LearnCI_Mac`, but does not wait for it.
- [x] **Environments file**: Read DEV and TEST from one gitignored JSON file, `Config/BackendEnvironments.json`, bundled only in Debug builds. Commit `Config/BackendEnvironments.example.json` with blank values. The file has an optional `default_environment` and an ordered `environments` list. Each entry has a stable `id` (such as `dev`), a display `name` (such as `DEV`), `supabase_url`, `publishable_key`, and optional `media_bucket` (default `audio-stories`) and `web_portal_url`. PROD is built in from `AppConfig.productionBackend` with `id` `prod` and is always listed last. A missing file leaves PROD as the only environment.

  ```json
  {
    "default_environment": "dev",
    "environments": [
      {
        "id": "dev",
        "name": "DEV",
        "supabase_url": "https://<project>.supabase.co",
        "publishable_key": "",
        "media_bucket": "audio-stories"
      }
    ]
  }
  ```
- [x] **Validation**: An entry with a missing or invalid URL or key stays listed as unavailable, with the reason, and cannot be selected. Reject `sb_secret_` keys and JWTs whose role is `service_role`. Two entries with the same host and port, or an entry that reuses PROD's host, are unavailable. Malformed JSON, a duplicate or empty `id`, the reserved `id` `prod`, or a `default_environment` that names no entry shows a blocking configuration error that names the problem. Never print key values.
- [x] **Active environment**: Resolve one environment at launch, before any manager or store is created, and keep it for the life of the process. Order of precedence: the `-backendEnvironment <id>` launch argument, the saved choice, `default_environment`, then PROD. The launch argument applies to that launch only. If the requested or saved environment is unknown or unavailable, show the picker with an explanation and do not connect to any Backend. Never fall back to PROD silently.
- [x] **Whole-app scope**: Sign-in, sync, the story library, story media, and CarPlay all use the active environment. `AppConfig.webPortalBaseURL` uses the entry's `web_portal_url` when set.
- [x] **Switching**: Show an **Environment** picker on the sign-in screen and in the **Development** section of Profile, listing each environment's name and host. Choosing another environment asks for confirmation, saves the choice, stops audio, and covers the app with a **Reopen LearnCI** screen that names the new environment and offers **Cancel**. The change applies on the next launch, because the Supabase client, the SwiftData container, and shared managers are created once per process. Do not terminate the app programmatically.
- [x] **Indicator**: Show a badge with the active environment's name on the sign-in screen and in the app header whenever more than one environment is configured. Show the name and host in Profile.
- [x] **Separate local data**: Each environment has its own Supabase session, SwiftData store, story package and media caches, downloaded media, persisted playback queue, and `UserDefaults` values that refer to Backend data, such as the podcast session and refresh time. Key non-PROD storage by environment `id` and host, so pointing an `id` at another host starts empty. Switching back restores that environment's session and data. Device preferences and the on-device OpenAI key stay shared. Profile actions that clear data affect only the active environment.
- [x] **Release builds**: Release builds always use PROD. They contain no environments file, picker, badge, or selection logic, and ignore saved choices and launch arguments.
- [x] **Out of scope**: Creating permanent DEV or TEST Backends, editing environments inside the app, reading LearnCI Studio's `publish-environments.json`, switching without relaunching, and environment selection in TestFlight or Release builds.
- [x] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Use a standard SwiftUI `Picker` or `Menu`, a `.confirmationDialog` before switching, and a compact text badge that does not rely on color. Support Dynamic Type and VoiceOver labels.
- [x] **Compatibility stance**: follows project phase (`pre-release`). Replace the `-supabaseURL`, `-supabaseKey`, and `-supabaseMediaBucket` launch arguments and discard the shared `PublishedStories-local` cache. Exception: PROD keeps its existing session key, SwiftData store, and file locations so the operator's account and local data survive.
- [x] **Invariants**: One environment per process. Only publishable or anon keys ship in the app. Use `@Observable` managers injected from `LearnCIApp.swift`. `-uiTesting` runs stay on in-memory storage without network access. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [x] **Task 10.1.1**: Add the environments file format, example file, gitignore entry, Debug-only bundling, validation, and launch-time resolution. Remove the old override arguments.
- [x] **Task 10.1.2**: Separate the session, SwiftData store, caches, downloads, and Backend-related defaults per environment.
- [x] **Task 10.1.3**: Add the picker, confirmation, **Reopen LearnCI** screen, configuration error screen, and indicator badge.
- [x] **Task 10.1.4**: Add unit tests for parsing, validation, secret-key rejection, precedence, unknown selections, storage isolation, and Release behavior.
- [x] **Task 10.1.5**: Prepare two disposable local Supabase stacks named DEV and TEST in a temporary directory, each with the tables the app needs, the package migration, a test user, and one distinctly titled published story. Verify switching in the simulator, and confirm a Release build excludes the environments file. Leave any existing `Config/BackendEnvironments.json` untouched.
- [x] **Task 10.1.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [x] **Task 10.1.7**: Documentation reconciliation — create `docs/governance/architecture/02-BACKEND-ENVIRONMENTS.md`, add it to that folder's `README.md`, and update the Backend override notes in `01-PUBLISHED-STORIES.md` and `agent-os/standards/data-sync.md`.
- [x] **Task 10.1.8**: Session handoff — record delivery evidence in Section 6.

---

## 4. Acceptance Gates & AI Self-Audit

### Automated Verification Gates
- [x] `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`
- [x] `xcodebuild build -project LearnCI.xcodeproj -scheme LearnCI -configuration Release -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO`
- [x] `./govern.py lint-docs`

### AI Self-Audit & Defect Remediation (Mandatory for Code Changes)
> *The AI agent MUST complete this audit and resolve all issues prior to setting the story to `in_review` or submitting work. Agents stop at `in_review`. Only an operator verifies into `closing`; completion requires integrated checks and separately authorized integration.*
- [x] **Diff Hygiene**: Inspect `git diff` to verify only intended files/lines were touched. Ensure no leftover debugging statements, temporary prints, or commented-out code.
- [x] **Defect & Regression Triage**: Investigate and fix any newly failing tests, compilation errors, or linter warnings immediately. Never bypass or silence failing checks.
- [x] **Documentation Reconciliation**: Verify that relevant design specs (`docs/governance/design-specs`) and architecture docs (`docs/governance/architecture`) were updated to reflect actual shipped behavior, contracts, and flags.
- [x] **Handoff Document Maintenance**: Record test evidence and next-story guidance in Section 6.
- [x] **Edge Cases & Error Handling**: Verify a missing or malformed file, an incomplete entry, a saved environment that was removed, an unreachable Backend, two local Backends on the same host with different ports, and cancelling a switch.
- [x] **State & Resource Teardown**: Confirm audio stops on a switch and that no data, session, or queued sync from one environment reaches another.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- Device Hub is open with the **LearnCI Story 10.1** simulator selected. LearnCI is on the Dashboard, using DEV and signed in as **Dana**, with a **DEV** badge under her name. Leave Device Hub in its current **Physical Size** view.
- DEV (`127.0.0.1:58321`) holds one story, **DEV Story: El Libro Secreto**. TEST (`127.0.0.1:58421`) holds one story, **TEST Story: La Pista Oculta**, and is already signed in as **Tess**.

### Step-by-Step Verification Flow
1. **Check DEV**:
   - **Action**: Tap **Input**, then **Stories**.
   - **Expected Outcome**: A **DEV** badge sits under **Dana** in the header, and the library lists only **DEV Story: El Libro Secreto**.
2. **Switch to TEST**:
   - **Action**: Tap the back arrow to return to Input, tap **Dana** in the header, tap **Environment** under **Development**, choose **TEST**, and tap **Switch to TEST**.
   - **Expected Outcome**: Before the switch, Profile shows **DEV**. The **Host** row shortens `127.0.0.1:58321` to `127.0.0...21`. Opening **Environment** lists DEV, TEST, and PROD with their full hosts: `127.0.0.1:58321`, `127.0.0.1:58421`, and `vuygqrbludhuywupcbma.supabase.co`. After confirming, a **Reopen LearnCI** screen says LearnCI will use TEST (`127.0.0.1:58421`) the next time it opens.
3. **Check TEST**:
   - **Action**: Choose **Controls > App Switcher** in the Device Hub menu bar, swipe the LearnCI card up to close it, tap the **LearnCI** icon on the Home Screen, and tap **Input**, then **Stories**.
   - **Expected Outcome**: The header shows **Tess** with a **TEST** badge and does not ask you to sign in. The library lists only **TEST Story: La Pista Oculta**.
4. **Return to DEV**:
   - **Action**: Tap the back arrow to return to Input, tap **Tess** in the header, tap **Environment**, choose **DEV**, tap **Switch to DEV**, close and reopen the app as in step 3, and tap **Input**, then **Stories**.
   - **Expected Outcome**: The header shows **Dana** with the **DEV** badge without asking you to sign in, and the library lists only **DEV Story: El Libro Secreto**.

### Operator Sign-Off
- [x] **Human Verification Verified By**: `Alan Glass`
- [x] **Verification Date**: `2026-12-31`
- [x] **Outcome**: Pass

---

## 6. Delivery & Evidence
> *Written before setting `status: in_review`. Commits reference this Story with a `Story: X.Y` trailer; the commit list is derived from `git log`, never pasted here. Integrated completion evidence is recorded separately after operator verification.*

- **What shipped**: Debug builds choose one Backend environment per launch, described in [`02-BACKEND-ENVIRONMENTS.md`](../../../architecture/02-BACKEND-ENVIRONMENTS.md).
  - `Config/BackendEnvironments.example.json`, a gitignore entry for `Config/BackendEnvironments.json`, and a **Bundle Backend Environments** build phase that bundles the file in Debug only. `BACKEND_ENVIRONMENTS_FILE` can point that phase at another file.
  - `LearnCI/Backend/`: parsing, validation, launch resolution, the saved choice, `BackendEnvironmentManager`, and `BackendStorage`. `LearnCIApp.swift` resolves the environment before creating managers and the store.
  - `LearnCI/Views/Backend/BackendEnvironmentViews.swift`: badge, Environment menu, confirmation, **Reopen LearnCI** cover, **Choose an Environment**, and **Environment Configuration Error** screens, wired into `AuthView`, `UserHeader`, and `ProfileView`.
  - `AuthManager`, `MediaDownloadManager`, `PlaybackQueueManager`, `YouTubeManager`, `PublishedStoryCaches`, `CachedAsyncImage`, and the podcast session views use per-environment storage.
  - The `-supabaseURL`, `-supabaseKey`, and `-supabaseMediaBucket` arguments and the `PublishedStories-local` cache are removed. PROD keeps its original storage.
- **Gates passed**: The `LearnCITests` suite passed, the Release build succeeded, and `./govern.py lint-docs` reported zero drift. The AI Self-Audit covered diff hygiene, docs, edge cases, audio teardown, and storage isolation.
- **Test evidence**:
  - `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`: 50 tests, 0 failures. The 19 tests in `BackendEnvironmentTests` cover parsing, validation, secret-key rejection, precedence, unknown selections, switching and cancelling, storage isolation, and Release behavior. They replace the old override test.
  - `xcodebuild build -project LearnCI.xcodeproj -scheme LearnCI -configuration Release -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO`: succeeded. With `Config/BackendEnvironments.json` present, the Debug app contained it and the Release app did not. The Release binary has no selection, picker, or badge code.
  - Simulator walkthrough against two local Supabase stacks (`/tmp/learnci-ios-10-1`, ports 58321 and 58421) that share the same user and story IDs: switching from the sign-in screen and Profile, cancelling, audio stopping on a switch, TEST starting signed out, each library showing only its own story, and DEV restoring its session and data. Each environment wrote to its own store and cache directories.
  - Edge cases in the simulator: malformed file, missing file with a saved choice, removed saved environment, incomplete entry disabled in the menu, `-backendEnvironment` applying to one launch, unreachable Backend (cached TEST library still shown), and accessibility text sizes.
- **Test plan vs actual**: Prerequisites name the simulator in Device Hub, the accounts, hosts, and exact titles. They now say Device Hub is already open on that simulator and ask the operator to leave it in Physical Size, because that is the view prepared for this walkthrough. Step 1 says the badge sits under the name, where it moved so the header fits. Step 2 adds the back arrow from the story library, names the account and the **Switch to TEST** button, and says the Profile host is shortened to `127.0.0...21` in this view while the Environment menu shows the full hosts. Step 3 names the Device Hub **Controls > App Switcher** command, the TEST account, and that TEST opens already signed in. Step 4 adds the same back arrow before returning to DEV.
- **Known gaps / deferred**:
  - The local stacks and simulator were left running. The verification build bundles `/tmp/learnci-ios-10-1/BackendEnvironments.json`; no `Config/BackendEnvironments.json` existed and none was left behind, so a normal rebuild has only PROD. Reinstall with `/tmp/learnci-ios-10-1/launch.sh` and remove the stacks with `/tmp/learnci-ios-10-1/stop.sh`.
  - CarPlay reads the active environment's store and queue; this was checked in code only.
  - On a first sign-in in a new environment, onboarding appears before the profile syncs and can overwrite the remote profile. This predates the Story.
- **Next story guidance**: Put new Backend-related `UserDefaults` values in `BackendStorage.currentDefaults` and new files under `BackendStorage.current`. The disposable stacks are a ready place to work on sync isolation.


- **Reviewed revision**: `903e913733a3d7fc546f3b3e9eaac60e07066c8c`

### Integration Evidence
- Reviewed revision: `903e913733a3d7fc546f3b3e9eaac60e07066c8c`
- Integration mode: `ancestry`
- Integration commit: `8a4d30675634ac1b08527fa1fa7a374ec1c6dde8` on `main` (target resolved from Story override)
- Integration evidence: Reviewed revision is an ancestor of the integration commit.
- Final checks: `xcodebuild test -quiet -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests -resultBundlePath /tmp/learnci-closeout-10-1.xcresult` — passed:    let lookupText = word.trimmingCharacters(in: .whitespacesAndNewlines)
502 |         let languageName = Language(rawValue: languageCode)?.displayName ?? languageCode
    |                                                              `- warning: main actor-isolated property 'displayName' cannot be accessed from outside of the actor; this is an error in the Swift 6 language mode
503 |         var prompt = """
504 |         Analyze the \(languageName) study word or phrase "\(lookupText)" for a language learner. Return JSON with string keys: translation, lemma, partOfSpeech, level, verbTense, grammarNotes. Use CEFR-style level labels when possible. Leave verbTense empty unless this is a conjugated verb form. Keep grammarNotes under 18 words.

[#ActorIsolatedCall]: <https://docs.swift.org/compiler/documentation/diagnostics/actor-isolated-call>
[#DeprecatedDeclaration]: <https://docs.swift.org/compiler/documentation/diagnostics/deprecated-declaration>
note: Run script build phase 'Bundle Backend Environments' will be run during every build because the option to run the script phase "Based on dependency analysis" is unchecked. (in target 'LearnCI' from project 'LearnCI')
Testing started
- Merge authorization: Alan Glass
