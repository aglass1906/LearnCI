# 03 — Guided Study

> **Status:** Living  
> **Introduced by:** [Story ab00bc-6.1](../backlog/epic-ab00bc-0006-guided-study/stories/STORY-ab00bc-0006.0001-STORY-SCENE-STUDY.md); **Look Up** and **Shadow** by [Story ab00bc-6.2](../backlog/epic-ab00bc-0006-guided-study/stories/STORY-ab00bc-0006.0002-STORY-SCENE-LOOKUP-SHADOW.md)  
> **Index:** [`README.md`](./README.md)

Guided study lets a learner work through a published story one scene at a time. YouTube videos and podcasts use the separate `StudyBlock` workspace in `LearnCI/Study/`. Story study reads content only through `PublishedStoryAdapter`, makes no runtime AI calls, and keeps all progress on the device, outside the package. Each scene runs **Read → Listen → Look Up → Shadow**. **Listen** and **Shadow** are skipped when the scene has no recorded audio, and **Shadow** is also skipped when no unit with a clip has the `shadowing` capability.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `StoryStudyChunk` | `LearnCI/Models/StoryStudyState.swift` | Ordered study chunks built from the adapter |
| `StoryStudyState`, `StoryStudySceneProgress`, `StoryStudyStage` | `LearnCI/Models/StoryStudyState.swift` | SwiftData rows: one active study row per learner and published row, plus per-scene progress |
| `StoryStudyStore` | `LearnCI/Managers/StoryStudyStore.swift` | Start, reconcile, finish, remove, and discard rows |
| `StoryStudySession` | `LearnCI/Managers/StoryStudySession.swift` | Current scene and stage, time per stage, activity logging, wrap-up |
| `PublishedStoryPlaybackPlan.sceneItems`, `PublishedStoryPlayer.attachStudy` | `LearnCI/Models/PublishedStory/`, `LearnCI/Managers/` | One scene's audio, looped by the shared story player |
| `StoryStudyLauncherView`, `StoryStudySessionView` | `LearnCI/Views/PublishedStory/StoryStudyViews.swift` | Session shell, Read and Listen stages, scene picker, wrap-up |
| `StoryStudyLookUpView`, `StoryStudyShadowView` | `LearnCI/Views/PublishedStory/StoryStudyLookUpShadowViews.swift` | Look Up and Shadow stages |
| `ShadowRecorder` | `LearnCI/Managers/ShadowRecorder.swift` | Microphone access, recording, and playback of the learner's takes |
| `StudyingEntry`, `StoryStudyingRow` | `LearnCI/Views/Navigation/LearnHubView.swift` | Stories mixed with videos and podcasts under **Learn → Studying** |

`StoryStudyStore` is `@Observable`, created in `LearnCIApp.swift`, and injected with `.environment(_:)`. `StoryStudyState` and `StoryStudySceneProgress` are registered in the app schema. Nothing is added to the Backend.

## Chunks

A chunk is an adapter page whose kind is `prologue`, `scene`, or `epilogue` and that has at least one text unit. Front matter, chapter intros, and back matter are skipped. A chunk is identified by the published row ID and the opaque `scene_id`. Every book type, including Story Books, uses this path.

A chunk has audio when `PublishedStoryPlaybackPlan.sceneItems[scene_id]` is not empty: the scene's own track, or else its ordered spoken-unit clips. Chapter and intro tracks do not count. A chunk without audio offers **Read** and **Look Up**. A chunk also carries `shadowCards`: one card per paragraph, holding that paragraph's units that have a spoken clip and the `shadowing` capability (`PublishedStoryAdapter.unitHasCapability`, which reads the story-level and per-language `text_units` capabilities). A chunk with audio and at least one card offers **Shadow**.

## Session

1. **Study** on the story overview starts a session at scene 1, or **Resume** returns to the saved scene and stage. The overview shows **Studying · Scene N of M** and **Remove** while the story is in Study Mode.
2. The shell hides the tab bar and shows the story title, the scene, a scene picker, a translations toggle when the scene has translations, and a stage rail. **Save & Exit** keeps Study Mode active.
3. **Read** shows the scene image, the text units in reading order, and optional translations. When the scene has audio, **Play Audio** plays it once with unit and word highlighting. Time on the stage counts toward a 5-minute target. **Continue** is always available and asks for confirmation.
4. **Listen** is offered only when the scene has audio. The scene audio loops four times (`PublishedStoryPlayer.loopTarget`, `completedLoops`). The transcript is hidden until **Show Text**. **Continue** is always available and asks for confirmation.
5. **Look Up** shows the scene text through `PublishedStoryParagraphView`, reusing `WordLookupSheet` and the Story 2.2 saving (`PublishedStoryStudyItems.wordCapture`, `SavedStudyWordManager.toggleSave`, no AI enrichment). Only words with a published vocabulary entry are tappable. Words saved in the scene are listed under **Review** (the published lemma and translation) with **Skip Review**; **Continue** is always available. Without a signed-in learner the sheet has no save control.
6. **Shadow** shows one card per `shadowCards` entry with **Play** (the published unit clips, one at a time, through the story player), **Record**, and **Mine** (the learner's take). The first **Record** asks for microphone access (`ShadowRecorder`, `NSMicrophoneUsageDescription`). When access is denied the stage shows a notice with **Open Settings**; **Play** still works and **Continue** skips the stage. Takes are AAC files in a per-recorder temporary folder, are never uploaded, and are deleted when the stage is left. Leaving the stage stops clip playback, any recording in progress (that take is discarded and not counted), and take playback. Starting a clip, a recording, or a take stops the others.
7. The bottom action reads **Finish Scene** on the last stage of the scene. After the last stage, the wrap-up offers **Next Scene** or **Wrap Up for Today**. After the last scene, **Finish Story** ends Study Mode.

Only one audio source plays at a time: `attachStudy` stops whatever the story player was doing, and the player claims audio focus through `AudioManager`. Leaving the session stops story audio only when the story player is in study mode for that story, so podcasts and videos are not interrupted.

## Progress

- `StoryStudyState` holds the title and cover snapshots, `content_revision`, the row's `updated_at`, the ordered scene IDs, the current scene ID and stage, and timestamps. `StoryStudySceneProgress` holds Read, Listen, Look Up, and Shadow seconds and completion per scene ID, the normalized lemmas saved during Look Up (`markedWords`), and the shadowed text unit IDs (`shadowedUnitIDs`). Resume returns to the saved scene and stage.
- Study state is local only and is not synced.
- **Remove** deletes the state and its scene progress. Saved words (`SavedStudyWord`) are separate rows and are kept.
- **Finish Story** clears scene progress and leaves the row inactive with `completedAt`.
- Opening a story that is no longer available deletes its study rows (`PublishedStoryLibrary.open` calls `StoryStudyStore.discard`).
- When `content_revision` or `updated_at` differs on the next session, `StoryStudyStore.reconcile` keeps progress for scene IDs that still exist and drops the rest. If the current scene is gone, study resumes at the next remaining scene of the old order at **Read**; if none remain, the story finishes.

## Activity

Completing **Read**, **Listen**, **Look Up**, or **Shadow** inserts a `UserActivity` of type `reading`, `listening`, `flashcards`, or `shadowing` respectively with at least one minute (rounded elapsed stage time) and a comment naming the story, the scene number, and the scene title.

## Studying lists

`StudyingEntry.merge` combines active `MediaStudyState` and `StoryStudyState` rows for the learner, most recently updated first. Video and podcast rows keep their existing behavior. Story rows open the session through `StoryStudyLauncherView`, resuming the saved scene. The Dashboard **Studying** card counts stories, videos, and podcasts.

## Not yet supported

Saved reading position, grammar review, dialogue practice, pronunciation scoring, AI lookup for words without a published entry, keeping recordings across sessions, and syncing study state or recordings across devices.
