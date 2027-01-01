import Foundation

/// Builds the locked vocabulary decks used by the story games.
///
/// The cards come from the same published vocabulary as the story flashcards, reduced to cards with
/// distinct words and distinct translations so matching games are never ambiguous.
enum PublishedStoryGameDeckBuilder {
    typealias Scope = PublishedStoryFlashcardDeckBuilder.Scope

    struct Choice: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let cardCount: Int
        /// What `cardCount` counts: words, or listening exercises when the story has no vocabulary games.
        let noun: String
        let scope: Scope
    }

    static let folderPrefix = "story-games-"

    static func folderName(for rowID: UUID) -> String {
        folderPrefix + rowID.uuidString.lowercased()
    }

    static func deckID(rowID: UUID, scope: Scope) -> String {
        switch scope {
        case .wholeStory:
            return "story-games:\(rowID.uuidString.lowercased()):whole"
        case .chapter(let chapterID):
            return "story-games:\(rowID.uuidString.lowercased()):\(chapterID)"
        }
    }

    /// True when the whole story supports at least one game.
    static func canPlay(_ story: PublishedStoryAdapter) -> Bool {
        choice(for: story, scope: .wholeStory, id: "whole", title: "Whole Story") != nil
    }

    static func choices(for story: PublishedStoryAdapter) -> [Choice] {
        guard let whole = choice(for: story, scope: .wholeStory, id: "whole", title: "Whole Story") else { return [] }
        var result = [whole]
        for chapter in story.chapters {
            if let item = choice(for: story, scope: .chapter(chapter.id), id: chapter.id, title: chapter.title) {
                result.append(item)
            }
        }
        return result
    }

    private static func choice(for story: PublishedStoryAdapter, scope: Scope, id: String, title: String) -> Choice? {
        let vocabulary = vocabularyDeck(for: story, scope: scope)
        if !vocabulary.supportedModesOrEmpty.isEmpty {
            return Choice(id: id, title: title, cardCount: vocabulary.cards.count, noun: "word", scope: scope)
        }
        // A story with too few words for the vocabulary games can still offer the games that play their own deck.
        for (deck, noun) in [
            (PublishedStoryClozeDeckBuilder.build(story: story, scope: scope), "listening exercise"),
            (PublishedStoryOrderingDeckBuilder.buildWordOrder(story: story, scope: scope), "sentence"),
            (PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: scope), "scene round")
        ] where deck.supportedModesOrEmpty.isEmpty == false {
            return Choice(id: id, title: title, cardCount: deck.cards.count, noun: noun, scope: scope)
        }
        return nil
    }

    /// The vocabulary deck, or an empty one when the story has no flashcard vocabulary.
    static func vocabularyDeck(for story: PublishedStoryAdapter, scope: Scope) -> CardDeck {
        guard story.hasLearningCapability("flashcards") else {
            var empty = build(story: story, scope: scope)
            empty.cards = []
            return refreshingModes(of: empty)
        }
        return build(story: story, scope: scope)
    }

    /// The decks of the games that play their own cards, for the same scope: Listening Challenge, Word Order and
    /// Scene Ordering. A game with no exercises is left out.
    static func ownDecks(story: PublishedStoryAdapter, scope: Scope) -> [GameConfiguration.GameType: CardDeck] {
        let decks: [GameConfiguration.GameType: CardDeck] = [
            .audioCloze: PublishedStoryClozeDeckBuilder.build(story: story, scope: scope),
            .wordOrder: PublishedStoryOrderingDeckBuilder.buildWordOrder(story: story, scope: scope),
            .sceneOrdering: PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: scope)
        ]
        return decks.filter { !$0.value.cards.isEmpty }
    }

    /// Recomputes what an own-deck game supports after its media is prepared.
    static func refreshingOwnDeck(_ deck: CardDeck, for type: GameConfiguration.GameType) -> CardDeck {
        type == .audioCloze
            ? PublishedStoryClozeDeckBuilder.refreshingModes(of: deck)
            : PublishedStoryOrderingDeckBuilder.refreshingModes(of: deck)
    }

    static func build(story: PublishedStoryAdapter, scope: Scope) -> CardDeck {
        var deck = PublishedStoryFlashcardDeckBuilder.build(story: story, scope: scope)
        deck.id = deckID(rowID: story.rowID, scope: scope)
        deck.baseFolderName = folderName(for: story.rowID)
        deck.cards = StoryGameProfile.distinctCards(deck.cards)
        for index in deck.cards.indices { deck.cards[index].order = index }
        return refreshingModes(of: deck)
    }

    /// Recomputes the games a deck supports. Call again after media is prepared, because a failed
    /// download removes a card's picture or audio.
    static func refreshingModes(of deck: CardDeck) -> CardDeck {
        var updated = deck
        updated.supportedModes = StoryGameProfile(cards: deck.cards).supportedModes
        updated.description = "\(deck.cards.count) words from this story"
        return updated
    }

    static func metadata(for deck: CardDeck) -> DeckMetadata {
        DeckMetadata(
            id: deck.id,
            title: deck.title,
            description: deck.description,
            language: deck.language,
            level: deck.level,
            proficiencyLevel: deck.proficiencyLevel,
            folderName: "Virtual",
            filename: "\(deck.id).json",
            supportedModes: deck.supportedModes ?? [],
            gameConfiguration: deck.gameConfiguration,
            coverImage: deck.coverImage
        )
    }

    /// The games to list, in menu order.
    static func gameTypes(for deck: CardDeck) -> [GameConfiguration.GameType] {
        gameTypes(forDecks: [deck])
    }

    /// The games to list for several decks, in menu order.
    static func gameTypes(forDecks decks: [CardDeck]) -> [GameConfiguration.GameType] {
        let modes = decks.reduce(into: Set<GameConfiguration.GameType>()) { $0.formUnion($1.supportedModes ?? []) }
        return StoryGameProfile.candidateGames.filter { modes.contains($0) }
    }
}

extension CardDeck {
    fileprivate var supportedModesOrEmpty: Set<GameConfiguration.GameType> { supportedModes ?? [] }
}
