import Foundation

/// Builds the Word Order and Scene Ordering decks from a published story.
///
/// Word Order makes one card per text unit with the `word_order` capability and 3 to 12 tokens. Scene Ordering
/// makes one card per round of 3 to 5 consecutive scenes of a chapter, when the story has the `scene_ordering`
/// capability. Each game plays its own deck, like Listening Challenge.
enum PublishedStoryOrderingDeckBuilder {
    typealias Scope = PublishedStoryFlashcardDeckBuilder.Scope

    static let wordOrderCapability = "word_order"
    static let sceneOrderingCapability = "scene_ordering"
    static let wordOrderFolderPrefix = "story-word-order-"
    static let sceneOrderFolderPrefix = "story-scene-order-"
    static let tokenCounts = 3...12
    static let sceneCounts = 3...5

    // MARK: - Identity

    static func wordOrderFolderName(for rowID: UUID) -> String {
        wordOrderFolderPrefix + rowID.uuidString.lowercased()
    }

    static func sceneOrderFolderName(for rowID: UUID) -> String {
        sceneOrderFolderPrefix + rowID.uuidString.lowercased()
    }

    static func wordOrderDeckID(rowID: UUID, scope: Scope) -> String {
        "story-word-order:\(rowID.uuidString.lowercased()):\(scopeKey(scope))"
    }

    static func sceneOrderDeckID(rowID: UUID, scope: Scope) -> String {
        "story-scene-order:\(rowID.uuidString.lowercased()):\(scopeKey(scope))"
    }

    private static func scopeKey(_ scope: Scope) -> String {
        switch scope {
        case .wholeStory: return "whole"
        case .chapter(let chapterID): return chapterID
        }
    }

    // MARK: - Word Order

    static func buildWordOrder(story: PublishedStoryAdapter, scope: Scope) -> CardDeck {
        var cards: [LearningCard] = []
        for page in story.pages {
            for unit in page.units {
                if case .chapter(let chapterID) = scope, unit.chapterID != chapterID { continue }
                guard !cards.contains(where: { $0.id == unit.id }),
                      let card = wordOrderCard(for: unit, story: story) else { continue }
                cards.append(card)
            }
        }
        for index in cards.indices { cards[index].order = index }
        return makeDeck(
            story: story, scope: scope, cards: cards,
            id: wordOrderDeckID(rowID: story.rowID, scope: scope),
            folder: wordOrderFolderName(for: story.rowID),
            modes: [.wordOrder]
        )
    }

    /// The token texts in sentence order when the unit can be played, or nil when it cannot: the unit needs the
    /// capability, 3 to 12 tokens that all have text, and at least two different tokens.
    static func wordOrderTokens(for unit: PublishedStoryAdapter.Unit) -> [String]? {
        let tokens = unit.tokens.map { tokenText($0, in: unit.text) }
        guard tokenCounts.contains(tokens.count), !tokens.contains(where: \.isEmpty),
              Set(tokens.map(normalized)).count > 1 else { return nil }
        return tokens
    }

    private static func tokenText(_ token: PublishedStoryV1.Token, in text: String) -> String {
        let published = token.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !published.isEmpty { return published }
        return CodePointRange.substring(of: text, start: token.characterStart, end: token.characterEnd)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func wordOrderCard(for unit: PublishedStoryAdapter.Unit, story: PublishedStoryAdapter) -> LearningCard? {
        guard story.unitHasCapability(unit.id, wordOrderCapability), let tokens = wordOrderTokens(for: unit) else { return nil }
        let clip = story.clip(forUnit: unit.id)
        var card = LearningCard(
            id: unit.id,
            wordTarget: unit.text,
            wordNative: unit.translation ?? "",
            sentenceTarget: unit.text,
            sentenceNative: unit.translation ?? "",
            audioSentenceFile: clip == nil ? nil : "\(unit.id)-sentence.mp3",
            sourceReference: sourceReference(story: story, chapterID: unit.chapterID, sceneID: unit.sceneID,
                                             textUnitID: unit.id, contentHash: unit.contentHash, clipID: clip?.id)
        )
        card.wordOrder = PreparedWordOrder(tokens: tokens, sentence: unit.text)
        return card
    }

    // MARK: - Scene Ordering

    static func buildSceneOrder(story: PublishedStoryAdapter, scope: Scope) -> CardDeck {
        var cards: [LearningCard] = []
        if story.hasLearningCapability(sceneOrderingCapability) {
            for chapter in story.chapters {
                if case .chapter(let chapterID) = scope, chapter.id != chapterID { continue }
                cards += sceneRounds(in: chapter, story: story)
            }
        }
        for index in cards.indices { cards[index].order = index }
        return makeDeck(
            story: story, scope: scope, cards: cards,
            id: sceneOrderDeckID(rowID: story.rowID, scope: scope),
            folder: sceneOrderFolderName(for: story.rowID),
            modes: [.sceneOrdering]
        )
    }

    /// Splits `count` consecutive scenes into rounds of 3 to 5, as evenly as possible. Fewer than 3 scenes make
    /// no round.
    static func roundSizes(forSceneCount count: Int) -> [Int] {
        guard count >= sceneCounts.lowerBound else { return [] }
        let rounds = (count + sceneCounts.upperBound - 1) / sceneCounts.upperBound
        let base = count / rounds
        let extra = count % rounds
        return (0..<rounds).map { $0 < extra ? base + 1 : base }
    }

    private static func sceneRounds(in chapter: PublishedStoryV1.Chapter, story: PublishedStoryAdapter) -> [LearningCard] {
        let scenes = chapter.scenes.filter { $0.sceneType == .scene }
        var cards: [LearningCard] = []
        var start = 0
        for size in roundSizes(forSceneCount: scenes.count) {
            let group = Array(scenes[start..<(start + size)])
            start += size
            let id = "scene-order:\(chapter.id):\(group[0].id)"
            let prepared = group.map { scene -> PreparedSceneOrder.Scene in
                let first = story.units(inScene: scene.id)
                    .first { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                let hasClip = first.flatMap { story.clip(forUnit: $0.id) } != nil
                return PreparedSceneOrder.Scene(
                    id: scene.id,
                    title: scene.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    firstLine: first?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    // Each picture and recording is saved under a name that belongs to this round and scene.
                    imageFile: story.image(forScene: scene.id) == nil ? nil : imageFilename(roundID: id, sceneID: scene.id),
                    firstLineUnitID: first?.id,
                    audioFile: hasClip ? "\(id)-\(scene.id)-audio.mp3" : nil
                )
            }
            var card = LearningCard(
                id: id,
                wordTarget: chapter.title,
                wordNative: "",
                sentenceTarget: "",
                sentenceNative: "",
                sourceReference: sourceReference(story: story, chapterID: chapter.id, sceneID: group[0].id,
                                                 textUnitID: "", contentHash: "", clipID: nil)
            )
            card.sceneOrder = PreparedSceneOrder(chapterTitle: chapter.title, scenes: prepared)
            cards.append(card)
        }
        return cards
    }

    static func imageFilename(roundID: String, sceneID: String) -> String {
        "\(roundID)-\(sceneID)-image"
    }

    // MARK: - Decks

    /// Recomputes what a deck supports. Call again after media is prepared.
    static func refreshingModes(of deck: CardDeck) -> CardDeck {
        var updated = deck
        updated.supportedModes = StoryGameProfile(cards: deck.cards).supportedModes
        let isScenes = deck.cards.contains { $0.sceneOrder != nil }
        updated.description = isScenes
            ? "\(deck.cards.count) scene rounds from this story"
            : "\(deck.cards.count) sentences from this story"
        return updated
    }

    static func isPlayable(_ deck: CardDeck) -> Bool {
        !(deck.supportedModes ?? []).isEmpty
    }

    private static func makeDeck(
        story: PublishedStoryAdapter,
        scope: Scope,
        cards: [LearningCard],
        id: String,
        folder: String,
        modes: Set<GameConfiguration.GameType>
    ) -> CardDeck {
        let title: String
        switch scope {
        case .wholeStory:
            title = story.metadata.title
        case .chapter(let chapterID):
            title = "\(story.metadata.title) · \(story.chapter(chapterID)?.title ?? chapterID)"
        }
        let deck = CardDeck(
            id: id,
            language: Language.fromStoredValue(story.targetLanguage),
            level: story.metadata.level.flatMap { PublishedStoryFlashcardDeckBuilder.learningLevel(from: $0) },
            title: title,
            description: "",
            cards: cards,
            proficiencyLevel: story.metadata.level.flatMap { PublishedStoryFlashcardDeckBuilder.proficiency(from: $0) },
            supportedModes: modes,
            gameConfiguration: nil,
            defaults: nil,
            coverImage: nil,
            baseFolderName: folder,
            nativeLanguage: Language.fromStoredValue(story.nativeLanguage)
        )
        return refreshingModes(of: deck)
    }

    private static func sourceReference(
        story: PublishedStoryAdapter,
        chapterID: String,
        sceneID: String,
        textUnitID: String,
        contentHash: String,
        clipID: String?
    ) -> LearningCardSourceReference {
        LearningCardSourceReference(
            publishedStoryID: story.rowID.uuidString.lowercased(),
            storyID: story.package.storyID,
            contentRevision: story.package.contentRevision,
            languageCode: story.targetLanguage,
            chapterID: chapterID,
            sceneID: sceneID,
            textUnitID: textUnitID,
            contentHash: contentHash,
            tokenID: nil,
            vocabularyID: nil,
            spokenUnitID: clipID
        )
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
