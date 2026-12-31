# 01 — Published Stories

> **Status:** Living  
> **Introduced by:** [Story ab00bc-1.1](../backlog/epic-ab00bc-0001-published-story-v1/stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md)  
> **Index:** [`README.md`](./README.md)

The iOS app is a read-only consumer of stories that LearnCI Studio publishes in Published Story Format V1. Each language edition is one `stories` row whose `published_package_json` column holds the complete package. Rows without a package are ignored.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `PublishedStoryV1` | `LearnCI/Models/PublishedStory/PublishedStoryPackageV1.swift` | `Codable` models for the full V1 package and structural checks |
| `PublishedStoryValidator` | `LearnCI/Models/PublishedStory/PublishedStoryValidator.swift` | Version check, decoding, cross-reference and token-range validation; `CodePointRange` |
| `PublishedStoryAdapter` | `LearnCI/Models/PublishedStory/PublishedStoryAdapter.swift` | The single read API features use for a validated package |
| `PublishedStoryPlaybackPlan` | `LearnCI/Models/PublishedStory/PublishedStoryPlaybackPlan.swift` | Listening order and highlighting |
| `PublishedStoryMediaResolver` | `LearnCI/Models/PublishedStory/PublishedStoryMediaResolver.swift` | Safe media URLs |
| `PublishedStorySummary` and DTOs | `LearnCI/Models/PublishedStory/PublishedStorySummary.swift` | SwiftData library cache and network DTOs |
| `PublishedStoryLibrary` | `LearnCI/Managers/PublishedStoryLibrary.swift` | Library sync and opening stories |
| `PublishedStoryPackageCache`, `PublishedStoryMediaCache` | `LearnCI/Managers/PublishedStoryCaches.swift` | On-disk package and media caches |
| `PublishedStoryPlayer` | `LearnCI/Managers/PublishedStoryPlayer.swift` | Playback, audio focus, and Now Playing; `Mode.study` plays one scene's audio in a loop |
| Views | `LearnCI/Views/PublishedStory/` | Library, overview, shared reader, and player bar |

`PublishedStoryLibrary` and `PublishedStoryPlayer` are `@Observable` and injected from `LearnCIApp.swift`.

## Library sync

`SyncManager.syncPublishedStories(modelContext:)` runs inside `syncNow` and whenever the library opens. It never throws; a failure sets `PublishedStoryLibrary.syncFailed` and keeps the cached list.

- **Rows:** `published_package_json` is not null and the row is public or owned by the signed-in user.
- **Columns:** `id`, `user_id`, `pipeline_id`, `title`, `language`, `native_language`, `level`, `remote_cover_path`, `is_public`, `created_at`, `updated_at`, and `story_type:published_package_json->metadata->>story_type`.
- **Pruning:** summaries and cached packages for rows the server no longer returns are deleted.
- **Levels:** `0` is L0 and `1`–`6` are A1–C2.

## Opening and validation

`PublishedStoryLibrary.open(id:userID:context:)` loads one row on demand.

1. With a cached package, only `updated_at` is fetched. The cache is reused when it matches. If the network is unavailable, the cached package opens.
2. Otherwise the full package is fetched and validated off the main actor.
3. `published_format_version` is checked first. Unknown fields and capability names are ignored.
4. Only valid packages are cached.

| `PublishedStoryError` | Meaning |
|---|---|
| `unavailable` | The row is gone or no longer visible. Its cached summary is removed. |
| `missing_package` | The row has no package. |
| `unsupported_version` | `published_format_version` is not `1`. |
| `invalid_package` | Decoding or validation failed. |
| `network` | The request failed and no cached package exists. |

Failures are logged as the row ID and error kind only. The app never reads legacy story columns or `story_pipeline`.

## Adapter

`PublishedStoryAdapter` resolves everything for `metadata.target_language`, with `metadata.native_language` as the translation.

- `pages` follow `layout.spine`. `cover`, `vocabulary`, and `quiz` entries are skipped.
- Units join into paragraphs unless `paragraph_start` is set. Dialogue turns and headed entries stand alone.
- Images resolve from the panel, then the scene, then the chapter, then the cover.
- IDs are opaque. Token ranges are Unicode code points and go through `CodePointRange`.

## Media

- Package paths have the form `<bucket>/<object key>`. Only `AppConfig.storyMediaBucket` (default `audio-stories`) is accepted. Traversal, encoded traversal, absolute URLs, and query characters are rejected.
- `stories.remote_cover_path` is an object key inside the same bucket.
- Audio is cached under its `content_hash`, and downloads whose SHA-256 differs are discarded.
- Caches live in `Caches/PublishedStories` for PROD and in a separate directory for each other Backend environment. Profile actions clear them.

## Reading and listening

Opening a story shows an overview with **Read**, **Listen**, and, when the story has usable flashcards, **Flashcards**. Audio Stories with audio go straight to the listening layout. Every book type uses `PublishedStoryReaderView`, which hides the tab bar. Story flashcards are described in [02-FLASHCARDS-REVIEW.md](./02-FLASHCARDS-REVIEW.md). Stories with playable podcast episodes also show **Episodes**; see [04-PODCASTS.md](./04-PODCASTS.md). Stories with at least one study scene also show **Study** (**Resume** once started); see [03-GUIDED-STUDY.md](./03-GUIDED-STUDY.md).

Continuous playback follows reading order. Each chapter intro and each run of a chapter's pages is one section.

1. A chapter intro uses its intro track.
2. The rest of a chapter uses the chapter track, else each scene's track, else ordered clips.
3. Sound cues play only alongside individual clips.
4. The active unit and word come from track `offsets` plus the clip's `word_timings`.

`PublishedStoryPlaybackPlan.sceneItems` also gives the audio of each prologue, scene, or epilogue by scene ID (scene track, else ordered clips). Guided study plays these and nothing else from the plan.

Tapping a line, or its speaker button, plays that unit's clip and then returns to the paused continuous position. Controls are hidden when a package has no audio. A missing clip is skipped; three consecutive failures stop playback with a message.

`PublishedStoryPlayer` claims audio focus through `AudioManager.claimExternalControl(_:)`, which stops other audio. Starting other audio stops the story. `AudioManager` forwards lock-screen commands and interruptions. Leaving the reader while playing keeps audio going in the mini player.

## Backend configuration

`AppConfig` holds the Supabase URL, public key, and media bucket of the active Backend. Debug builds can choose a DEV or TEST environment from `Config/BackendEnvironments.json`, as described in [02-BACKEND-ENVIRONMENTS.md](./02-BACKEND-ENVIRONMENTS.md). Release builds always use production.

## Not yet supported

Saved reading position, dedicated book-type readers, quizzes, saving words from stories, CarPlay, full-story downloads, and games. Story flashcard decks are available from the overview; see [02-FLASHCARDS-REVIEW.md](./02-FLASHCARDS-REVIEW.md).
