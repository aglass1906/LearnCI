import Foundation
import SwiftData

/// Which cards a review session may draw from.
enum ReviewScope: Hashable {
    /// Saved study words and story decks the learner has studied.
    case all
    /// Saved study words only.
    case savedWords
}

/// Records grades into spaced review schedules and answers what is due. Sync lives in `SyncManager`.
@Observable
@MainActor
final class ReviewScheduleManager {
    var scheduler: ReviewScheduler

    init(scheduler: ReviewScheduler = ReviewScheduler()) {
        self.scheduler = scheduler
    }

    // MARK: Grading

    /// Applies a grade the learner gave a card. Saved immediately, so leaving a session early keeps it.
    /// Studying a story deck also remembers the deck so a later review can rebuild its cards.
    @discardableResult
    func record(
        grade: SmartSessionManager.Grade,
        card: LearningCard,
        deck: CardDeck?,
        userID: String,
        in context: ModelContext
    ) -> ReviewSchedule? {
        guard let key = card.reviewKey else { return nil }
        let schedule = record(grade: grade, key: key, userID: userID, in: context)
        if let deck, let target = PublishedStoryFlashcardDeckBuilder.target(ofDeckID: deck.id) {
            rememberStudiedDeck(
                rowID: target.rowID, scope: target.scope,
                keys: deck.cards.compactMap(\.reviewKey), userID: userID, in: context
            )
        }
        return schedule
    }

    @discardableResult
    func record(
        grade: SmartSessionManager.Grade,
        key: ReviewKey,
        userID: String,
        in context: ModelContext
    ) -> ReviewSchedule {
        let existing = schedule(for: key, userID: userID, in: context)
        let state = scheduler.review(existing?.state, grade: grade)
        let result: ReviewSchedule
        if let existing {
            existing.state = state
            existing.updatedAt = state.lastReviewedAt
            existing.isSynced = false
            result = existing
        } else {
            result = ReviewSchedule(userID: userID, key: key, state: state)
            context.insert(result)
        }
        try? context.save()
        return result
    }

    // MARK: Lookup

    func schedules(userID: String, in context: ModelContext) -> [ReviewSchedule] {
        let descriptor = FetchDescriptor<ReviewSchedule>(predicate: #Predicate { $0.userID == userID })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// The learner's schedule for a key. If a race left two, the one reviewed last is used.
    func schedule(for key: ReviewKey, userID: String, in context: ModelContext) -> ReviewSchedule? {
        let language = key.languageCode
        let lemma = key.lemma
        let descriptor = FetchDescriptor<ReviewSchedule>(
            predicate: #Predicate { $0.userID == userID && $0.languageCode == language && $0.lemmaKey == lemma },
            sortBy: [SortDescriptor(\.lastReviewedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor))?.first
    }

    func dueDates(userID: String, in context: ModelContext) -> [ReviewKey: Date] {
        var result: [ReviewKey: Date] = [:]
        for schedule in schedules(userID: userID, in: context) {
            let key = schedule.key
            if let current = result[key], current <= schedule.dueAt { continue }
            result[key] = schedule.dueAt
        }
        return result
    }

    // MARK: Studied story decks

    func rememberStudiedDeck(
        rowID: UUID,
        scope: PublishedStoryFlashcardDeckBuilder.Scope,
        keys: [ReviewKey],
        userID: String,
        in context: ModelContext
    ) {
        let story = rowID.uuidString.lowercased()
        let scopeID = Self.scopeID(scope)
        let descriptor = FetchDescriptor<StudiedStoryDeck>(
            predicate: #Predicate { $0.userID == userID && $0.publishedStoryID == story && $0.scopeID == scopeID }
        )
        let now = scheduler.now()
        if let existing = try? context.fetch(descriptor).first {
            existing.keys = keys
            existing.lastStudiedAt = now
        } else {
            context.insert(StudiedStoryDeck(userID: userID, publishedStoryID: story, scopeID: scopeID, keys: keys, studiedAt: now))
        }
        try? context.save()
    }

    static func scopeID(_ scope: PublishedStoryFlashcardDeckBuilder.Scope) -> String {
        switch scope {
        case .wholeStory: return StudiedStoryDeck.wholeStoryScope
        case .chapter(let id): return id
        }
    }

    // MARK: Availability

    /// The keys a review can build a card for. A deleted saved word, or a studied deck whose story is no
    /// longer published, contributes nothing (its schedule is kept).
    static func availableKeys(
        scope: ReviewScope,
        savedWords: [SavedStudyWord],
        studiedDecks: [StudiedStoryDeck],
        availableStoryIDs: Set<String>
    ) -> Set<ReviewKey> {
        var keys = Set(savedWords.compactMap(\.reviewKey))
        if scope == .all {
            for deck in studiedDecks where availableStoryIDs.contains(deck.publishedStoryID) {
                keys.formUnion(deck.keys)
            }
        }
        return keys
    }

    func summary(
        scope: ReviewScope,
        userID: String,
        languageCode: String?,
        schedules: [ReviewSchedule],
        savedWords: [SavedStudyWord],
        studiedDecks: [StudiedStoryDeck],
        availableStoryIDs: Set<String>
    ) -> ReviewDueSummary {
        let language = languageCode.map(Language.code(fromStoredValue:))
        let available = Self.availableKeys(
            scope: scope,
            savedWords: savedWords.filter { $0.userID == userID },
            studiedDecks: studiedDecks.filter { $0.userID == userID },
            availableStoryIDs: availableStoryIDs
        ).filter { language == nil || $0.languageCode == language }
        return ReviewDueSummary.make(
            schedules: schedules.filter { $0.userID == userID }.map { ($0.key, $0.dueAt) },
            available: available,
            now: scheduler.now()
        )
    }
}
