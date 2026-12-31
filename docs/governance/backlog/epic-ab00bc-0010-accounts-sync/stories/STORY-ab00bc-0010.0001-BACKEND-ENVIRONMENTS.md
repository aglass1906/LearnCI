---
id: "STORY-ab00bc-0010.0001"
epic_id: "EPIC-ab00bc-0010"
title: "Backend Environments (DEV, TEST, PROD)"
type: "story-spec"
status: "planned"
surfaces:
  - ios
parent_epic: "docs/governance/backlog/epic-ab00bc-0010-accounts-sync/EPIC-ab00bc-0010-ACCOUNTS-SYNC.md"
origin_workspace_id: "ab00bc"
release: "R0"
depends_on:
  - STORY-ab00bc-1.1
---

# Story ab00bc-10.1 — Backend Environments (DEV, TEST, PROD)

> **Parent Epic:** [Epic ab00bc-10 — Accounts, Profile & Sync](../EPIC-ab00bc-0010-ACCOUNTS-SYNC.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/governance/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
As a LearnCI developer testing the iOS app, I want to choose the DEV, TEST, or PROD Backend in a Debug build so that I can review stories published to that environment from LearnCI Studio. Today a Debug build reaches another Backend only through launch arguments, forgets the choice on relaunch, and shares its local database with PROD.

---

## 2. Scope & Technical Requirements
- [ ] **Dependency**: Builds on `AppConfig.Backend` and the story caches from [Story ab00bc-1.1](../../epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md). Matches the environments planned in LearnCI Studio Story 3.35, `STORY-f02a88-0003.0035-PUBLISH-ENVIRONMENTS` in `LearnCI_Mac`, but does not wait for it.
- [ ] **Environments file**: Read DEV and TEST from one gitignored JSON file, `Config/BackendEnvironments.json`, bundled only in Debug builds. Commit `Config/BackendEnvironments.example.json` with blank values. The file has an optional `default_environment` and an ordered `environments` list. Each entry has a stable `id` (such as `dev`), a display `name` (such as `DEV`), `supabase_url`, `publishable_key`, and optional `media_bucket` (default `audio-stories`) and `web_portal_url`. PROD is built in from `AppConfig.productionBackend` with `id` `prod` and is always listed last. A missing file leaves PROD as the only environment.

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
- [ ] **Validation**: An entry with a missing or invalid URL or key stays listed as unavailable, with the reason, and cannot be selected. Reject `sb_secret_` keys and JWTs whose role is `service_role`. Two entries with the same host and port, or an entry that reuses PROD's host, are unavailable. Malformed JSON, a duplicate or empty `id`, the reserved `id` `prod`, or a `default_environment` that names no entry shows a blocking configuration error that names the problem. Never print key values.
- [ ] **Active environment**: Resolve one environment at launch, before any manager or store is created, and keep it for the life of the process. Order of precedence: the `-backendEnvironment <id>` launch argument, the saved choice, `default_environment`, then PROD. The launch argument applies to that launch only. If the requested or saved environment is unknown or unavailable, show the picker with an explanation and do not connect to any Backend. Never fall back to PROD silently.
- [ ] **Whole-app scope**: Sign-in, sync, the story library, story media, and CarPlay all use the active environment. `AppConfig.webPortalBaseURL` uses the entry's `web_portal_url` when set.
- [ ] **Switching**: Show an **Environment** picker on the sign-in screen and in the **Development** section of Profile, listing each environment's name and host. Choosing another environment asks for confirmation, saves the choice, stops audio, and covers the app with a **Reopen LearnCI** screen that names the new environment and offers **Cancel**. The change applies on the next launch, because the Supabase client, the SwiftData container, and shared managers are created once per process. Do not terminate the app programmatically.
- [ ] **Indicator**: Show a badge with the active environment's name on the sign-in screen and in the app header whenever more than one environment is configured. Show the name and host in Profile.
- [ ] **Separate local data**: Each environment has its own Supabase session, SwiftData store, story package and media caches, downloaded media, persisted playback queue, and `UserDefaults` values that refer to Backend data, such as the podcast session and refresh time. Key non-PROD storage by environment `id` and host, so pointing an `id` at another host starts empty. Switching back restores that environment's session and data. Device preferences and the on-device OpenAI key stay shared. Profile actions that clear data affect only the active environment.
- [ ] **Release builds**: Release builds always use PROD. They contain no environments file, picker, badge, or selection logic, and ignore saved choices and launch arguments.
- [ ] **Out of scope**: Creating permanent DEV or TEST Backends, editing environments inside the app, reading LearnCI Studio's `publish-environments.json`, switching without relaunching, and environment selection in TestFlight or Release builds.
- [ ] **UI pattern**: Follow [`agent-os/standards/ios-swiftui.md`](../../../../../agent-os/standards/ios-swiftui.md). Use a standard SwiftUI `Picker` or `Menu`, a `.confirmationDialog` before switching, and a compact text badge that does not rely on color. Support Dynamic Type and VoiceOver labels.
- [ ] **Compatibility stance**: follows project phase (`pre-release`). Replace the `-supabaseURL`, `-supabaseKey`, and `-supabaseMediaBucket` launch arguments and discard the shared `PublishedStories-local` cache. Exception: PROD keeps its existing session key, SwiftData store, and file locations so the operator's account and local data survive.
- [ ] **Invariants**: One environment per process. Only publishable or anon keys ship in the app. Use `@Observable` managers injected from `LearnCIApp.swift`. `-uiTesting` runs stay on in-memory storage without network access. Do not add migrations in this repository.

---

## 3. Atomic Tasks
- [ ] **Task 10.1.1**: Add the environments file format, example file, gitignore entry, Debug-only bundling, validation, and launch-time resolution. Remove the old override arguments.
- [ ] **Task 10.1.2**: Separate the session, SwiftData store, caches, downloads, and Backend-related defaults per environment.
- [ ] **Task 10.1.3**: Add the picker, confirmation, **Reopen LearnCI** screen, configuration error screen, and indicator badge.
- [ ] **Task 10.1.4**: Add unit tests for parsing, validation, secret-key rejection, precedence, unknown selections, storage isolation, and Release behavior.
- [ ] **Task 10.1.5**: Prepare two disposable local Supabase stacks named DEV and TEST in a temporary directory, each with the tables the app needs, the package migration, a test user, and one distinctly titled published story. Verify switching in the simulator, and confirm a Release build excludes the environments file. Leave any existing `Config/BackendEnvironments.json` untouched.
- [ ] **Task 10.1.6**: Reconcile Section 5 and record `Test plan vs actual` in Section 6.
- [ ] **Task 10.1.7**: Documentation reconciliation — create `docs/governance/architecture/02-BACKEND-ENVIRONMENTS.md`, add it to that folder's `README.md`, and update the Backend override notes in `01-PUBLISHED-STORIES.md` and `agent-os/standards/data-sync.md`.
- [ ] **Task 10.1.8**: Session handoff — record delivery evidence in Section 6.

---

## 4. Acceptance Gates & AI Self-Audit

### Automated Verification Gates
- [ ] `xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests`
- [ ] `xcodebuild build -project LearnCI.xcodeproj -scheme LearnCI -configuration Release -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO`
- [ ] `./govern.py lint-docs`

### AI Self-Audit & Defect Remediation (Mandatory for Code Changes)
> *The AI agent MUST complete this audit and resolve all issues prior to setting the story to `in_review` or submitting work. Agents stop at `in_review`. Only an operator verifies into `closing`; completion requires integrated checks and separately authorized integration.*
- [ ] **Diff Hygiene**: Inspect `git diff` to verify only intended files/lines were touched. Ensure no leftover debugging statements, temporary prints, or commented-out code.
- [ ] **Defect & Regression Triage**: Investigate and fix any newly failing tests, compilation errors, or linter warnings immediately. Never bypass or silence failing checks.
- [ ] **Documentation Reconciliation**: Verify that relevant design specs (`docs/governance/design-specs`) and architecture docs (`docs/governance/architecture`) were updated to reflect actual shipped behavior, contracts, and flags.
- [ ] **Handoff Document Maintenance**: Record test evidence and next-story guidance in Section 6.
- [ ] **Edge Cases & Error Handling**: Verify a missing or malformed file, an incomplete entry, a saved environment that was removed, an unreachable Backend, two local Backends on the same host with different ports, and cancelling a switch.
- [ ] **State & Resource Teardown**: Confirm audio stops on a switch and that no data, session, or queued sync from one environment reaches another.

---

## 5. Human Verification Procedure (Step-by-Step)
> *Required for any functional, visual, or interactive change. Write an operator walkthrough of shipped behavior. `./govern.py set-story-status --story X.Y --status in_review` requires concrete Action and Expected Outcome steps. Operator verification enters Close-out; completion is separately gated by `./govern.py complete-story` after integration and successful final checks.*

### Prerequisites
- A Debug build in the simulator, open on DEV and signed in. DEV and TEST each point at a disposable local Backend with its own test account and one published story, and both accounts are already signed in. Before review, the implementing agent fills in the exact titles.

### Step-by-Step Verification Flow
1. **Check DEV**:
   - **Action**: Tap **Input**, then **Stories**.
   - **Expected Outcome**: The header shows a **DEV** badge and the library lists only the DEV story.
2. **Switch to TEST**:
   - **Action**: Tap your name in the header, open **Environment** under **Development**, choose **TEST**, and confirm.
   - **Expected Outcome**: A **Reopen LearnCI** screen says the app will use TEST.
3. **Check TEST**:
   - **Action**: Close LearnCI from the app switcher, reopen it, and tap **Input**, then **Stories**.
   - **Expected Outcome**: The header shows a **TEST** badge and the library lists only the TEST story.
4. **Return to DEV**:
   - **Action**: Switch back to **DEV** the same way and reopen the app.
   - **Expected Outcome**: The **DEV** badge is back, the DEV account is still signed in, and the library lists the DEV story.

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
