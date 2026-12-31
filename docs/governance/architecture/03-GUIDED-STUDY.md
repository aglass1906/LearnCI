# 03 — Guided Study

> **Status:** Living  
> **Introduced by:** [Story ab00bc-6.1](../backlog/epic-ab00bc-0006-guided-study/stories/STORY-ab00bc-0006.0001-STORY-SCENE-STUDY.md)  
> **Index:** [`README.md`](./README.md)

Guided study lets a learner work through a published story one scene at a time. YouTube videos and podcasts use the separate `StudyBlock` workspace in `LearnCI/Study/`. Story study reads content only through `PublishedStoryAdapter`, makes no runtime AI calls, and keeps all progress on the device, outside the package. Today each scene has two stages, **Read** and **Listen**. **Look Up** and **Shadow** come with Story ab00bc-6.2.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `StoryStudyChunk` | `LearnCI/Models/StoryStudyState.swift` | Ordered study chunks built from the adapter |
| `StoryStudyState`, `StoryStudySceneProgress`, `StoryStudyStage` | `LearnCI/Models/StoryStudyState.swift` | SwiftData rows: one active study row per learner and published row, plus per-scene progress |
| `StoryStudyStore` | `LearnCI/Managers/StoryStudyStore.swift` | Start, reconcile, finish, remove, and discard rows |
| `StoryStudySession` | `LearnCI/Managers/StoryStudySession.swift` | Current scene and stage, time per stage, activity logging, wrap-up |
| `PublishedStoryPlaybackPlan.sceneItems`, `PublishedStoryPlayer.attachStudy` | `LearnCI/Models/PublishedStory/`, `LearnCI/Managers/` | One scene's audio, looped by the shared story player |
| `StoryStudyLauncherView`, `StoryStudySessionView` | `LearnCI/Views/PublishedStory/StoryStudyViews.swift` | Session shell, Read and Listen stages, scene picker, wrap-up |
| `StudyingEntry`, `StoryStudyingRow` | `LearnCI/Views/Navigation/LearnHubView.swift` | Stories mixed with videos and podcasts under **Learn → Studying** |

`StoryStudyStore` is `@Observable`, created in `LearnCIApp.swift`, and injected with `.environment(_:)`. `StoryStudyState` and `StoryStudySceneProgress` are registered in the app schema. Nothing is added to the Backend.

## Chunks

A chunk is an adapter page whose kind is `prologue`, `scene`, or `epilogue` and that has at least one text unit. Front matter, chapter intros, and back matter are skipped. A chunk is identified by the published row ID and the opaque `scene_id`. Every book type, including Story Books, uses this path.

A chunk has audio when `PublishedStoryPlaybackPlan.sceneItems[scene_id]` is not empty: the scene's own track, or else its ordered spoken-unit clips. Chapter and intro tracks do not count. A chunk without audio offers **Read** only.

## Session

1. **Study** on the story overview starts a session at scene 1, or **Resume** returns to the saved scene and stage. The overview shows **Studying · Scene N of M** and **Remove** while the story is in Study Mode.
2. The shell hides the tab bar and shows the story title, the scene, a scene picker, a translations toggle when the scene has translations, and a stage rail. **Save & Exit** keeps Study Mode active.
3. **Read** shows the scene image, the text units in reading order, and optional translations. When the scene has audio, **Play Audio** plays it once with unit and word highlighting. Time on the stage counts toward a 5-minute target. **Continue** is always available and asks for confirmation.
4. **Listen** is offered only when the scene has audio. The scene audio loops four times (`PublishedStoryPlayer.loopTarget`, `completedLoops`). The transcript is hidden until **Show Text**. **Continue** is always available and asks for confirmation.
5. After the last stage, the wrap-up offers **Next Scene** or **Wrap Up for Today**. After the last scene, **Finish Story** ends Study Mode.

Only one audio source plays at a time: `attachStudy` stops whatever the story player was doing, and the player claims audio focus through `AudioManager`. Leaving the session stops story audio only when the story player is in study mode for that story, so podcasts and videos are not interrupted.

## Progress

- `StoryStudyState` holds the title and cover snapshots, `content_revision`, the row's `updated_at`, the ordered scene IDs, the current scene ID and stage, and timestamps. `StoryStudySceneProgress` holds Read and Listen seconds and completion per scene ID.
- Study state is local only and is not synced.
- **Remove** deletes the state and its scene progress. Saved words (`SavedStudyWord`) are separate rows and are kept.
- **Finish Story** clears scene progress and leaves the row inactive with `completedAt`.
- Opening a story that is no longer available deletes its study rows (`PublishedStoryLibrary.open` calls `StoryStudyStore.discard`).
- When `content_revision` or `updated_at` differs on the next session, `StoryStudyStore.reconcile` keeps progress for scene IDs that still exist and drops the rest. If the current scene is gone, study resumes at the next remaining scene of the old order at **Read**; if none remain, the story finishes.

## Activity

Completing **Read** or **Listen** inserts a `UserActivity` of type `reading` or `listening` with at least one minute (rounded elapsed stage time) and a comment naming the story, the scene number, and the scene title.

## Studying lists

`StudyingEntry.merge` combines active `MediaStudyState` and `StoryStudyState` rows for the learner, most recently updated first. Video and podcast rows keep their existing behavior. Story rows open the session through `StoryStudyLauncherView`, resuming the saved scene. The Dashboard **Studying** card counts stories, videos, and podcasts.

## Not yet supported

Look Up and Shadow (Story ab00bc-6.2), saved reading position, grammar review, dialogue practice, and syncing study state across devices.
