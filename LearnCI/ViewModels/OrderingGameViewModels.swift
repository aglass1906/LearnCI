import SwiftUI

/// Shuffling and attempt rules shared by Word Order and Scene Ordering.
nonisolated enum OrderingRules {
    /// A learner may check twice: one retry after a wrong answer, then the correct order is shown.
    static let maxAttempts = 2
    /// The most rounds one session plays.
    static let maxRounds = 10

    /// A permutation of `keys.indices` whose keys do not read in the original order. Tokens with the same text
    /// are interchangeable, so the comparison is by key. When every key is the same no such order exists and
    /// the original order is returned.
    static func shuffledIndices<G: RandomNumberGenerator>(keys: [String], using generator: inout G) -> [Int] {
        let original = Array(keys.indices)
        guard Set(keys).count > 1 else { return original }
        for _ in 0..<32 {
            let candidate = original.shuffled(using: &generator)
            if candidate.map({ keys[$0] }) != keys { return candidate }
        }
        // Moving every item one place along always differs unless all keys are equal.
        return Array(original.dropFirst()) + [original[0]]
    }

    static func shuffledIndices(keys: [String]) -> [Int] {
        var generator = SystemRandomNumberGenerator()
        return shuffledIndices(keys: keys, using: &generator)
    }
}

/// The result of checking an arrangement.
enum OrderingCheckResult: Equatable {
    case correct
    /// Wrong, and the learner may try once more.
    case retry
    /// Wrong again: the correct order is now shown.
    case revealed
}

/// One Word Order round: the learner taps shuffled tokens to build the sentence.
@Observable
final class WordOrderGameViewModel {
    struct Token: Identifiable, Hashable {
        /// The token's position in the correct sentence, so repeated words stay separate buttons.
        let id: Int
        let text: String
    }

    private(set) var exercise: PreparedWordOrder?
    /// Tokens not yet placed, in their shuffled order.
    private(set) var bank: [Token] = []
    /// Tokens placed so far, in the order the learner tapped them.
    private(set) var placed: [Token] = []
    private(set) var attempts = 0
    private(set) var result: OrderingCheckResult?

    /// True once the round is over, either answered correctly or revealed.
    var isFinished: Bool { result == .correct || result == .revealed }
    var isCorrect: Bool { result == .correct }
    /// The learner got it wrong and may rearrange before checking again.
    var isRetrying: Bool { result == .retry }
    var canCheck: Bool { !isFinished && placed.count == (exercise?.tokens.count ?? 0) && !placed.isEmpty }
    /// True when the round was solved without a wrong check.
    var solvedFirstTry: Bool { isCorrect && attempts == 1 }

    func load<G: RandomNumberGenerator>(_ exercise: PreparedWordOrder, using generator: inout G) {
        self.exercise = exercise
        let tokens = exercise.tokens.enumerated().map { Token(id: $0.offset, text: $0.element) }
        let order = OrderingRules.shuffledIndices(keys: exercise.tokens, using: &generator)
        bank = order.map { tokens[$0] }
        placed = []
        attempts = 0
        result = nil
    }

    func load(_ exercise: PreparedWordOrder) {
        var generator = SystemRandomNumberGenerator()
        load(exercise, using: &generator)
    }

    func place(_ token: Token) {
        guard !isFinished, let index = bank.firstIndex(of: token) else { return }
        bank.remove(at: index)
        placed.append(token)
        if result == .retry { result = nil }
    }

    func remove(_ token: Token) {
        guard !isFinished, let index = placed.firstIndex(of: token) else { return }
        placed.remove(at: index)
        bank.append(token)
        if result == .retry { result = nil }
    }

    /// Compares by token text, so repeated words are interchangeable.
    var matchesAnswer: Bool {
        guard let exercise else { return false }
        return placed.map(\.text) == exercise.tokens
    }

    @discardableResult
    func check() -> OrderingCheckResult? {
        guard canCheck else { return nil }
        attempts += 1
        if matchesAnswer {
            result = .correct
        } else if attempts >= OrderingRules.maxAttempts {
            reveal()
            result = .revealed
        } else {
            result = .retry
        }
        return result
    }

    /// Places every token in the correct order.
    private func reveal() {
        guard let exercise else { return }
        var remaining = placed + bank
        var ordered: [Token] = []
        for text in exercise.tokens {
            if let index = remaining.firstIndex(where: { $0.text == text }) {
                ordered.append(remaining.remove(at: index))
            }
        }
        placed = ordered
        bank = []
    }
}

/// One Scene Ordering round: the learner puts consecutive scenes of a chapter in story order.
@Observable
final class SceneOrderGameViewModel {
    private(set) var exercise: PreparedSceneOrder?
    /// The scenes in the order the learner has arranged them.
    private(set) var arranged: [PreparedSceneOrder.Scene] = []
    private(set) var attempts = 0
    private(set) var result: OrderingCheckResult?

    var isFinished: Bool { result == .correct || result == .revealed }
    var isCorrect: Bool { result == .correct }
    var isRetrying: Bool { result == .retry }
    var canCheck: Bool { !isFinished && !arranged.isEmpty }
    var solvedFirstTry: Bool { isCorrect && attempts == 1 }

    func load<G: RandomNumberGenerator>(_ exercise: PreparedSceneOrder, using generator: inout G) {
        self.exercise = exercise
        let order = OrderingRules.shuffledIndices(keys: exercise.scenes.map(\.id), using: &generator)
        arranged = order.map { exercise.scenes[$0] }
        attempts = 0
        result = nil
    }

    func load(_ exercise: PreparedSceneOrder) {
        var generator = SystemRandomNumberGenerator()
        load(exercise, using: &generator)
    }

    var matchesAnswer: Bool {
        arranged.map(\.id) == exercise?.scenes.map(\.id)
    }

    /// Moves scenes the way a drag does.
    func move(from source: IndexSet, to destination: Int) {
        guard !isFinished else { return }
        arranged.move(fromOffsets: source, toOffset: destination)
        if result == .retry { result = nil }
    }

    /// Moves one scene a place up or down, for the move buttons and VoiceOver actions.
    func move(_ scene: PreparedSceneOrder.Scene, by offset: Int) {
        guard !isFinished, let index = arranged.firstIndex(of: scene) else { return }
        let target = index + offset
        guard arranged.indices.contains(target) else { return }
        arranged.swapAt(index, target)
        if result == .retry { result = nil }
    }

    @discardableResult
    func check() -> OrderingCheckResult? {
        guard canCheck else { return nil }
        attempts += 1
        if matchesAnswer {
            result = .correct
        } else if attempts >= OrderingRules.maxAttempts {
            arranged = exercise?.scenes ?? arranged
            result = .revealed
        } else {
            result = .retry
        }
        return result
    }
}
