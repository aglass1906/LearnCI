import Foundation

/// Builds the locked vocabulary decks used by the story games.
///
/// The cards come from the same published vocabulary as the story flashcards, reduced to cards with
/// distinct words and distinct translations so matching games are never ambiguous.
enum PublishedStoryGameDeckBuilder {
    typealias Scope = PublishedStoryFlashcardDeckBuilder.Scope
    typealias Choice = PublishedStoryFlashcardDeckBuilder.Choice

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
        story.hasLearningCapability("flashcards") && !build(story: story, scope: .wholeStory).supportedModesOrEmpty.isEmpty
    }

    static func choices(for story: PublishedStoryAdapter) -> [Choice] {
        guard story.hasLearningCapability("flashcards") else { return [] }
        let whole = build(story: story, scope: .wholeStory)
        guard !whole.supportedModesOrEmpty.isEmpty else { return [] }
        var result = [Choice(id: "whole", title: "Whole Story", cardCount: whole.cards.count, scope: .wholeStory)]
        for chapter in story.chapters {
            let deck = build(story: story, scope: .chapter(chapter.id))
            guard !deck.supportedModesOrEmpty.isEmpty else { continue }
            result.append(Choice(id: chapter.id, title: chapter.title, cardCount: deck.cards.count, scope: .chapter(chapter.id)))
        }
        return result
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
        let modes = deck.supportedModes ?? []
        return StoryGameProfile.candidateGames.filter { modes.contains($0) }
    }
}

extension CardDeck {
    fileprivate var supportedModesOrEmpty: Set<GameConfiguration.GameType> { supportedModes ?? [] }
}
