import Foundation
import SwiftData

/// The spaced review schedule of one lemma (or saved sentence) for one learner and language.
/// A saved word and a story card with the same lemma share it.
@Model
final class ReviewSchedule {
    @Attribute(.unique) var id: UUID
    var userID: String
    var languageCode: String
    var lemmaKey: String
    var dueAt: Date
    var intervalDays: Double
    var ease: Double
    var reviewCount: Int
    var lastReviewedAt: Date
    var updatedAt: Date
    var isSynced: Bool

    init(id: UUID = UUID(), userID: String, key: ReviewKey, state: ReviewState) {
        self.id = id
        self.userID = userID
        self.languageCode = key.languageCode
        self.lemmaKey = key.lemma
        self.dueAt = state.dueAt
        self.intervalDays = state.intervalDays
        self.ease = state.ease
        self.reviewCount = state.reviewCount
        self.lastReviewedAt = state.lastReviewedAt
        self.updatedAt = state.lastReviewedAt
        self.isSynced = false
    }

    var key: ReviewKey { ReviewKey(languageCode: languageCode, lemma: lemmaKey) }

    var state: ReviewState {
        get {
            ReviewState(dueAt: dueAt, intervalDays: intervalDays, ease: ease, reviewCount: reviewCount, lastReviewedAt: lastReviewedAt)
        }
        set {
            dueAt = newValue.dueAt
            intervalDays = newValue.intervalDays
            ease = newValue.ease
            reviewCount = newValue.reviewCount
            lastReviewedAt = newValue.lastReviewedAt
        }
    }
}

/// A story flashcard deck the learner has studied on this device. Only the story row and chapter are kept;
/// the deck is rebuilt from the current package when a review needs its cards. This is not synced.
@Model
final class StudiedStoryDeck {
    @Attribute(.unique) var id: UUID
    var userID: String
    /// The published story row, lowercased.
    var publishedStoryID: String
    /// `whole`, or the chapter ID.
    var scopeID: String
    /// JSON list of the review keys of the deck's cards when it was last studied.
    var cardKeysJSON: String
    var lastStudiedAt: Date

    static let wholeStoryScope = "whole"

    init(userID: String, publishedStoryID: String, scopeID: String, keys: [ReviewKey], studiedAt: Date) {
        self.id = UUID()
        self.userID = userID
        self.publishedStoryID = publishedStoryID.lowercased()
        self.scopeID = scopeID
        self.cardKeysJSON = Self.encode(keys)
        self.lastStudiedAt = studiedAt
    }

    var keys: [ReviewKey] {
        get {
            cardKeysJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([ReviewKey].self, from: $0) } ?? []
        }
        set { cardKeysJSON = Self.encode(newValue) }
    }

    var scope: PublishedStoryFlashcardDeckBuilder.Scope {
        scopeID == Self.wholeStoryScope ? .wholeStory : .chapter(scopeID)
    }

    private static func encode(_ keys: [ReviewKey]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(keys)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}

struct ReviewScheduleDTO: Codable {
    let id: UUID
    let user_id: UUID
    let language_code: String
    let lemma_key: String
    let due_at: Date
    let interval_days: Double
    let ease: Double
    let review_count: Int
    let last_reviewed_at: Date
    let updated_at: Date

    init(schedule: ReviewSchedule) {
        id = schedule.id
        user_id = UUID(uuidString: schedule.userID) ?? UUID()
        language_code = schedule.languageCode
        lemma_key = schedule.lemmaKey
        due_at = schedule.dueAt
        interval_days = schedule.intervalDays
        ease = schedule.ease
        review_count = schedule.reviewCount
        last_reviewed_at = schedule.lastReviewedAt
        updated_at = schedule.updatedAt
    }

    var key: ReviewKey { ReviewKey(languageCode: language_code, lemma: lemma_key) }

    var state: ReviewState {
        ReviewState(dueAt: due_at, intervalDays: interval_days, ease: ease, reviewCount: review_count, lastReviewedAt: last_reviewed_at)
    }
}

/// Decides which side wins when a device and the server hold the same schedule.
enum ReviewScheduleMerge {
    enum Resolution: Equatable {
        /// There is no local record: add the server's.
        case insert
        /// Take the server's values.
        case useRemote
        /// Keep the local values (they stay unsynced and are pushed), but adopt the server's row ID.
        case keepLocal
    }

    /// The most recent review wins, so grading the same word on two devices converges on the later grade.
    /// A synced local record always yields to the server. A tie goes to the server.
    static func resolve(local: ReviewState?, localIsSynced: Bool, remote: ReviewState) -> Resolution {
        guard let local else { return .insert }
        if localIsSynced { return .useRemote }
        return local.lastReviewedAt > remote.lastReviewedAt ? .keepLocal : .useRemote
    }
}
