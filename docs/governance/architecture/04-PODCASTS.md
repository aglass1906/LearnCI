# 04 — Podcasts

> **Status:** Living  
> **Introduced by:** [Story ab00bc-4.1](../backlog/epic-ab00bc-0004-podcasts/stories/STORY-ab00bc-0004.0001-STORY-PODCAST-EPISODES.md)  
> **Index:** [`README.md`](./README.md)

This page covers listening to a published story as podcast episodes. RSS shows under **Input → Podcasts** are a separate system. Story episodes are read from the published package, are never written to `PodcastShow`, `PodcastEpisode`, or their Backend tables, and use only published audio, text, and translations.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `PublishedStoryEpisodePlan` | `LearnCI/Models/PublishedStory/PublishedStoryEpisodePlan.swift` | Ordered, playable episodes built from `podcast.episodes` |
| `PublishedStoryAdapter.episodes`, `hasPlayableEpisodes` | `PublishedStoryAdapter.swift` | The only way features read episodes |
| `PublishedStoryPlayer` (`Mode.episodes`, `rate`) | `LearnCI/Managers/PublishedStoryPlayer.swift` | Playback, speed, audio focus, and Now Playing |
| `PublishedStoryEpisodeListView`, `PublishedStoryEpisodePlayerView`, `PublishedStoryEpisodeTranscriptView` | `LearnCI/Views/PublishedStory/PublishedStoryEpisodeViews.swift` | Episode list, player, and transcript |
| `UnifiedPlayerView` | `LearnCI/Views/Components/Player/` | Shared player layout; `PlaybackState.itemNoun` renames "Chapter" to "Episode" |

## Building episodes

1. Only episodes with at least one playable audio item are kept. An asset that is missing from the manifest is skipped; an episode with none left is dropped.
2. Each audio asset maps to a track in this order: the intro, chapter, or scene track that uses the asset, preferring the track whose `chapter_id` is the episode's chapter when several share the asset; otherwise the spoken-unit clip that uses the asset, preferring one that covers the episode's text units. Tracks and clips keep their offsets and `word_timings`, so highlighting works.
3. Episodes are ordered by where their first text unit appears in `layout.spine` (the adapter's `pages`). Studio writes back-matter episodes before the chapters, so `podcast.episodes` order is not used. Ties keep package order.
4. Each episode is one `PublishedStoryPlaybackPlan.Section`. Several files play as one timeline for position, duration, and seeking. Its duration is the sum of its items, not `duration_ms`.

`hasPlayableEpisodes` is true only when the `podcast` capability is declared (story-level or for the target language) and at least one episode is playable. The overview shows **Episodes** only then.

## Playback

`PublishedStoryPlayer.attach(_:mode:)` selects the story's reading sections (`.story`) or its episodes (`.episodes`). Switching story, mode, or content stops what was playing, so only one source plays. Other audio taking over stops episodes through `AudioManager`, as for stories.

- Episodes advance automatically; the last one ends playback and releases audio focus.
- The player supports play, pause, 15-second skip, previous and next episode, and speed (0.75x–1.5x, kept across files and shown in Now Playing).
- A failed file is skipped; three failures in a row stop playback with a message.
- Previous restarts an episode that is more than 3 seconds in, else goes to the previous episode.
- Leaving the player while playing keeps audio in the background, with the episode title, story title, and cover on the lock screen. The app-level mini player reopens `PublishedStoryEpisodePlayerView` when `player.mode == .episodes`.

## Player and transcript

`PublishedStoryEpisodePlayerView` maps all episodes onto one timeline in a `PlaybackState`. Episodes are its chapters, so the scrubber marks them, the chip and list navigate them, and seeking to any time jumps to that episode and offset. The sleep timer and CarPlay are hidden.

**Transcript** lists the current episode's text units. The active line is highlighted and follows playback; **Show Translations** appears when the story has translations.

## Not yet supported

Saved listening position, downloads, listing in **Input → Podcasts** (Story ab00bc-4.2), and CarPlay.
