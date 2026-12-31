# 02 — Flashcards & Review

> **Status:** Living  
> **Introduced by:** [Story ab00bc-2.1](../backlog/epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md), [Story ab00bc-2.2](../backlog/epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md), [Story ab00bc-2.3](../backlog/epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0003-SPACED-REVIEW-SCHEDULE.md)  
> **Index:** [`README.md`](./README.md)

Story flashcard decks are built on the device from a published package and studied with the existing flashcard session. Bundled decks under **Input → Flashcards** keep their current files and behavior.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `LearningCardSourceReference` | `LearnCI/Models/LearningCard.swift` | Optional origin of a story card: published row, canonical story, revision, language, chapter, scene, text unit, content hash, and optional token, vocabulary, and spoken-unit IDs |
| `PublishedStoryFlashcardDeckBuilder` | `LearnCI/Models/PublishedStory/PublishedStoryFlashcardDeckBuilder.swift` | Turns adapter vocabulary into a whole-story or chapter `CardDeck` |
| `StoryCardMediaCatalog` | `LearnCI/Managers/StoryCardMediaCatalog.swift` | Maps a deck folder and file name to a cached file, and to an optional playback range |
| `PublishedStoryFlashcardPreparer` | `LearnCI/Managers/PublishedStoryFlashcardPreparer.swift` | Downloads a deck's images and audio into the story media cache |
| Overview and chooser | `LearnCI/Views/PublishedStory/` | **Flashcards** on the story overview, chapter chooser, and media preparation |

`PublishedStoryAdapter` is the only reader of package vocabulary, capabilities, clips, and scene images.

## Deck building

A story offers **Flashcards** when the target language advertises the `flashcards` capability and at least one vocabulary entry has a translation.

The builder:

1. Keeps target-language vocabulary entries that have a translation and a usable first occurrence.
2. Uses the first occurrence in reading order.
3. Maps the lemma to `wordTarget`, the translation to `wordNative`, and that occurrence's text and translation to the sentence fields.
4. Merges entries with the same lemma into one card. The card ID is the vocabulary ID of the first merged entry.
5. Derives the deck ID from the row ID and either `whole` or the chapter ID.

When a text unit holds several sentences, the card uses only the sentence around the occurrence if the target and translated text split into the same number of sentences, and either the unit has no audio or word timings cover that sentence. Otherwise the card keeps the whole unit.

Each card stores a `LearningCardSourceReference`. Bundled deck JSON without that field still decodes. `CardDeck.nativeLanguage` is set for story decks so the back of the card is spoken in the package's native language.

## Media

- Sentence audio is the occurrence's spoken-unit clip.
- Word audio is that token's `word_timings` range inside the same clip, and is omitted when timings are absent.
- The image is the one `PublishedStoryAdapter.image(forScene:)` resolves.
- Before the session, `PublishedStoryFlashcardPreparer` downloads those files into the story media cache, shows progress, and allows cancel. A failed download leaves that card without the missing file.
- `AudioManager` and `DataManager` resolve registered files by folder and file name. `AudioManager` can play a time range and then continue the card's audio sequence.

## Session

The chooser lists **Whole Story** and each chapter that has cards, with counts. The prepared deck is registered with `DataManager.registerVirtualDeck` and opened in `GameView` limited to flashcards. The story deck stays selected through setup and does not overwrite the learner's last selected bundled deck. Setup clamps the card goal to the deck size, so a three-card story deck studies three cards. A story card's save control saves the same item the reader saves for that word (see Saved story items). Starting a session stops story playback; leaving the session stops card audio.

Story decks are not listed in the **Input → Flashcards** browser.

## Saved story items

Words and sentences saved from a published story are `SavedStudyWord` rows with `sourceType = .story` and a **source reference**: the `LearningCardSourceReference` from Story 2.1 (story row, language, chapter, scene, text unit, content hash, token or vocabulary entry, spoken unit). The row also keeps a snapshot of the text, translation and sentence, so it stays readable when the story changes or disappears.

- **Storage.** SwiftData stores the reference as sorted-key JSON text (`sourceReferenceJSON`) behind a computed `sourceReference`; an optional Codable struct attribute was dropped on fetch. Items without a reference are legacy clips and keep the `sourceUrl` path.
- **Dedupe.** A word is keyed by its normalized lemma; a sentence by `sentence:<textUnitID>`, so long text never becomes an index key. Saving again keeps the earlier context. The same word from another story is a separate item.
- **Where saving happens.** The reader underlines words that have a vocabulary entry (`PublishedStoryAdapter.word(forToken:inUnit:)`), opens `WordLookupSheet` on tap, and offers a star per sentence. Story flashcards use the same capture (`PublishedStoryStudyItems.capture`). Story saves never call AI enrichment.
- **Revision status.** `PublishedStoryStudyItems.status` compares the reference with the current package: `.current` (unchanged, or moved to another position), `.updated` (the content hash changed; the learner can accept the new text), `.unavailable` (the unit or story is gone, or the row, story or language does not match). A reference never resolves to a different unit.
- **Media.** `PublishedStorySavedItems` loads the story and downloads the image and clip, registering them in `StoryCardMediaCatalog` under the `saved-story-items` folder. The clip is resolved by spoken-unit ID and is withheld until an updated text is accepted. Review decks prepare the same media; a sentence card shows the sentence on the front and its translation on the back.
- **Sync.** `SavedStudyWordDTO.source_reference` carries the reference (omitted when nil). The Backend column and its owner-only policy live in `LearnCI_Backend`; production application is a separate operator step.

## Spaced review schedule

Story deck cards and saved study words come back when they are due. Bundled decks keep their current behavior, and game results never change a schedule.

| Component | Location | Responsibility |
|---|---|---|
| `ReviewKey` | `LearnCI/Models/ReviewSchedule/ReviewScheduler.swift` | Language code plus normalized lemma. Case and accents are ignored, so the same lemma from two stories shares one schedule |
| `ReviewScheduler` | same file | Pure SM-2 style algorithm with an injectable clock |
| `ReviewOrdering` | same file | Due cards first (oldest due date first), then cards with no schedule, then the rest |
| `ReviewSchedule` | `LearnCI/Models/ReviewSchedule/ReviewSchedule.swift` | SwiftData record: due date, interval in days, ease, review count, last review time, `isSynced` |
| `StudiedStoryDeck` | same file | Device-only memory of a studied story deck: row ID, `whole` or chapter ID, and the review keys of its cards |
| `ReviewScheduleManager` | `LearnCI/Managers/ReviewScheduleManager.swift` | Records grades, remembers studied decks, answers due counts |
| `ReviewDeckBuilder` | `LearnCI/Managers/ReviewDeckBuilder.swift` | Builds the cards of a review session and the saved-word cards |
| `ReviewDueView`, `ReviewDueDashboardCard` | `LearnCI/Views/ReviewDueView.swift` | The review screen and the Dashboard card |

**Keys.** A story deck card is keyed by its lemma. A saved word is keyed by its lemma, or its normalized text when it has none; a saved story sentence by `sentence:<textUnitID>`. `LearningCard.reviewKey` is set when the deck is built and is never written to a deck file, so bundled cards have none and are not scheduled.

**Algorithm.** The state is `dueAt`, `intervalDays`, `ease` (start 2.5, between 1.3 and 3.0), `reviewCount` and `lastReviewedAt`. **Again** is due in 10 minutes, resets the interval and lowers the ease by 0.2. **Hard** multiplies the interval by 1.2 (at least half a day) and lowers the ease by 0.15. **Good** gives 1 day, then 3 days, then the interval times the ease. **Easy** gives at least 4 days, otherwise the interval times the ease times 1.3, and raises the ease by 0.15. Intervals are capped at 365 days.

**Grading.** `GameSessionViewModel.handleGrade` reports the first grade each scheduled card gets in a session to `onReviewGrade`; `GameView` forwards it to `ReviewScheduleManager.record`, which saves at once, so leaving a session early keeps every grade. Only Flashcards and Story Mode sessions record: the four grade buttons are the learner's own, while other games reuse `handleGrade` with a result they computed. Studying a story deck also stores its `StudiedStoryDeck`.

**Session order.** For decks with scheduled cards in a Flashcards or Story Mode session the card goal takes due cards first (oldest due first), then new cards in deck order, then cards due later, with no shuffle. `SmartSessionManager` still reorders cards within the session by grade.

**Review Due.** The Dashboard shows **Due for Review** whenever the learner has a schedule, a saved word or a studied deck. It opens `ReviewDueView`, which shows the due count, **Start Review**, and when the next card is due if none is. **Saved Study Words** has a **Review Due** row (saved words only) with the same screen. Counts and sessions cover the learner's current language. A card counts only if it can be built: a saved word exists, or a studied deck's story is still in the library. Schedules of deleted words and unpublished stories are kept, not deleted. `ReviewDeckBuilder` takes saved words first and rebuilds story cards from the current package for the rest, downloads their media, and registers it again under the saved-items folder with names prefixed by the story row, because a review deck has one media folder.

**Sync.** `ReviewScheduleDTO` maps to `review_schedules` (owner-only, unique on user, language and lemma key; the migration lives in `LearnCI_Backend`). `SyncManager` pulls first and then pushes. `ReviewScheduleMerge` decides each record: a synced local record yields to the server; an unsynced one is kept only if its last review is later than the server's, otherwise the server's wins, and ties go to the server. Either way the local record adopts the server's row ID, and pushes upsert on the user, language and lemma key. A grade given while a push is in flight stays unsynced for the next sync. A missing remote table is skipped like the other optional tables.

**Compatibility.** The project is `pre-release`: this adds new data only. Saved words made before it start unscheduled and join the schedule when graded.

