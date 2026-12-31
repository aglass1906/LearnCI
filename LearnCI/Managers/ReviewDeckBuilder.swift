import Foundation
import SwiftData

/// Builds the cards of a spaced review: saved study words and the cards of story decks the learner has
/// studied. Story content is read only through `PublishedStoryAdapter`; nothing here calls AI.
@MainActor
struct ReviewDeckBuilder {
    enum Outcome {
        case deck(CardDeck)
        case nothingDue
    }

    let library: PublishedStoryLibrary
    let userID: String
    let context: ModelContext
    let catalog: StoryCardMediaCatalog
    let now: Date

    init(
        library: PublishedStoryLibrary,
        userID: String,
        context: ModelContext,
        now: Date = Date(),
        catalog: StoryCardMediaCatalog = .shared
    ) {
        self.library = library
        self.userID = userID
        self.context = context
        self.now = now
        self.catalog = catalog
    }

    static let folderName = PublishedStorySavedItems.folderName

    // MARK: Cards of saved items

    /// Story items play the clip and show the image resolved from the current package. A sentence card has
    /// the sentence on the front and its translation on the back.
    static func card(for word: SavedStudyWord, files: PublishedStorySavedItems.Files?) -> LearningCard {
        let isStoryItem = word.sourceType == .story && word.sourceReference != nil
        return LearningCard(
            id: word.id.uuidString,
            wordTarget: word.word,
            wordNative: word.translation ?? "",
            sentenceTarget: word.isStorySentence ? "" : (word.sentenceTarget ?? ""),
            sentenceNative: word.isStorySentence ? "" : (word.sentenceNative ?? ""),
            audioWordFile: isStoryItem ? (word.isStorySentence ? files?.sentenceAudio : files?.wordAudio) : word.audioWordFile,
            audioSentenceFile: isStoryItem ? (word.isStorySentence ? nil : files?.sentenceAudio) : word.audioSentenceFile,
            mediaFile: files?.image,
            type: .standard,
            order: 0,
            usage: nil,
            tags: [word.sourceType.label, word.partOfSpeech, word.level].compactMap { $0 },
            isMastered: nil,
            // The save control reads the reference, so a saved story item shows as saved here.
            sourceReference: isStoryItem ? word.sourceReference : nil,
            reviewKey: word.reviewKey
        )
    }

    static func deck(
        id: String = "saved_study_words_\(UUID().uuidString)",
        title: String,
        cards: [LearningCard],
        language: Language,
        nativeLanguage: Language? = nil,
        hasStoryMedia: Bool
    ) -> CardDeck {
        CardDeck(
            id: id,
            language: language,
            level: .beginner,
            title: title,
            description: "\(cards.count) saved words",
            cards: cards,
            supportedModes: [.flashcards],
            baseFolderName: hasStoryMedia ? folderName : nil,
            nativeLanguage: nativeLanguage
        )
    }

    static func metadata(for deck: CardDeck) -> DeckMetadata {
        DeckMetadata(
            id: deck.id,
            title: deck.title,
            description: deck.description,
            language: deck.language,
            level: deck.level,
            proficiencyLevel: nil,
            folderName: "Virtual",
            filename: "\(deck.id).json",
            supportedModes: [.flashcards],
            gameConfiguration: nil,
            coverImage: nil
        )
    }

    // MARK: Due deck

    /// The cards due now in `languageCode` (any language when nil), oldest due first. Cards whose story is
    /// unavailable, or whose saved word was deleted, are skipped; their schedule is kept.
    func dueDeck(scope: ReviewScope, languageCode: String?) async -> Outcome {
        let due = dueKeys(languageCode: languageCode)
        guard !due.isEmpty else { return .nothingDue }

        var cards: [ReviewKey: LearningCard] = [:]
        var nativeLanguage: Language?

        let words = savedWords(for: Set(due.map(\.key)))
        await addSavedCards(words, to: &cards)

        if scope == .all {
            let missing = Set(due.map(\.key)).subtracting(cards.keys)
            nativeLanguage = await addStoryDeckCards(missing: missing, to: &cards)
        }
        guard !Task.isCancelled else { return .nothingDue }

        let ordered = due.compactMap { cards[$0.key] }
        guard let first = ordered.first, let firstKey = first.reviewKey else { return .nothingDue }
        let language = Language.fromStoredValue(firstKey.languageCode)
        let usesStoryMedia = ordered.contains { $0.sourceReference != nil }
        var deck = Self.deck(
            id: "review_due_\(UUID().uuidString)",
            title: "Review Due",
            cards: ordered,
            language: language,
            nativeLanguage: nativeLanguage,
            hasStoryMedia: usesStoryMedia
        )
        deck.description = "\(ordered.count) due"
        return .deck(deck)
    }

    private func dueKeys(languageCode: String?) -> [(key: ReviewKey, dueAt: Date)] {
        let descriptor = FetchDescriptor<ReviewSchedule>(predicate: #Predicate { $0.userID == userID })
        var soonest: [ReviewKey: Date] = [:]
        for schedule in (try? context.fetch(descriptor)) ?? [] where schedule.dueAt <= now {
            let key = schedule.key
            if let languageCode, key.languageCode != Language.code(fromStoredValue: languageCode) { continue }
            soonest[key] = min(soonest[key] ?? schedule.dueAt, schedule.dueAt)
        }
        return soonest.map { (key: $0.key, dueAt: $0.value) }.sorted {
            $0.dueAt == $1.dueAt ? $0.key.lemma < $1.key.lemma : $0.dueAt < $1.dueAt
        }
    }

    /// One saved word per key. If the same lemma was saved from two sources, the earlier save is used.
    private func savedWords(for keys: Set<ReviewKey>) -> [SavedStudyWord] {
        let descriptor = FetchDescriptor<SavedStudyWord>(
            predicate: #Predicate { $0.userID == userID },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        var seen = Set<ReviewKey>()
        return ((try? context.fetch(descriptor)) ?? []).filter { word in
            guard let key = word.reviewKey, keys.contains(key) else { return false }
            return seen.insert(key).inserted
        }
    }

    private func addSavedCards(_ words: [SavedStudyWord], to cards: inout [ReviewKey: LearningCard]) async {
        var files: [UUID: PublishedStorySavedItems.Files] = [:]
        let storyWords = words.filter { $0.sourceType == .story && $0.sourceReference != nil }
        let items = PublishedStorySavedItems(library: library, userID: userID, context: context, catalog: catalog)
        for (sourceID, group) in Dictionary(grouping: storyWords, by: \.sourceId) {
            guard !Task.isCancelled else { return }
            guard case .story(let story) = await items.load(sourceID: sourceID) else { continue }
            files.merge(await items.prepare(group, in: story)) { _, new in new }
        }
        for word in words {
            guard let key = word.reviewKey else { continue }
            cards[key] = Self.card(for: word, files: files[word.id])
        }
    }

    /// Fills `cards` for keys with no saved word from the story decks the learner has studied. Returns the
    /// native language of the first story used.
    private func addStoryDeckCards(missing: Set<ReviewKey>, to cards: inout [ReviewKey: LearningCard]) async -> Language? {
        guard !missing.isEmpty else { return nil }
        let descriptor = FetchDescriptor<StudiedStoryDeck>(
            predicate: #Predicate { $0.userID == userID },
            sortBy: [SortDescriptor(\.lastStudiedAt, order: .reverse)]
        )
        var remaining = missing
        var native: Language?
        for studied in (try? context.fetch(descriptor)) ?? [] {
            guard !Task.isCancelled, !remaining.isEmpty else { break }
            let wanted = remaining.intersection(studied.keys)
            guard !wanted.isEmpty,
                  let rowID = UUID(uuidString: studied.publishedStoryID),
                  let story = try? await library.open(id: rowID, userID: userID, context: context) else { continue }

            var deck = PublishedStoryFlashcardDeckBuilder.build(story: story, scope: studied.scope)
            deck.cards = deck.cards.filter { card in card.reviewKey.map(wanted.contains) ?? false }
            guard !deck.cards.isEmpty else { continue }

            let preparer = PublishedStoryFlashcardPreparer(story: story, mediaCache: library.mediaCache, catalog: catalog)
            if let prepared = try? await preparer.prepare(deck: deck, progress: { _ in }) {
                deck = prepared
            }
            for card in deck.cards {
                guard let key = card.reviewKey else { continue }
                cards[key] = rehomed(card, from: deck.baseFolderName, rowID: rowID)
                remaining.remove(key)
            }
            native = native ?? Language.fromStoredValue(story.nativeLanguage)
        }
        return native
    }

    /// A review deck has one media folder, so a story card's files are registered again under it with names
    /// that cannot collide with another story's.
    private func rehomed(_ card: LearningCard, from folder: String?, rowID: UUID) -> LearningCard {
        let prefix = "review-\(rowID.uuidString.lowercased())-"
        var card = card
        func move(_ name: String?) -> String? {
            guard let name, let clip = catalog.clip(folderName: folder, filename: name) else { return nil }
            catalog.register(folderName: Self.folderName, filename: prefix + name, url: clip.url, start: clip.start, end: clip.end)
            return prefix + name
        }
        card.mediaFile = move(card.mediaFile)
        card.audioWordFile = move(card.audioWordFile)
        card.audioSentenceFile = move(card.audioSentenceFile)
        card.id = prefix + card.id
        return card
    }
}
