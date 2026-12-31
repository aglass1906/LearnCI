# 02 — Flashcards & Review

> **Status:** Living  
> **Introduced by:** [Story ab00bc-2.1](../backlog/epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md), [Story ab00bc-2.2](../backlog/epic-ab00bc-0002-flashcards-review/stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md)  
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
