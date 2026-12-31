import Foundation

/// Identifies one thing a learner reviews: a lemma, or a saved sentence, in one language.
/// The same lemma from two stories has the same key, so it shares one schedule.
struct ReviewKey: Hashable, Codable, Sendable {
    let languageCode: String
    let lemma: String

    init(languageCode: String, lemma: String) {
        self.languageCode = Language.code(fromStoredValue: languageCode)
        self.lemma = SavedStudyWord.normalize(lemma)
    }

    /// Nil when there is no text to key on.
    init?(languageCode: String, text: String?) {
        guard let text, !SavedStudyWord.normalize(text).isEmpty else { return nil }
        self.init(languageCode: languageCode, lemma: text)
    }
}

/// The schedule of one `ReviewKey`.
struct ReviewState: Equatable, Sendable {
    var dueAt: Date
    var intervalDays: Double
    var ease: Double
    var reviewCount: Int
    var lastReviewedAt: Date
}

/// An SM-2 style schedule. It is pure: the clock is injected and nothing is stored here.
///
/// - **Again**: due in 10 minutes, the interval resets and the ease drops.
/// - **Hard**: the interval grows by 20% (at least half a day) and the ease drops a little.
/// - **Good**: 1 day, then 3 days, then the interval times the ease.
/// - **Easy**: at least 4 days, otherwise the interval times the ease times 1.3, and the ease rises.
struct ReviewScheduler {
    static let againDelay: TimeInterval = 10 * 60
    static let initialEase = 2.5
    static let minimumEase = 1.3
    static let maximumEase = 3.0
    static let maximumIntervalDays = 365.0
    private static let secondsPerDay: TimeInterval = 86_400

    var now: () -> Date

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    func review(_ state: ReviewState?, grade: SmartSessionManager.Grade) -> ReviewState {
        let reviewedAt = now()
        let previous = state?.intervalDays ?? 0
        var ease = state?.ease ?? Self.initialEase
        let count = (state?.reviewCount ?? 0) + 1

        let interval: Double
        let due: Date
        switch grade {
        case .again:
            interval = 0
            ease = max(Self.minimumEase, ease - 0.2)
            due = reviewedAt.addingTimeInterval(Self.againDelay)
        case .hard:
            interval = Self.capped(max(0.5, previous * 1.2))
            ease = max(Self.minimumEase, ease - 0.15)
            due = reviewedAt.addingTimeInterval(interval * Self.secondsPerDay)
        case .good:
            if previous < 1 {
                interval = 1
            } else if previous < 3 {
                interval = 3
            } else {
                interval = Self.capped(previous * ease)
            }
            due = reviewedAt.addingTimeInterval(interval * Self.secondsPerDay)
        case .easy:
            interval = Self.capped(max(4, previous * ease * 1.3))
            ease = min(Self.maximumEase, ease + 0.15)
            due = reviewedAt.addingTimeInterval(interval * Self.secondsPerDay)
        }
        return ReviewState(dueAt: due, intervalDays: interval, ease: ease, reviewCount: count, lastReviewedAt: reviewedAt)
    }

    private static func capped(_ days: Double) -> Double {
        min(maximumIntervalDays, days)
    }
}

/// Puts cards in the order a session takes them.
enum ReviewOrdering {
    /// Due cards first, oldest due date first; then cards with no schedule yet in their own order; then
    /// cards due later, soonest first. The sort is stable, so equal due dates keep the given order.
    static func prioritize(_ cards: [LearningCard], dueDates: [ReviewKey: Date], now: Date) -> [LearningCard] {
        var due: [(index: Int, date: Date, card: LearningCard)] = []
        var unscheduled: [LearningCard] = []
        var later: [(index: Int, date: Date, card: LearningCard)] = []
        for (index, card) in cards.enumerated() {
            guard let key = card.reviewKey, let date = dueDates[key] else {
                unscheduled.append(card)
                continue
            }
            if date <= now {
                due.append((index, date, card))
            } else {
                later.append((index, date, card))
            }
        }
        let byDate: ((index: Int, date: Date, card: LearningCard), (index: Int, date: Date, card: LearningCard)) -> Bool = {
            $0.date == $1.date ? $0.index < $1.index : $0.date < $1.date
        }
        return due.sorted(by: byDate).map(\.card) + unscheduled + later.sorted(by: byDate).map(\.card)
    }
}

/// How many cards are due, and when the next one is.
struct ReviewDueSummary: Equatable {
    var dueCount: Int
    var nextDueAt: Date?

    /// Only schedules whose card can still be built count: a deleted saved word or an unpublished story
    /// keeps its schedule but is not due.
    static func make(schedules: [(key: ReviewKey, dueAt: Date)], available: Set<ReviewKey>, now: Date) -> ReviewDueSummary {
        var soonest: [ReviewKey: Date] = [:]
        for schedule in schedules where available.contains(schedule.key) {
            soonest[schedule.key] = min(soonest[schedule.key] ?? schedule.dueAt, schedule.dueAt)
        }
        let dueCount = soonest.values.filter { $0 <= now }.count
        let next = soonest.values.filter { $0 > now }.min()
        return ReviewDueSummary(dueCount: dueCount, nextDueAt: next)
    }
}
