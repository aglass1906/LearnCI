# 05 — Vocabulary Games

> **Status:** Living  
> **Introduced by:** [Story ab00bc-3.1](../backlog/epic-ab00bc-0003-vocabulary-games/stories/STORY-ab00bc-0003.0001-STORY-VOCABULARY-GAMES.md)  
> **Index:** [`README.md`](./README.md)

This page covers playing the vocabulary games with the words of a published story. The games run through the shared setup, play, and results flow in `GameView` and `GameSessionViewModel`. Story decks are built on the device from the published package. No runtime AI calls are made, and nothing is written to the Backend.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `PublishedStoryGameDeckBuilder` | `LearnCI/Models/PublishedStory/PublishedStoryGameDeckBuilder.swift` | Builds the whole-story or chapter deck, keeps cards with distinct words and translations, and sets `supportedModes` |
| `StoryGameProfile` | `LearnCI/Models/PublishedStory/StoryGameProfile.swift` | The one place for eligibility thresholds and option limits |
| `PublishedStoryGamesFlowView` | `LearnCI/Views/PublishedStory/PublishedStoryGamesFlowView.swift` | Chooser, media download, then `GameView` on the story deck |
| `GameView` (`locksDeck`, `startsAtGameSelection`) | `LearnCI/Views/GameView.swift` | Locked-deck mode and the game menu for a story |
| `PublishedStoryClozeDeckBuilder` | `LearnCI/Models/PublishedStory/PublishedStoryClozeDeckBuilder.swift` | Builds the Listening Challenge deck from `learning_manifest.cloze` |
| `ClozeManager` | `LearnCI/Managers/ClozeManager.swift` | Uses a card's prepared challenge for story cards; bundled decks keep their behavior |
| `PublishedStoryOrderingDeckBuilder` | `LearnCI/Models/PublishedStory/PublishedStoryOrderingDeckBuilder.swift` | Builds the Word Order and Scene Ordering decks |
| `WordOrderGameViewModel`, `SceneOrderGameViewModel`, `OrderingRules` | `LearnCI/ViewModels/OrderingGameViewModels.swift` | Round state, shuffling and the two-attempt rule |
| `WordOrderGameView`, `SceneOrderGameView` | `LearnCI/Views/Games/` | The two game screens |
| `MultipleChoiceManager` | `LearnCI/Managers/MultipleChoiceManager.swift` | Deterministic wrong answers for story cards |

## Deck

`PublishedStoryGameDeckBuilder.build` starts from the story flashcard deck, then keeps the first card for each word and each translation (compared without case or surrounding spaces), in story order. The deck has its own ID (`story-games:<story>:<scope>`) and media folder (`story-games-<story>`), so it never replaces a flashcard deck. Cards also carry `partOfSpeech` and `cefrLevel` for wrong-answer selection.

After media downloads, `refreshingModes(of:)` recomputes `supportedModes`, because a failed download removes a card's picture or audio. If the download fails entirely, the deck is offered with no pictures or recorded audio.

## Eligibility

Thresholds count cards with distinct words and translations. They live in `StoryGameProfile.Threshold`.

| Game | Offered from |
|---|---|
| Story Mode | 1 card |
| Memory Match, Column Connect, Multiple Choice, Word Rain | 3 cards |
| Word Crush | 6 cards |

The **Games** action on the story overview appears when the whole story supports at least one game. Listening Challenge, Word Order and Scene Ordering are described below.

Options are limited the same way:

- **Multiple Choice**: 2, 3, or 4 options, up to the card count. **Audio Only** only when every card has audio.
- **Word Crush**: a grid size only when its pair count (6, 10, 15) fits the deck. **Image ↔ Word** only with at least 6 distinct images.
- **Word Rain**: words on screen from 2 up to the card count (at most 5).
- **Memory Match**: picture modes only with at least 3 distinct images.
- **Column Connect**: the image round needs at least 3 distinct images; the audio round needs word audio on every card. Rounds without content are skipped.

Several words can share one scene image. A picture is identified by its chapter and scene. Picture games use one card per image.

`StoryGameProfile.clamp` brings saved options inside what the deck supports when the game settings open and when a session starts.

## Locked deck

`GameView(locksDeck: true)` keeps the story deck through setup and **Return to Menu**, hides deck and tag selection, and never falls back to a bundled deck. It does not change the learner's saved game type or last deck. `startsAtGameSelection` opens at game selection, with **Done** to leave. Only a locked deck may offer Story Mode.

## Multiple Choice

Story cards always use text answers. For each card the wrong answers are the same every time: other cards ranked by same part of speech, then closeness of CEFR level, then a stable hash of the two card IDs. The answer, a card with the same word, and cards with the same meaning are excluded. Options are also ordered by that hash.

## Story Mode

Story Mode uses the Story preset (translations as a hint) and always plays in story order.

## Listening Challenge

Listening Challenge plays its own deck, built by `PublishedStoryClozeDeckBuilder` (ID `story-cloze:<story>:<scope>`, media folder `story-cloze-<story>`). `GameView` receives it through `gameDecks`, so a locked session still never falls back to an unrelated deck. The vocabulary deck and the Listening Challenge deck are prepared together; the games menu lists the union of what each supports.

- **Cards**: one per `learning_manifest.cloze` entry in the target language whose text unit has the `audio_cloze` capability and a recorded clip. The entry ID is the card ID. Entries whose tokens cannot be found, or that have no wrong answer, are skipped.
- **Blanking**: only the referenced token range is replaced (Unicode code-point offsets), so a repeated word elsewhere in the sentence stays visible and an answer spanning several tokens is blanked as one gap. The prepared blank, answer and published wrong answers are stored on the card as `PreparedCloze`.
- **Answers**: the answer plus the published wrong answers, never padded with random words. `StoryGameProfile.audioClozeOptionCounts` offers 2 to 4 options only up to the fewest wrong answers on any card (Studio publishes two or three).
- **Audio**: the recorded sentence, limited to the card's own unit when a clip voices several. **Word then Sentence** is offered only when every card has timings for every answer token; the isolated word spans the first to last answer token. After media downloads, a card whose sentence audio failed is dropped.
- **Eligibility**: Listening Challenge is offered from 3 usable exercises (`Threshold.audioCloze`), even when the vocabulary deck is too small for any other game. The deck supports only this game.
- **Teardown**: `AudioClozeGameView` stops audio when it disappears.

## Word Order and Scene Ordering

Both games play their own decks, passed to `GameView` through `gameDecks` like Listening Challenge, and `PublishedStoryGameDeckBuilder.ownDecks` prepares all three together. A story with too few words for the vocabulary games can still offer a game scope when one of them has content (the chooser then counts sentences or scene rounds). Each deck supports only its own game and is offered from one exercise (`Threshold.wordOrder`, `Threshold.sceneOrdering`). Their **Game Settings** page is `OrderingConfigView`. The settings are fixed defaults on `GameConfiguration`, like the other games', and do not follow the preset: Word Order has `wordOrderAudio` (auto-play by default, tap to play, off), `wordOrderTranslation` (show, hint, hide) and `wordOrderReplayAfterAnswer`; Scene Ordering has `sceneOrderShowPictures`, `sceneOrderShowFirstLine` and `sceneOrderAudioButtons`. `StoryGameProfile` reports `hasSentenceAudio` and `hasSceneAudio`, and the audio choices are shown only when the deck has recordings.

- **Word Order cards** (deck ID `story-word-order:<story>:<scope>`, media folder `story-word-order-<story>`): one per text unit with the `word_order` capability and 3 to 12 tokens, excluding units whose tokens are all the same word (compared without case). Token text comes from the token, or from its Unicode code-point range when the token has no text, so languages without spaces work. The card carries `PreparedWordOrder` (token texts in order, and the sentence); the translation is the hint. The recorded clip is downloaded when the unit has one, limited to the unit when a clip voices several, and plays when the round starts (auto-play setting), from a speaker button, and after a correct or revealed answer (if enabled); with no clip nothing plays (no spoken fallback).
- **Scene Ordering cards** (deck ID `story-scene-order:<story>:<scope>`, media folder `story-scene-order-<story>`): offered when the story has the `scene_ordering` capability. Each chapter's scenes of type `scene`, in story order, are split into rounds of 3 to 5 consecutive scenes as evenly as possible (`roundSizes`); a chapter with fewer than 3 scenes makes none. A round is one card with `PreparedSceneOrder`: the chapter title and, for each scene, its title, its first text line, its picture and a recording of the first line when the story has one (`firstLineUnitID`, `audioFile`, limited to the unit when a clip voices several). Pictures and recordings are downloaded per round and scene, and each scene's speaker button plays its recording; a scene whose picture is missing or fails to download shows a placeholder.
- **Shuffling**: `OrderingRules.shuffledIndices` compares by text (tokens) or ID (scenes), so an arrangement that reads like the original is never the starting order, even with repeated words. When every token is the same word nothing can be shuffled, which is why such units are excluded.
- **Play**: **Word Order** shows the bank of shuffled tokens and the placed sentence; tapping a token places it and tapping a placed token returns it. **Check** is enabled when every token is placed, and comparison is by token text, so repeated words are interchangeable. **Scene Ordering** is a list in edit mode: scenes are dragged by their handle or moved with the up and down buttons, which are also VoiceOver actions ("Move up", "Move down"). Both screens use Dynamic Type and label every control.
- **Checking**: a wrong first **Check** allows one retry (`OrderingRules.maxAttempts` is 2); a second wrong **Check** shows the correct order. A correct answer on either check counts as learned and grades `.good`; a revealed round grades `.again`. The header count includes the round just answered correctly.
- **Session**: up to 10 rounds (`OrderingRules.maxRounds`), each round once. `GameSessionViewModel` caps the goal at that and at the deck's cards and replaces the smart queue with random order. Scoring, `GameFeedbackManager`, the results screen and `UserActivity` logging are the shared ones. `WordOrderGameView` stops audio when it disappears.

## Not yet supported

Comprehension questions, text-only fill-in-the-blank, typed answers, and curated game banks.
