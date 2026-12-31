import Foundation

/// Builds on-device flashcard decks from a published story's vocabulary.
nonisolated enum PublishedStoryFlashcardDeckBuilder {
    enum Scope: Equatable, Hashable, Sendable {
        case wholeStory
        case chapter(String)
    }

    struct Choice: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let cardCount: Int
        let scope: Scope
    }

    static let folderPrefix = "story-flashcards-"

    static func folderName(for rowID: UUID) -> String {
        folderPrefix + rowID.uuidString.lowercased()
    }

    static func deckID(rowID: UUID, scope: Scope) -> String {
        switch scope {
        case .wholeStory:
            return "story-flashcards:\(rowID.uuidString.lowercased()):whole"
        case .chapter(let chapterID):
            return "story-flashcards:\(rowID.uuidString.lowercased()):\(chapterID)"
        }
    }

    /// The story row and scope a deck ID was built from, or nil for any other deck.
    static func target(ofDeckID id: String) -> (rowID: UUID, scope: Scope)? {
        let parts = id.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == "story-flashcards",
              let rowID = UUID(uuidString: parts[1]), !parts[2].isEmpty else { return nil }
        return (rowID, parts[2] == "whole" ? .wholeStory : .chapter(parts[2]))
    }

    static func canStudy(_ story: PublishedStoryAdapter) -> Bool {
        story.hasLearningCapability("flashcards") && !build(story: story, scope: .wholeStory).cards.isEmpty
    }

    static func choices(for story: PublishedStoryAdapter) -> [Choice] {
        var result: [Choice] = []
        let whole = build(story: story, scope: .wholeStory)
        guard !whole.cards.isEmpty else { return [] }
        result.append(Choice(id: "whole", title: "Whole Story", cardCount: whole.cards.count, scope: .wholeStory))
        for chapter in story.chapters {
            let deck = build(story: story, scope: .chapter(chapter.id))
            guard !deck.cards.isEmpty else { continue }
            result.append(Choice(id: chapter.id, title: chapter.title, cardCount: deck.cards.count, scope: .chapter(chapter.id)))
        }
        return result
    }

    static func build(story: PublishedStoryAdapter, scope: Scope) -> CardDeck {
        let entries = usableEntries(in: story, scope: scope)
        let merged = mergeByLemma(entries, story: story)
        let cards = merged.enumerated().compactMap { index, group -> LearningCard? in
            makeCard(from: group, story: story, order: index)
        }
        let language = Language.fromStoredValue(story.targetLanguage)
        let native = Language.fromStoredValue(story.nativeLanguage)
        let title: String
        let description: String
        switch scope {
        case .wholeStory:
            title = story.metadata.title
            description = "\(cards.count) words from this story"
        case .chapter(let chapterID):
            let chapterTitle = story.chapter(chapterID)?.title ?? chapterID
            title = "\(story.metadata.title) · \(chapterTitle)"
            description = "\(cards.count) words from \(chapterTitle)"
        }
        return CardDeck(
            id: deckID(rowID: story.rowID, scope: scope),
            language: language,
            level: story.metadata.level.flatMap { learningLevel(from: $0) },
            title: title,
            description: description,
            cards: cards,
            proficiencyLevel: story.metadata.level.flatMap { proficiency(from: $0) },
            supportedModes: [.flashcards],
            gameConfiguration: nil,
            defaults: nil,
            coverImage: nil,
            baseFolderName: folderName(for: story.rowID),
            nativeLanguage: native
        )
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
            supportedModes: deck.supportedModes ?? [.flashcards],
            gameConfiguration: deck.gameConfiguration,
            coverImage: deck.coverImage
        )
    }

    // MARK: - Building

    private static func usableEntries(in story: PublishedStoryAdapter, scope: Scope) -> [PublishedStoryV1.VocabularyEntry] {
        story.vocabulary.filter { entry in
            guard let translation = entry.translation?.trimmingCharacters(in: .whitespacesAndNewlines), !translation.isEmpty else {
                return false
            }
            if case .chapter(let chapterID) = scope, entry.chapterID != chapterID { return false }
            return firstOccurrence(of: entry, in: story) != nil
        }
    }

    private static func mergeByLemma(
        _ entries: [PublishedStoryV1.VocabularyEntry],
        story: PublishedStoryAdapter
    ) -> [[PublishedStoryV1.VocabularyEntry]] {
        var order: [String] = []
        var groups: [String: [PublishedStoryV1.VocabularyEntry]] = [:]
        let sorted = entries.sorted { lhs, rhs in
            let left = firstOccurrence(of: lhs, in: story)
            let right = firstOccurrence(of: rhs, in: story)
            let leftOrder = left.map { story.readingOrder(ofUnit: $0.textUnitID) } ?? Int.max
            let rightOrder = right.map { story.readingOrder(ofUnit: $0.textUnitID) } ?? Int.max
            if leftOrder != rightOrder { return leftOrder < rightOrder }
            return lhs.id < rhs.id
        }
        for entry in sorted {
            let key = normalizedLemma(entry.lemma)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(entry)
        }
        return order.compactMap { groups[$0] }
    }

    private static func makeCard(
        from group: [PublishedStoryV1.VocabularyEntry],
        story: PublishedStoryAdapter,
        order: Int
    ) -> LearningCard? {
        guard let entry = group.first, let occurrence = firstOccurrence(of: entry, in: story),
              let unit = story.unit(occurrence.textUnitID),
              let translation = entry.translation?.trimmingCharacters(in: .whitespacesAndNewlines),
              !translation.isEmpty else { return nil }

        let passage = passage(for: occurrence, unit: unit, story: story)
        let clip = story.clip(forUnit: unit.id)
        let wordTimings = clip.flatMap { wordTiming(for: occurrence.tokenID, in: $0) }

        var card = LearningCard(
            id: entry.id,
            wordTarget: entry.lemma,
            wordNative: translation,
            sentenceTarget: passage.target,
            sentenceNative: passage.native,
            audioWordFile: wordTimings == nil ? nil : "\(entry.id)-word.mp3",
            audioSentenceFile: clip == nil ? nil : "\(entry.id)-sentence.mp3",
            mediaFile: story.image(forScene: unit.sceneID) == nil ? nil : "\(entry.id)-image",
            order: order,
            sourceReference: LearningCardSourceReference(
                publishedStoryID: story.rowID.uuidString.lowercased(),
                storyID: story.package.storyID,
                contentRevision: story.package.contentRevision,
                languageCode: story.targetLanguage,
                chapterID: unit.chapterID,
                sceneID: unit.sceneID,
                textUnitID: unit.id,
                contentHash: unit.contentHash,
                tokenID: occurrence.tokenID,
                vocabularyID: entry.id,
                spokenUnitID: clip?.id
            )
        )
        card.reviewKey = ReviewKey(languageCode: story.targetLanguage, text: entry.lemma)
        card.type = .standard
        card.partOfSpeech = entry.partOfSpeech
        card.cefrLevel = entry.estimatedCefr
        return card
    }

    static func firstOccurrence(
        of entry: PublishedStoryV1.VocabularyEntry,
        in story: PublishedStoryAdapter
    ) -> PublishedStoryV1.VocabularyOccurrence? {
        entry.occurrences.min { lhs, rhs in
            let left = story.readingOrder(ofUnit: lhs.textUnitID)
            let right = story.readingOrder(ofUnit: rhs.textUnitID)
            if left != right { return left < right }
            return lhs.tokenID < rhs.tokenID
        }.flatMap { occurrence in
            story.unit(occurrence.textUnitID) == nil ? nil : occurrence
        }
    }

    struct Passage: Equatable {
        var target: String
        var native: String
        var targetStart: Int
        var targetEnd: Int
        var usedSentence: Bool
    }

    static func passage(
        for occurrence: PublishedStoryV1.VocabularyOccurrence,
        unit: PublishedStoryAdapter.Unit,
        story: PublishedStoryAdapter
    ) -> Passage {
        let whole = Passage(
            target: unit.text,
            native: unit.translation ?? "",
            targetStart: 0,
            targetEnd: unit.text.unicodeScalars.count,
            usedSentence: false
        )
        let targetSentences = PublishedStorySentenceSplitter.sentences(in: unit.text)
        guard targetSentences.count > 1 else { return whole }
        guard let translation = unit.translation else { return whole }
        let nativeSentences = PublishedStorySentenceSplitter.sentences(in: translation)
        guard nativeSentences.count == targetSentences.count else { return whole }

        let tokenStart = occurrence.characterStart
            ?? unit.tokens.first(where: { $0.id == occurrence.tokenID })?.characterStart
        guard let tokenStart,
              let index = targetSentences.firstIndex(where: { tokenStart >= $0.start && tokenStart < $0.end })
                ?? targetSentences.firstIndex(where: { tokenStart >= $0.start && tokenStart <= $0.end })
        else { return whole }

        let sentence = targetSentences[index]
        let clip = story.clip(forUnit: unit.id)
        let hasAudio = clip != nil
        let timingsCover = clip.map { clip in
            clip.wordTimings.contains { timing in
                timing.textUnitID == unit.id && overlaps(timing, start: sentence.start, end: sentence.end)
            }
        } ?? false
        guard !hasAudio || timingsCover else { return whole }

        return Passage(
            target: sentence.text,
            native: nativeSentences[index].text,
            targetStart: sentence.start,
            targetEnd: sentence.end,
            usedSentence: true
        )
    }

    static func wordTiming(for tokenID: String, in clip: PublishedStoryV1.SpokenUnit) -> PublishedStoryV1.WordTiming? {
        clip.wordTimings.first { $0.tokenID == tokenID }
    }

    static func sentenceRange(
        in clip: PublishedStoryV1.SpokenUnit,
        unitID: String,
        start: Int,
        end: Int
    ) -> (start: TimeInterval, end: TimeInterval)? {
        let timings = clip.wordTimings.filter { $0.textUnitID == unitID && overlaps($0, start: start, end: end) }
        guard let first = timings.map(\.startMs).min(), let last = timings.map(\.endMs).max(), last > first else { return nil }
        return (TimeInterval(first) / 1000, TimeInterval(last) / 1000)
    }

    private static func overlaps(_ timing: PublishedStoryV1.WordTiming, start: Int, end: Int) -> Bool {
        let timingStart = timing.characterStart ?? 0
        let timingEnd = timing.characterEnd ?? timingStart
        return timingStart < end && timingEnd > start
    }

    private static func normalizedLemma(_ lemma: String) -> String {
        lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func learningLevel(from level: String) -> LearningLevel? {
        switch level.uppercased() {
        case "L0", "0": return .superBeginner
        case "A1", "1": return .beginner
        case "A2", "B1", "2", "3": return .intermediate
        case "B2", "C1", "C2", "4", "5", "6": return .advanced
        default: return nil
        }
    }

    private static func proficiency(from level: String) -> Int? {
        switch level.uppercased() {
        case "L0", "0": return 0
        case "A1", "1": return 1
        case "A2", "2": return 2
        case "B1", "3": return 3
        case "B2", "4": return 4
        case "C1", "5": return 5
        case "C2", "6": return 6
        default: return Int(level)
        }
    }
}

/// Splits a passage into sentences using Unicode code-point offsets.
nonisolated enum PublishedStorySentenceSplitter {
    struct Sentence: Equatable {
        let text: String
        let start: Int
        let end: Int
    }

    static func sentences(in text: String) -> [Sentence] {
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty else { return [] }
        var result: [Sentence] = []
        var start = 0
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            let isEnd = scalar == "." || scalar == "!" || scalar == "?" || scalar == "…"
            if isEnd {
                var end = index + 1
                while end < scalars.count, CharacterSet.whitespacesAndNewlines.contains(scalars[end]) || scalars[end] == "\"" || scalars[end] == "”" {
                    end += 1
                }
                if let sentence = makeSentence(scalars, start: start, end: end) {
                    result.append(sentence)
                }
                start = end
                index = end
                continue
            }
            index += 1
        }
        if start < scalars.count, let sentence = makeSentence(scalars, start: start, end: scalars.count) {
            result.append(sentence)
        }
        return result
    }

    private static func makeSentence(_ scalars: [Unicode.Scalar], start: Int, end: Int) -> Sentence? {
        var lower = start
        var upper = end
        while lower < upper, CharacterSet.whitespacesAndNewlines.contains(scalars[lower]) { lower += 1 }
        while upper > lower, CharacterSet.whitespacesAndNewlines.contains(scalars[upper - 1]) { upper -= 1 }
        guard lower < upper else { return nil }
        let text = String(String.UnicodeScalarView(scalars[lower..<upper]))
        return Sentence(text: text, start: lower, end: upper)
    }
}
