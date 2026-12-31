import Foundation

/// What a story's vocabulary deck can support in the vocabulary games.
///
/// This is the single place that records the eligibility thresholds. A game or game option is
/// offered only when the deck has enough distinct content for it.
struct StoryGameProfile: Equatable, Sendable {
    enum Threshold {
        static let memoryMatch = 3
        static let columnConnect = 3
        static let multipleChoice = 3
        static let wordRain = 3
        static let wordCrush = 6
        static let storyMode = 1
        /// Distinct images needed for a picture round or picture mode.
        static let columnConnectImages = 3
        static let memoryMatchImages = 3
    }

    /// Games a story deck can offer here. Listening Challenge and the ordering games belong to later stories.
    static let candidateGames: [GameConfiguration.GameType] = [
        .memoryMatch, .multipleChoice, .linker, .wordCrush, .wordRain, .story
    ]

    let cardCount: Int
    let distinctImageCount: Int
    let allCardsHaveWordAudio: Bool
    let allCardsHaveAudio: Bool

    init(cards: [LearningCard]) {
        cardCount = cards.count
        distinctImageCount = Set(cards.compactMap(Self.imageKey)).count
        allCardsHaveWordAudio = !cards.isEmpty && cards.allSatisfy { $0.audioWordFile != nil }
        allCardsHaveAudio = !cards.isEmpty && cards.allSatisfy { $0.audioSentenceFile != nil || $0.audioWordFile != nil }
    }

    // MARK: - Games

    var supportedModes: Set<GameConfiguration.GameType> {
        var modes: Set<GameConfiguration.GameType> = []
        if cardCount >= Threshold.storyMode { modes.insert(.story) }
        if cardCount >= Threshold.memoryMatch { modes.insert(.memoryMatch) }
        if cardCount >= Threshold.columnConnect { modes.insert(.linker) }
        if cardCount >= Threshold.multipleChoice { modes.insert(.multipleChoice) }
        if cardCount >= Threshold.wordRain { modes.insert(.wordRain) }
        if cardCount >= Threshold.wordCrush { modes.insert(.wordCrush) }
        return modes
    }

    // MARK: - Options

    var memoryMatchModes: [GameConfiguration.MemoryMatchMode] {
        var modes: [GameConfiguration.MemoryMatchMode] = [.wordToWord]
        if distinctImageCount >= Threshold.memoryMatchImages {
            modes += [.wordToPicture, .pictureToWord]
        }
        return modes
    }

    var linkerRounds: [LinkerRoundType] {
        var rounds: [LinkerRoundType] = [.word]
        if distinctImageCount >= Threshold.columnConnectImages { rounds.append(.image) }
        if allCardsHaveWordAudio && cardCount >= Threshold.columnConnect { rounds.append(.audio) }
        return rounds
    }

    var multipleChoiceOptionCounts: [Int] {
        (2...4).filter { $0 <= cardCount }
    }

    var multipleChoiceStimulusModes: [GameConfiguration.MultipleChoiceStimulusMode] {
        var modes: [GameConfiguration.MultipleChoiceStimulusMode] = [.sentenceAndAudio, .wordAndAudio]
        if allCardsHaveAudio { modes.insert(.audioOnly, at: 1) }
        return modes
    }

    var wordCrushGridSizes: [GameConfiguration.WordCrushGridSize] {
        GameConfiguration.WordCrushGridSize.allCases.filter { $0.pairCount <= cardCount }
    }

    var wordCrushDisplayModes: [GameConfiguration.WordCrushDisplayMode] {
        var modes: [GameConfiguration.WordCrushDisplayMode] = [.wordToWord, .wordToSentence]
        let smallestGrid = GameConfiguration.WordCrushGridSize.small.pairCount
        if distinctImageCount >= smallestGrid { modes.append(.imageToWord) }
        return modes
    }

    var wordRainWordCounts: ClosedRange<Int> {
        2...max(2, min(5, cardCount))
    }

    /// Brings the learner's saved options inside what this deck supports.
    func clamp(_ config: inout GameConfiguration) {
        if !memoryMatchModes.contains(config.memoryMatchMode) {
            config.memoryMatchMode = memoryMatchModes[0]
        }
        if !multipleChoiceOptionCounts.contains(config.multipleChoiceOptionCount),
           let largest = multipleChoiceOptionCounts.last {
            config.multipleChoiceOptionCount = largest
        }
        if !multipleChoiceStimulusModes.contains(config.multipleChoiceStimulusMode) {
            config.multipleChoiceStimulusMode = multipleChoiceStimulusModes[0]
        }
        if !wordCrushGridSizes.contains(config.wordCrushGridSize), let largest = wordCrushGridSizes.last {
            config.wordCrushGridSize = largest
        }
        if !wordCrushDisplayModes.contains(config.wordCrushDisplayMode) {
            config.wordCrushDisplayMode = wordCrushDisplayModes[0]
        }
        config.wordRainWordCount = min(max(config.wordRainWordCount, wordRainWordCounts.lowerBound), wordRainWordCounts.upperBound)
    }

    // MARK: - Card helpers

    /// Cards with distinct words and distinct translations, in their original order.
    static func distinctCards(_ cards: [LearningCard]) -> [LearningCard] {
        var words = Set<String>()
        var translations = Set<String>()
        var result: [LearningCard] = []
        for card in cards {
            let word = normalized(card.wordTarget)
            let translation = normalized(card.wordNative)
            guard !word.isEmpty, !translation.isEmpty else { continue }
            guard !words.contains(word), !translations.contains(translation) else { continue }
            words.insert(word)
            translations.insert(translation)
            result.append(card)
        }
        return result
    }

    /// Identifies the picture a card shows. Several words can share one scene image.
    static func imageKey(_ card: LearningCard) -> String? {
        guard let media = card.mediaFile, !media.isEmpty else { return nil }
        guard let source = card.sourceReference else { return media }
        return "\(source.chapterID)/\(source.sceneID)"
    }

    /// Keeps the first card for each picture. Cards without a picture are dropped.
    static func onePerImage(_ cards: [LearningCard]) -> [LearningCard] {
        var seen = Set<String>()
        return cards.filter { card in
            guard let key = imageKey(card) else { return false }
            return seen.insert(key).inserted
        }
    }

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

extension GameConfiguration.WordCrushGridSize {
    var pairCount: Int { columns * rows / 2 }
}
