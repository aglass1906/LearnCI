# AGENTS.md

This file provides system context and operational guidance for AI coding agents (Antigravity, Codex, Claude, Cursor, Windsurf) working in the **LearnCI** repository.

---

## 1. Agent OS Context Index & Standards

LearnCI follows the **Agent OS** standard for context management. Prior to undertaking non-trivial code modifications, review the domain standards listed in [agent-os/standards/index.yml](agent-os/standards/index.yml):

- 📱 [SwiftUI & State Management](agent-os/standards/ios-swiftui.md) — `@Observable` state, `LearnCIApp.swift` schema, `.environment()` injection.
- 💾 [Dual Persistence & Supabase Sync](agent-os/standards/data-sync.md) — SwiftData local model rules, Supabase PostgreSQL, DTO contracts (`PublishedStorySummaryDTO`), Storage paths.
- 🎮 [Game Session Lifecycle & Specs](agent-os/standards/game-engine.md) — 7-stage game lifecycle, universal vs game-specific config, `GameSessionViewModel`.
- 🤖 [AI Content Generation Pipeline](agent-os/standards/ai-pipeline.md) — Python scripts in `scripts/`, OpenAI GPT/TTS, ElevenLabs dramatized audio, Whisper timestamps, Google Veo.
- 🛠️ [Build, CLI & Testing Standards](agent-os/standards/testing-build.md) — `xcodebuild` CLI flags, simulator destinations, and verification requirements.

---

## 2. Project Overview

**LearnCI** is an iOS language learning application built with Swift and SwiftUI. It features AI-generated stories with dramatized multi-voice audio, cinematic video, word-by-word synchronized highlighting, interactive reading/quiz sessions, and 7 vocabulary game types.

Backend services use **Supabase** (Authentication, PostgreSQL Database, Storage) alongside **OpenAI**, **ElevenLabs**, and **Google Veo** APIs.

### Production Database Operations

- All Supabase PostgreSQL schema migrations and Edge Functions are canonically managed in **`LearnCI_Backend`**. Do not author new migrations directly within `LearnCI`.
- Prefer the Supabase MCP tools for direct SQL and schema inspection when available.
- When applying schema changes, perform them from `LearnCI_Backend/supabase/migrations/`.
- Verify the linked project ref is `vuygqrbludhuywupcbma`. Never repair, revert, reset, or broaden production migration history without explicit user approval.

---

## 3. Build & Verification Commands

This is an Xcode project — CLI build and test commands must be run from the repository root:

```bash
# Build iOS App via CLI
xcodebuild build -project LearnCI.xcodeproj -scheme LearnCI -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17'

# Run Unit Tests via CLI
xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Local secrets

- `YOUTUBE_API_KEY`: copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` (gitignored). `Info.plist` reads it via `$(YOUTUBE_API_KEY)`.
- `SUPABASE_ACCESS_TOKEN`: export in your shell; `.mcp.json` and `.codex/config.toml` read it from the environment. Never commit tokens.

---

## 4. Key Architecture Patterns

- **`@Observable` Macro**: All managers use `@Observable` (never `@Published` / `ObservableObject`).
- **Environment Injection**: Managers are instantiated in `LearnCIApp.swift` and passed via `.environment()`.
- **DTO Separation**: Never pass SwiftData models directly to Supabase client APIs. Published stories are read-only: use `PublishedStorySummaryDTO` for the library and `PublishedStoryPackageDTO` for one package. See [Published Stories architecture](docs/governance/architecture/01-PUBLISHED-STORIES.md).
- **Game Session State**: 7-stage lifecycle (`GameConfigurationView` $\rightarrow$ `SessionOptionsSheet` $\rightarrow$ `PreGameSummaryView` $\rightarrow$ game view $\rightarrow$ `SessionFinishView`).

---

## 5. Cloud Agent Handoff Protocol

When completing a feature on a cloud agent branch, **always end your final response with a copy-paste git sync block** using the exact branch pushed:

```bash
git fetch origin
git checkout <branch-name>
git pull origin <branch-name>
```

Refer to [Documentation/guides/local-dev.md](Documentation/guides/local-dev.md) for the full local workflow guide.

# LearnCI iOS — AI Coding Assistant & Documentation Governance Guide

Welcome! This document provides core architectural rules and documentation governance guidelines for AI coding assistants working in the **LearnCI iOS** repository.

---

## 1. Work Breakdown Taxonomy (Epic → Story → Task)
All work decomposition strictly follows this hierarchy:
* **Epic**: Major architectural capability or subsystem initiative. Authored at `docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`.
* **Story**: Cohesive vertical slice delivering an independently testable operator/user benefit (e.g. `Story 1.1`). Scoped under its parent Epic. Each Story is authored as an independent machine-readable specification at `docs/governance/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md`.
* **Task**: Concrete engineering work item (1 commit / 1 PR / 1 test file).
* 🚫 **PROHIBITION**: Never use "Slice", "Milestone", or ad-hoc sub-phase labels in roadmaps or status trackers. Always decompose Epics into numbered Stories (`Story X.1`, `Story X.2`), and Stories into concrete Tasks.

---

## 2. Document Scaffolding via `govern.py`
Always use the executable Python CLI to scaffold new documents:
* **New Idea**: `./govern.py new-idea --slug <slug> --title "<Title>"`
* **New PRD**: `./govern.py new-prd --slug <slug> --title "<Title>"`
* **New Epic**: `./govern.py new-epic --slug <slug> --title "<Title>"`
* **New Story**: `./govern.py new-story --epic-id <epic-id> --slug <slug> --title "<Title>" [--type story-issue|story-bug]`; omission uses `story-spec`.
* **New ADR**: `./govern.py new-adr --slug <slug> --title "<Title>"`
* **New Design Spec**: `./govern.py new-design-spec --slug <slug> --title "<Title>"`
* **New UX Design**: `./govern.py new-ux-design --slug <slug> --title "<Title>"`
* **New DESIGN.md** (UX and layout rules): `./govern.py new-design` (creates `DESIGN.md` at the root; never overwrites)
* **New Handoff**: `./govern.py new-handoff --epic-id <epic-id>`
* **New PR / Completion Report**: `./govern.py new-pr --slug <slug> --title "<Title>"`
* Numbered scaffold commands allocate the next ID by scanning current documentation and reachable Git history, including removed filenames. They fail on unreadable/shallow history, malformed matching names or exhausted four-digit sequences. Scaffolds create workspace-qualified local working IDs; unqualified shared IDs are canonical for checked-in documents and pull-request references. Retain `origin_workspace_id` when sharing a document. Existing documents remain readable, but explicit ID arguments are not accepted by the pre-release scaffold CLI.
  Example: local `STORY-ebe3ae-0005.0006` maps to shared `STORY-0005.0006`; both represent one document identity.
* There is no dedicated CLI command to convert a local file, its frontmatter, and its references to the shared form. `migrate-document-ids` normalizes legacy names toward the local working form; it is not a publishing or conversion command.
* **Sync Tracker**: `./govern.py sync-status` (regenerates `docs/governance/STATUS.md` from the Story specs; never hand-edit it)
* **Rebuild Dashboard**: `./govern.py dashboard` (rebuilds `docs/governance/dashboard/status-dashboard.html`)
* **Audit Docs**: `./govern.py lint-docs` (audits active specs against canonical templates)
* **Reconcile Docs**: `./govern.py sync-docs` (auto-aligns specs with templates non-destructively)
* **Edit Governed Facts**: use the matching `./govern.py set-*` or `verify-story` command (validated, never commits); use `./govern.py dashboard-edit` for browser controls

---

## 3. Directory Placement Rules
* **Ownership roots**: `.governance` records `engine_dir` for framework code, templates, dashboard source and framework guides separately from `project_docs_dir` for authored project documents and generated views. Fresh installs use `governance` and `docs/governance/governance`; use the recorded paths when customized.
* **Idea Scratchpads**: Local `docs/governance/ideas/IDEA-<workspace>-####-<slug>.md`; shared `docs/governance/ideas/IDEA-####-<slug>.md`.
* **Product Requirements (PRDs)**: Local `docs/governance/product/PRD-<workspace>-####-<slug>.md`; shared `docs/governance/product/PRD-####-<slug>.md`.
* **Backlog, Epics & Stories**: Local `docs/governance/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md` and `stories/STORY-<workspace>-####.####-<SLUG>.md`; shared `docs/governance/backlog/epic-####-<slug>/EPIC-####-<SLUG>.md` and `stories/STORY-####.####-<SLUG>.md`.
* **Architecture Specifications**: `docs/governance/architecture/XX-NAME.md`
* **Design Specs**: Local `docs/governance/design-specs/SPEC-<workspace>-####-<slug>.md`; shared `docs/governance/design-specs/SPEC-####-<slug>.md`. UX designs use the corresponding `UX` prefix.
* **Architecture Decision Records**: Local `docs/governance/adr/ADR-<workspace>-####-<slug>.md`; shared `docs/governance/adr/ADR-####-<slug>.md`.
* **Session Handoffs**: Local `docs/governance/history/handoffs/HANDOFF-<workspace>-####-<slug>.md`; shared `HANDOFF-####-<slug>.md`.
* **Pull Request Reports**: Local `docs/governance/history/prs/PR-<workspace>-####-<slug>.md`; shared `PR-####-<slug>.md`.
* **Project design rules**: root `DESIGN.md` (fixed-name singleton)
* **Framework guides**: `<engine_dir>/guides/`; project-specific guides stay under `<project_docs_dir>/user-guides/`.
* 🚫 **PROHIBITIONS**:
  - NEVER place new `.md` files in the repository root (`/`). Root is reserved for `README.md`, `AGENTS.md`, `DESIGN.md`, and build files.
  - NEVER place new `.md` files directly in `docs/governance/` root (except the generated `docs/governance/STATUS.md`).

---

## 4. Status, Commits & Index Rules
* **Story status is the only hand-edited status.** A Story spec's `status:` frontmatter is the one work-status value you edit. Epic status is derived from its Stories. Generated views are never hand-edited; run `./govern.py sync-status`.
* **Human verification steps**: write an app walkthrough using normal in-app navigation, named controls, concrete inputs, and visible expected results. Use a direct URL only for a condition that cannot be reached through app navigation, and explain why. Do not ask the operator to run commands or perform setup, data preparation, or checks the AI agent can do; list only prerequisites the operator must provide. If there is no application interface, say so and give the simplest practical human verification.
* **Closing a Story**: update sections 5 and 6, add `Test plan vs actual`, run `./govern.py set-story-status --story X.Y --status in_review`, then `./govern.py sync-status` and `./govern.py lint-docs`, and stop for operator verification. Only after the operator says they verified that Story may an agent run `./govern.py verify-story --story X.Y --by "<operator name>"`; a pass moves it to `closing`, never to `completed`. Completion requires integration on the effective target and passing integrated checks via `./govern.py complete-story`. A close-out prompt copied and sent by the operator is explicit integration authorization; agents do not ask again. Agents must not merge without explicit operator authorization.
* **Changing governed facts**: use the `./govern.py set-*` commands instead of hand-editing frontmatter, header lines and README rows. They validate, keep files in agreement and never commit. `./govern.py dashboard-edit` offers the same edits as dashboard controls.
* **UI work follows `DESIGN.md`**: when a Story adds or changes a page, screen or component, and `DESIGN.md` exists, read it first, follow it, and link it (and the Story's `design_spec`) from the Story. Record a decision in `DESIGN.md` only when it establishes a reusable, project-wide UI rule that is not already covered; keep feature-specific decisions and rationale in the Story or design spec. Projects with no UI may leave `DESIGN.md` as a stub or not have one.
* **Commit trailer**: every commit for a Story ends with a `Story: X.Y` trailer (comma-separate multiple Stories). Commit lists are derived from `git log`, never pasted into docs. A commit that only creates or edits planning documents still carries the trailer; `./govern.py lint-docs` does not treat it as implementation.
* **Folder indexes**: when you create or modify a document in `docs/governance/<category>/`, its row in that folder's `README.md` is added for you by the `./govern.py new-*` scaffold commands (a stub: improve its Summary); add or update the row yourself when you edit a document or create one by hand.

---

## 5. Lifecycle Phase
Read `lifecycle_phase` from `.governance` before you change a schema, API, file format or persisted data. It says whether anyone depends on today's behavior. Set it with `./govern.py set-lifecycle-phase --phase <phase>`; if it is missing, ask the operator instead of assuming.
* **`pre-release`**: no users and no data worth keeping. Break freely, replace rather than patch, delete the old code in the same change. Add no shims, fallbacks to old behavior, deprecation flags or data migrations.
* **`beta`**: a few known users. Breaking changes are allowed but announced; migrations are cheap and one-shot; no long-lived compatibility layers.
* **`live`**: real users and data. Any change to a persisted or public contract needs backward compatibility, a migration, a deprecation window and a rollback plan.
* **`maintenance`**: as `live`, and prefer fixes over change.
* Legacy handling is not banned in `pre-release`: a Story may carry an explicit, justified exception (for example, migrating the operator's own local data). Say so in your reasoning when you decline to add compatibility code because of the phase.
* Moving the project to `live` is a recorded decision: write an ADR (`./govern.py new-adr`) when the phase changes to `live`.
