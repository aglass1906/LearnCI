# Game Session Lifecycle & Specifications Standard

**Scope:** The 7-stage game session architecture, vocabulary game implementations, settings management, and deck queueing.

---

## 1. The 7-Stage Game Lifecycle

All games in LearnCI follow a unified 7-stage lifecycle flow:

```mermaid
flowchart LR
    A[GameConfigurationView] --> B[SessionOptionsSheet]
    B --> C[Game Specific Config]
    C --> D[PreGameSummaryView]
    D --> E[Game Session View]
    E --> F[SessionFinishView]
    F --> G[Summary / Feedback]
```

1. **`GameConfigurationView`**: Select target deck or tag filter.
2. **`SessionOptionsSheet`**: Configure universal parameters (duration, card goal, order, TTS rate).
3. **`Game-Specific Config`**: Game-customized settings (e.g., `linkerTargetMode` for Column Connect).
4. **`PreGameSummaryView`**: Final confirmation screen before countdown.
5. **`Game Session View`**: Interactive gameplay view driven by `GameSessionViewModel`.
6. **`SessionFinishView`**: Summary statistics, score, accuracy, and XP earned.
7. **Feedback / Sync**: Save user performance activity via `UserActivity` model.

---

## 2. Game Types & Mechanics

| Game Mode | Mechanics | ViewModel | Card Queue |
|---|---|---|---|
| **Flashcards** | Flip cards, SRS grading (Relearn/Learned) | Stateless View | `SmartSessionManager` |
| **Memory Match** | 4x4 grid pair matching (mult. of 8 cards) | `MemoryGameView` state | Internal shuffle |
| **Story Mode** | Page-by-page linear story reading | Reuses Flashcard view | Sequential order |
| **Multiple Choice** | 4-option vocabulary quizzes | Stateless View | `SmartSessionManager` |
| **Audio Cloze** | Listening fill-in-the-blank challenge | Stateless View | `SmartSessionManager` |
| **Column Connect (Linker)** | 3-round matching (Word, Image, Audio) | `LinkerGameViewModel` | Per-round queue |
| **Word Crush** | Tile/grid vocabulary clearing | `WordCrushViewModel` | Custom grid logic |
| **Word Order** (story decks) | Tap shuffled tokens to rebuild a sentence | `WordOrderGameViewModel` | Own deck, one card per sentence |
| **Scene Ordering** (story decks) | Drag or move scenes of a chapter into order | `SceneOrderGameViewModel` | Own deck, one card per round of 3-5 scenes |

---

## 3. Session Settings Guidelines

- **Universal Settings**: `sessionDuration`, `sessionCardGoal`, `order` (Sequential, Random, Smart Queue), `useTTSFallback`, `ttsRate`.
- **Virtual Decks**: `DataManager.createVirtualDeck()` generates tag-filtered transient card lists without mutating local database records. Story flashcard decks are also virtual: `PublishedStoryFlashcardDeckBuilder` builds them from a published package, `DataManager.registerVirtualDeck` caches them, and `GameView` opens them locked to flashcards without changing the learner's last bundled deck.
- **Card Constraints**: Memory Match card goal must be a multiple of 8.

---

## 4. Story Vocabulary Games

Story games reuse the same lifecycle. `PublishedStoryGameDeckBuilder` builds a locked virtual deck from a published story, keeping cards with distinct words and translations. `GameView(locksDeck: true, startsAtGameSelection: true)` opens at game selection with only the supported games and never falls back to a bundled deck.

- **Eligibility**: `StoryGameProfile` is the only place for thresholds. Story Mode from 1 card; Memory Match, Column Connect, Multiple Choice, and Word Rain from 3; Word Crush from 6. Grid sizes, Word Rain word counts, and Multiple Choice option counts are limited to what the deck supports, and `clamp` fixes saved options.
- **Pictures and audio**: several words can share one scene image, so picture modes and the Column Connect image round use one card per image. Picture options need enough distinct images; **Audio Only** and the Column Connect audio round need audio on every card. Story images load through `DataManager.loadImage`.
- **Multiple Choice**: story cards use text answers, with wrong answers chosen deterministically (same part of speech, close CEFR level, no duplicate meanings).
- **Story Mode**: offered only for story decks, in story order, with translations as a hint.
- **Listening Challenge**: plays its own deck (`PublishedStoryClozeDeckBuilder`), one card per `learning_manifest.cloze` entry with the `audio_cloze` capability and a recording, passed to `GameView` through `gameDecks`. `ClozeManager` uses the card's `PreparedCloze` (token-range blank, published wrong answers, no padding) and keeps its current behavior for bundled decks. Offered from 3 usable exercises; option counts and **Word then Sentence** follow what every card supports.

- **Word Order and Scene Ordering**: each plays its own deck (`PublishedStoryOrderingDeckBuilder`, passed through `gameDecks` like Listening Challenge), built from text units with the `word_order` capability (3-12 tokens, not all identical) and from rounds of 3-5 consecutive scenes when the story has `scene_ordering`. Both are story-only, have their own settings page (`OrderingConfigView`: Word Order sentence audio, translation hint and play after answer; Scene Ordering pictures, first line and per-scene speaker button, with fixed defaults on `GameConfiguration`), play up to 10 rounds with no smart queue, and allow one retry after a wrong **Check** before showing the correct order. Every drag has a tap or accessibility action. Round state and shuffling live in `OrderingGameViewModels.swift`; `OrderingRules` holds the attempt and round limits.

See [`05-VOCABULARY-GAMES.md`](../../docs/governance/architecture/05-VOCABULARY-GAMES.md).
