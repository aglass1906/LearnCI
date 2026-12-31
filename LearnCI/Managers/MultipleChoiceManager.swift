import Foundation
import SwiftData

struct MultipleChoiceChallenge: Identifiable {
    let id: UUID = UUID()
    let correctCard: LearningCard
    let options: [LearningCard]
    let mode: ChallengeMode
    
    enum ChallengeMode {
        case image
        case text
    }
}

class MultipleChoiceManager {
    static let shared = MultipleChoiceManager()
    
    private init() {}
    
    func generateChallenge(for card: LearningCard, deck: CardDeck, sessionCards: [LearningCard], optionCount: Int = 4) -> MultipleChoiceChallenge {
        let distractorCount = max(1, optionCount - 1)

        if card.isStoryCard {
            return generateStoryChallenge(for: card, deck: deck, distractorCount: distractorCount)
        }

        // 1. Determine Mode
        let hasImage = card.mediaFile != nil
        let mode: MultipleChoiceChallenge.ChallengeMode = hasImage ? .image : .text

        // 2. Select Distractors
        var pool: [LearningCard] = []

        if sessionCards.count > optionCount {
             pool = sessionCards.filter { $0.id != card.id }
        } else {
             pool = deck.cards.filter { $0.id != card.id }
        }

        if mode == .image {
            let imagePool = pool.filter { $0.mediaFile != nil }
            if imagePool.count >= distractorCount {
                pool = imagePool
            }
        }

        let distractors = Array(pool.shuffled().prefix(distractorCount))

        // 3. Assemble Options
        var options = distractors
        options.append(card)
        options.shuffle()

        return MultipleChoiceChallenge(correctCard: card, options: options, mode: mode)
    }

    // MARK: - Story decks

    /// Story cards always use text answers. Wrong answers are chosen the same way every time for a
    /// card: look-alikes first (same part of speech, close CEFR level), never the answer or a card
    /// that means the same thing.
    private func generateStoryChallenge(for card: LearningCard, deck: CardDeck, distractorCount: Int) -> MultipleChoiceChallenge {
        let distractors = Self.storyDistractors(for: card, in: deck.cards, count: distractorCount)
        let options = (distractors + [card]).sorted {
            Self.stableKey(card.id, $0.id) < Self.stableKey(card.id, $1.id)
        }
        return MultipleChoiceChallenge(correctCard: card, options: options, mode: .text)
    }

    static func storyDistractors(for card: LearningCard, in cards: [LearningCard], count: Int) -> [LearningCard] {
        let answerWord = StoryGameProfile.normalized(card.wordTarget)
        var meanings: Set<String> = [StoryGameProfile.normalized(card.wordNative)]
        let sentenceTokens = tokens(in: card.sentenceTarget)
        let ranked = cards
            .filter { $0.id != card.id && StoryGameProfile.normalized($0.wordTarget) != answerWord }
            // A sentence often holds several vocabulary words; offering one of them would make two answers right.
            .filter { !appears($0.wordTarget, inSentenceTokens: sentenceTokens) }
            .sorted { lhs, rhs in
                let left = similarity(of: lhs, to: card)
                let right = similarity(of: rhs, to: card)
                if left != right { return left > right }
                let leftKey = stableKey(card.id, lhs.id)
                let rightKey = stableKey(card.id, rhs.id)
                if leftKey != rightKey { return leftKey < rightKey }
                return lhs.id < rhs.id
            }
        var picked: [LearningCard] = []
        for candidate in ranked {
            let meaning = StoryGameProfile.normalized(candidate.wordNative)
            guard !meanings.contains(meaning) else { continue }
            meanings.insert(meaning)
            picked.append(candidate)
            if picked.count == count { break }
        }
        return picked
    }

    private static func tokens(in sentence: String) -> [String] {
        sentence.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    /// True when the word, or an inflected form of it ("amigo" in "amigos"), is in the sentence.
    static func appears(_ word: String, inSentenceTokens sentenceTokens: [String]) -> Bool {
        let wordTokens = tokens(in: word)
        guard let first = wordTokens.first else { return false }
        if wordTokens.count == 1 {
            return sentenceTokens.contains { $0 == first || (first.count >= 3 && $0.hasPrefix(first)) }
        }
        let padded = " " + sentenceTokens.joined(separator: " ") + " "
        return padded.contains(" " + wordTokens.joined(separator: " ") + " ")
    }

    private static func similarity(of candidate: LearningCard, to card: LearningCard) -> Int {
        var score = 0
        if let left = candidate.partOfSpeech?.lowercased(), let right = card.partOfSpeech?.lowercased(), left == right {
            score += 10
        }
        if let left = cefrRank(candidate.cefrLevel), let right = cefrRank(card.cefrLevel) {
            score += 5 - min(5, abs(left - right))
        }
        return score
    }

    private static func cefrRank(_ level: String?) -> Int? {
        switch level?.uppercased() {
        case "A1": return 1
        case "A2": return 2
        case "B1": return 3
        case "B2": return 4
        case "C1": return 5
        case "C2": return 6
        default: return nil
        }
    }

    /// A hash that is the same on every launch, unlike `hashValue`.
    private static func stableKey(_ first: String, _ second: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in (first + "|" + second).utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return hash
    }
}
