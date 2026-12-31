# Dual Persistence & Supabase Sync Standard

**Scope:** Local SwiftData persistence, remote Supabase PostgreSQL database, and Supabase Storage asset management.

---

## 1. Two-Layer Persistence Architecture

- **Local Layer (SwiftData)**: Acts as the local source of truth for user activity, offline playback, and local UI state.
- **Remote Layer (Supabase PostgreSQL)**: Stores synchronized user state, story catalogs, and media references.
- **Sync Orchestrator (`SyncManager`)**: Handles bidirectional synchronization between SwiftData and Supabase.

---

## 2. DTO Sync Contracts (Crucial Safety Rule)

- **NEVER** pass SwiftData models directly to Supabase client calls.
- **Always use explicit DTOs** for network payloads:
  - `PublishedStorySummaryDTO`: Library columns pulled from `stories` into the `PublishedStorySummary` SwiftData model.
  - `PublishedStoryRevisionDTO`: The `updated_at` of one row, used to decide whether a cached package is current.
  - `PublishedStoryPackageDTO`: One row's `published_package_json`, fetched only when a story is opened.
  - `ReviewScheduleDTO`: One spaced review schedule per user, language and normalized lemma, synced with `review_schedules`. `SyncManager` pulls and merges before it pushes: the later `last_reviewed_at` wins, a tie goes to the server, and pushes upsert on `user_id,language_code,lemma_key`. The table and its owner-only policies are a migration in `LearnCI_Backend`. `StudiedStoryDeck` is device-only and never synced. See [Flashcards & Review architecture](../../docs/governance/architecture/02-FLASHCARDS-REVIEW.md).
  - `SavedStudyWordDTO`: Saved words and sentences. Items saved from a published story carry `source_reference` (a nullable `jsonb` object matching `LearningCardSourceReference`); it is omitted when nil so legacy rows need no value. The column, its object check and the owner-only policy are a migration in `LearnCI_Backend`, never in this repository.

> [!IMPORTANT]
> The iOS app only reads published stories. It never pushes story rows, reads legacy story columns, or queries `story_pipeline`. See [Published Stories architecture](../../docs/governance/architecture/01-PUBLISHED-STORIES.md).

---

## 3. Supabase Storage Path Conventions

Published story media lives in one public bucket, `audio-stories` by default (`AppConfig.storyMediaBucket`). LearnCI Studio writes it:

```text
audio-stories/{userID}/{storyID}/audio/{sha256}.mp3    # Package path for audio
audio-stories/{userID}/{storyID}/images/{sha256}.jpg   # Package path for images
{userID}/{storyID}/images/{sha256}.jpg                 # stories.remote_cover_path (no bucket prefix)
```

Resolve every path through `PublishedStoryMediaResolver`.

---

## 4. Supabase Project Credentials & Config

- **Project Ref**: `vuygqrbludhuywupcbma`
- **API URL**: `https://vuygqrbludhuywupcbma.supabase.co`
- **Database Migrations**: Located in `supabase/migrations/`
- Direct SQL execution and schema migrations during automated agent tasks must use Supabase MCP tools (`mcp__supabase__execute_sql` / `mcp__supabase__apply_migration`).
- **Backend environments**: Debug builds read DEV and TEST from the gitignored `Config/BackendEnvironments.json` (template: `Config/BackendEnvironments.example.json`) and accept `-backendEnvironment <id>` for one launch. Release builds always use production. See [Backend Environments architecture](../../docs/governance/architecture/02-BACKEND-ENVIRONMENTS.md).
- **Per-environment storage**: Read the Backend only through `AppConfig`. Store `UserDefaults` values that refer to Backend data in `BackendStorage.currentDefaults`, and files under `BackendStorage.current` directories.
