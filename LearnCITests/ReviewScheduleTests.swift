import SwiftData
import XCTest
@testable import LearnCI

@MainActor
final class ReviewScheduleTests: XCTestCase {
    private let userID = "11111111-2222-3333-4444-555555555555"
    private let day: TimeInterval = 86_400
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var container: ModelContainer!
    private var context: ModelContext!
    private var manager: ReviewScheduleManager!

    override func setUpWithError() throws {
        clock = Date(timeIntervalSince1970: 1_800_000_000)
        container = try ModelContainer(
            for: ReviewSchedule.self, StudiedStoryDeck.self, SavedStudyWord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        context = ModelContext(container)
        manager = ReviewScheduleManager(scheduler: ReviewScheduler(now: { [unowned self] in self.clock }))
    }

    private var scheduler: ReviewScheduler { manager.scheduler }

    private func key(_ lemma: String, _ language: String = "es") -> ReviewKey {
        ReviewKey(languageCode: language, lemma: lemma)
    }

    private func card(_ lemma: String, key: ReviewKey? = nil) -> LearningCard {
        LearningCard(
            id: lemma, wordTarget: lemma, wordNative: lemma, sentenceTarget: "", sentenceNative: "",
            reviewKey: key ?? self.key(lemma)
        )
    }

    // MARK: Algorithm

    func testAgainIsDueInTenMinutesAndResetsTheInterval() {
        let grown = ReviewState(dueAt: clock, intervalDays: 9, ease: 2.5, reviewCount: 4, lastReviewedAt: clock)
        let state = scheduler.review(grown, grade: .again)
        XCTAssertEqual(state.dueAt, clock.addingTimeInterval(600))
        XCTAssertEqual(state.intervalDays, 0)
        XCTAssertEqual(state.ease, 2.3, accuracy: 0.0001)
        XCTAssertEqual(state.reviewCount, 5)
        XCTAssertEqual(state.lastReviewedAt, clock)
    }

    func testHardGrowsTheIntervalSlightly() {
        let first = scheduler.review(nil, grade: .hard)
        XCTAssertEqual(first.intervalDays, 0.5, accuracy: 0.0001)
        XCTAssertEqual(first.dueAt, clock.addingTimeInterval(0.5 * day))
        let later = scheduler.review(ReviewState(dueAt: clock, intervalDays: 10, ease: 2.5, reviewCount: 3, lastReviewedAt: clock), grade: .hard)
        XCTAssertEqual(later.intervalDays, 12, accuracy: 0.0001)
        XCTAssertEqual(later.ease, 2.35, accuracy: 0.0001)
    }

    func testGoodGoesOneDayThenThreeDaysThenMultipliesByEase() {
        let first = scheduler.review(nil, grade: .good)
        XCTAssertEqual(first.intervalDays, 1)
        XCTAssertEqual(first.dueAt, clock.addingTimeInterval(day))
        let second = scheduler.review(first, grade: .good)
        XCTAssertEqual(second.intervalDays, 3)
        let third = scheduler.review(second, grade: .good)
        XCTAssertEqual(third.intervalDays, 7.5, accuracy: 0.0001)
        XCTAssertEqual(third.ease, 2.5, accuracy: 0.0001)
        XCTAssertEqual(third.reviewCount, 3)
    }

    func testEasyGrowsFasterThanGoodAndRaisesTheEase() {
        let first = scheduler.review(nil, grade: .easy)
        XCTAssertEqual(first.intervalDays, 4)
        XCTAssertEqual(first.ease, 2.65, accuracy: 0.0001)
        let previous = ReviewState(dueAt: clock, intervalDays: 10, ease: 2.5, reviewCount: 3, lastReviewedAt: clock)
        let easy = scheduler.review(previous, grade: .easy)
        let good = scheduler.review(previous, grade: .good)
        XCTAssertEqual(easy.intervalDays, 32.5, accuracy: 0.0001)
        XCTAssertGreaterThan(easy.intervalDays, good.intervalDays)
    }

    func testEaseAndIntervalStayInRange() {
        var state: ReviewState?
        for _ in 0..<20 { state = scheduler.review(state, grade: .again) }
        XCTAssertEqual(state?.ease, ReviewScheduler.minimumEase)
        state = nil
        for _ in 0..<40 { state = scheduler.review(state, grade: .easy) }
        XCTAssertEqual(state?.ease, ReviewScheduler.maximumEase)
        XCTAssertEqual(state?.intervalDays, ReviewScheduler.maximumIntervalDays)
    }

    func testAgainAfterGrowthStartsTheLadderOver() {
        var state = scheduler.review(nil, grade: .good)
        state = scheduler.review(state, grade: .good)
        state = scheduler.review(state, grade: .again)
        XCTAssertEqual(scheduler.review(state, grade: .good).intervalDays, 1)
    }

    // MARK: Recording

    func testGradingCreatesOneRecordAndUpdatesIt() throws {
        manager.record(grade: .good, key: key("libro"), userID: userID, in: context)
        clock = clock.addingTimeInterval(day)
        manager.record(grade: .good, key: key("libro"), userID: userID, in: context)
        let all = try context.fetch(FetchDescriptor<ReviewSchedule>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].intervalDays, 3)
        XCTAssertEqual(all[0].reviewCount, 2)
        XCTAssertFalse(all[0].isSynced)
    }

    func testTheSameLemmaFromTwoStoriesSharesOneRecord() throws {
        let first = try storyDeck(row: "aaaaaaaa-0000-0000-0000-000000000001")
        let second = try storyDeck(row: "bbbbbbbb-0000-0000-0000-000000000002")
        let one = try XCTUnwrap(first.cards.first)
        let other = try XCTUnwrap(second.cards.first { $0.reviewKey == one.reviewKey })
        XCTAssertNotEqual(one.sourceReference?.publishedStoryID, other.sourceReference?.publishedStoryID)

        manager.record(grade: .good, card: one, deck: first, userID: userID, in: context)
        manager.record(grade: .good, card: other, deck: second, userID: userID, in: context)
        let all = try context.fetch(FetchDescriptor<ReviewSchedule>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].reviewCount, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StudiedStoryDeck>()).count, 2)
    }

    func testKeysIgnoreCaseAndAccentsButNotLanguage() {
        XCTAssertEqual(key("Está"), key("esta"))
        XCTAssertNotEqual(key("pan", "es"), key("pan", "fr"))
        XCTAssertEqual(ReviewKey(languageCode: "Spanish", lemma: "pan"), key("pan", "es"))
        XCTAssertNil(ReviewKey(languageCode: "es", text: "   "))
    }

    func testSavedWordKeysUseTheLemmaOrTheNormalizedText() {
        let withLemma = SavedStudyWord(capture: capture(word: "libros", lemma: "Libro"))
        XCTAssertEqual(withLemma.reviewKey, key("libro"))
        let without = SavedStudyWord(capture: capture(word: "Buenos Días", lemma: nil))
        XCTAssertEqual(without.reviewKey, key("buenos dias"))
    }

    func testStoryDeckCardAndSavedWordShareAKey() throws {
        let deck = try storyDeck(row: "aaaaaaaa-0000-0000-0000-000000000001")
        let storyCard = try XCTUnwrap(deck.cards.first)
        let saved = SavedStudyWord(capture: capture(word: storyCard.wordTarget, lemma: storyCard.wordTarget))
        XCTAssertEqual(saved.reviewKey, storyCard.reviewKey)
    }

    func testStudiedDecksAreRememberedOncePerStoryAndScope() throws {
        let deck = try storyDeck(row: "aaaaaaaa-0000-0000-0000-000000000001")
        let first = try XCTUnwrap(deck.cards.first)
        manager.record(grade: .good, card: first, deck: deck, userID: userID, in: context)
        manager.record(grade: .easy, card: first, deck: deck, userID: userID, in: context)
        let studied = try context.fetch(FetchDescriptor<StudiedStoryDeck>())
        XCTAssertEqual(studied.count, 1)
        XCTAssertEqual(studied[0].publishedStoryID, "aaaaaaaa-0000-0000-0000-000000000001")
        XCTAssertEqual(studied[0].scopeID, "whole")
        XCTAssertEqual(Set(studied[0].keys), Set(deck.cards.compactMap(\.reviewKey)))
    }

    func testDeckIDsMapBackToStoryAndScope() throws {
        let row = try XCTUnwrap(UUID(uuidString: "aaaaaaaa-0000-0000-0000-000000000001"))
        let whole = try XCTUnwrap(PublishedStoryFlashcardDeckBuilder.target(ofDeckID: PublishedStoryFlashcardDeckBuilder.deckID(rowID: row, scope: .wholeStory)))
        XCTAssertEqual(whole.rowID, row)
        XCTAssertEqual(whole.scope, .wholeStory)
        let chapter = try XCTUnwrap(PublishedStoryFlashcardDeckBuilder.target(ofDeckID: PublishedStoryFlashcardDeckBuilder.deckID(rowID: row, scope: .chapter("ch_2"))))
        XCTAssertEqual(chapter.scope, .chapter("ch_2"))
        XCTAssertNil(PublishedStoryFlashcardDeckBuilder.target(ofDeckID: "review_due_x"))
        XCTAssertNil(PublishedStoryFlashcardDeckBuilder.target(ofDeckID: "saved_study_words_x"))
    }

    // MARK: Ordering

    func testDueCardsComeFirstOldestFirstThenNewThenLater() {
        let cards = ["a", "b", "c", "d", "e"].map { card($0) }
        let dates: [ReviewKey: Date] = [
            key("a"): clock.addingTimeInterval(day),          // later
            key("b"): clock.addingTimeInterval(-60),          // due, newer
            key("d"): clock.addingTimeInterval(-3 * day),     // due, oldest
            key("e"): clock.addingTimeInterval(2 * day)       // later, further
        ]
        let ordered = ReviewOrdering.prioritize(cards, dueDates: dates, now: clock).map(\.id)
        XCTAssertEqual(ordered, ["d", "b", "c", "a", "e"])
    }

    func testBundledCardsWithoutKeysAreTreatedAsNew() {
        let bundled = LearningCard(id: "x", wordTarget: "x", wordNative: "x", sentenceTarget: "", sentenceNative: "")
        let ordered = ReviewOrdering.prioritize([bundled, card("a")], dueDates: [key("a"): clock.addingTimeInterval(-1)], now: clock)
        XCTAssertEqual(ordered.map(\.id), ["a", "x"])
    }

    // MARK: Session grading

    func testOnlyTheFirstGradeOfACardInASessionIsRecorded() throws {
        let model = GameSessionViewModel(audioManager: AudioManager.shared)
        var recorded: [(String, SmartSessionManager.Grade)] = []
        model.onReviewGrade = { card, _, grade in recorded.append((card.id, grade)) }
        let deck = CardDeck(
            id: "saved_study_words_test", language: .spanish, level: .beginner, title: "Saved",
            cards: [card("uno"), card("dos")], supportedModes: [.flashcards]
        )
        model.startSession(
            deck: deck, selectedPreset: .inputFocus, customConfig: GameConfiguration.from(preset: .inputFocus),
            gameType: .flashcards, order: .smart, confirmationStyle: .srs, navigationStyle: .swipe,
            autoNextDelay: 1, ttsRate: 0.5, useTTSFallback: false, sessionDuration: 5, sessionCardGoal: 2
        )
        let firstID = try XCTUnwrap(model.sessionCards.first?.id)
        model.handleGrade(.again)
        model.handleGrade(.good)
        XCTAssertEqual(model.sessionCards.first?.id, firstID)
        model.handleGrade(.easy)
        model.endSession()

        XCTAssertEqual(recorded.count, 2)
        XCTAssertEqual(recorded[0].0, firstID)
        XCTAssertEqual(recorded[0].1, .again)
        XCTAssertEqual(Set(recorded.map(\.0)), ["uno", "dos"])
    }

    func testBundledAndGameGradesAreNotRecorded() {
        let model = GameSessionViewModel(audioManager: AudioManager.shared)
        var calls = 0
        model.onReviewGrade = { _, _, _ in calls += 1 }
        let bundled = LearningCard(id: "x", wordTarget: "x", wordNative: "x", sentenceTarget: "", sentenceNative: "")
        let bundledDeck = CardDeck(id: "bundled", language: .spanish, title: "B", cards: [bundled, bundled], supportedModes: [.flashcards])
        start(model, deck: bundledDeck, type: .flashcards)
        model.handleGrade(.good)
        model.endSession()
        XCTAssertEqual(calls, 0)

        let scheduledDeck = CardDeck(id: "saved", language: .spanish, title: "S", cards: [card("a"), card("b")], supportedModes: [.flashcards, .multipleChoice])
        start(model, deck: scheduledDeck, type: .multipleChoice)
        model.handleGrade(.good)
        model.endSession()
        XCTAssertEqual(calls, 0)
    }

    func testSessionTakesDueCardsFirst() {
        let model = GameSessionViewModel(audioManager: AudioManager.shared)
        model.reviewClock = { [unowned self] in self.clock }
        model.reviewDueDates = [key("c"): clock.addingTimeInterval(-day), key("b"): clock.addingTimeInterval(day)]
        let deck = CardDeck(id: "saved", language: .spanish, title: "S", cards: ["a", "b", "c"].map { card($0) }, supportedModes: [.flashcards])
        start(model, deck: deck, type: .flashcards, goal: 3)
        XCTAssertEqual(model.sessionCards.map(\.id), ["c", "a", "b"])
        model.endSession()
    }

    // MARK: Availability

    func testAnUnavailableStoryOrDeletedWordIsNotDueButKeepsItsSchedule() throws {
        let deck = try storyDeck(row: "aaaaaaaa-0000-0000-0000-000000000001")
        let storyCard = try XCTUnwrap(deck.cards.first)
        manager.record(grade: .again, card: storyCard, deck: deck, userID: userID, in: context)
        manager.record(grade: .again, key: key("borrada"), userID: userID, in: context)
        clock = clock.addingTimeInterval(3600)

        let studied = try context.fetch(FetchDescriptor<StudiedStoryDeck>())
        let schedules = manager.schedules(userID: userID, in: context)
        func summary(stories: Set<String>) -> ReviewDueSummary {
            manager.summary(
                scope: .all, userID: userID, languageCode: "es",
                schedules: schedules, savedWords: [], studiedDecks: studied, availableStoryIDs: stories
            )
        }
        XCTAssertEqual(summary(stories: ["aaaaaaaa-0000-0000-0000-000000000001"]).dueCount, 1)
        XCTAssertEqual(summary(stories: []).dueCount, 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ReviewSchedule>()).count, 2)
    }

    func testSavedWordsScopeIgnoresStoryDecks() throws {
        let deck = try storyDeck(row: "aaaaaaaa-0000-0000-0000-000000000001")
        let storyCard = try XCTUnwrap(deck.cards.first)
        manager.record(grade: .again, card: storyCard, deck: deck, userID: userID, in: context)
        clock = clock.addingTimeInterval(3600)
        let studied = try context.fetch(FetchDescriptor<StudiedStoryDeck>())
        let schedules = manager.schedules(userID: userID, in: context)
        let stories: Set<String> = ["aaaaaaaa-0000-0000-0000-000000000001"]
        XCTAssertEqual(manager.summary(scope: .all, userID: userID, languageCode: nil, schedules: schedules, savedWords: [], studiedDecks: studied, availableStoryIDs: stories).dueCount, 1)
        XCTAssertEqual(manager.summary(scope: .savedWords, userID: userID, languageCode: nil, schedules: schedules, savedWords: [], studiedDecks: studied, availableStoryIDs: stories).dueCount, 0)
    }

    func testSummaryShowsWhenTheNextCardIsDueAndOnlyCountsTheLearnersLanguage() {
        let schedules = [
            (key: key("a"), dueAt: clock.addingTimeInterval(2 * day)),
            (key: key("b"), dueAt: clock.addingTimeInterval(day)),
            (key: key("c"), dueAt: clock.addingTimeInterval(-day))
        ]
        let none = ReviewDueSummary.make(schedules: Array(schedules.prefix(2)), available: [key("a"), key("b")], now: clock)
        XCTAssertEqual(none, ReviewDueSummary(dueCount: 0, nextDueAt: clock.addingTimeInterval(day)))
        let some = ReviewDueSummary.make(schedules: schedules, available: [key("a"), key("b"), key("c")], now: clock)
        XCTAssertEqual(some.dueCount, 1)
        XCTAssertEqual(ReviewDueSummary.make(schedules: [], available: [], now: clock), ReviewDueSummary(dueCount: 0, nextDueAt: nil))
    }

    // MARK: Sync conflicts

    func testTheLaterReviewWinsWhenTwoDevicesGradeTheSameWord() {
        let early = ReviewState(dueAt: clock, intervalDays: 1, ease: 2.5, reviewCount: 1, lastReviewedAt: clock)
        let late = ReviewState(dueAt: clock, intervalDays: 3, ease: 2.5, reviewCount: 2, lastReviewedAt: clock.addingTimeInterval(60))

        XCTAssertEqual(ReviewScheduleMerge.resolve(local: nil, localIsSynced: false, remote: early), .insert)
        // This device graded later and has not pushed yet: its grade stays.
        XCTAssertEqual(ReviewScheduleMerge.resolve(local: late, localIsSynced: false, remote: early), .keepLocal)
        // The other device graded later: the server's wins.
        XCTAssertEqual(ReviewScheduleMerge.resolve(local: early, localIsSynced: false, remote: late), .useRemote)
        // Nothing unsynced here: the server is authoritative.
        XCTAssertEqual(ReviewScheduleMerge.resolve(local: late, localIsSynced: true, remote: early), .useRemote)
        // A tie goes to the server so both devices converge.
        XCTAssertEqual(ReviewScheduleMerge.resolve(local: early, localIsSynced: false, remote: early), .useRemote)
    }

    func testTheSyncPayloadCarriesTheScheduleAndItsKey() throws {
        let schedule = manager.record(grade: .good, key: key("libro"), userID: userID, in: context)
        let dto = ReviewScheduleDTO(schedule: schedule)
        XCTAssertEqual(dto.user_id.uuidString.lowercased(), userID)
        XCTAssertEqual(dto.language_code, "es")
        XCTAssertEqual(dto.lemma_key, "libro")
        XCTAssertEqual(dto.interval_days, 1)
        XCTAssertEqual(dto.review_count, 1)
        XCTAssertEqual(dto.key, key("libro"))
        XCTAssertEqual(dto.state, schedule.state)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(dto)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["id", "user_id", "language_code", "lemma_key", "due_at", "interval_days", "ease", "review_count", "last_reviewed_at", "updated_at"])
    }

    // MARK: Helpers

    private func start(_ model: GameSessionViewModel, deck: CardDeck, type: GameConfiguration.GameType, goal: Int = 2) {
        model.startSession(
            deck: deck, selectedPreset: .inputFocus, customConfig: GameConfiguration.from(preset: .inputFocus),
            gameType: type, order: .smart, confirmationStyle: .srs, navigationStyle: .swipe,
            autoNextDelay: 1, ttsRate: 0.5, useTTSFallback: false, sessionDuration: 5, sessionCardGoal: goal
        )
    }

    private func storyDeck(row: String) throws -> CardDeck {
        let adapter = PublishedStoryAdapter(rowID: try XCTUnwrap(UUID(uuidString: row)), package: try PublishedStoryFixture.package())
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertFalse(deck.cards.isEmpty)
        XCTAssertTrue(deck.cards.allSatisfy { $0.reviewKey != nil })
        return deck
    }

    private func capture(word: String, lemma: String?) -> SavedStudyWordCapture {
        SavedStudyWordCapture(
            userID: userID, word: word, translation: nil, lemma: lemma, sentenceTarget: nil, sentenceNative: nil,
            languageCode: "es", level: nil, partOfSpeech: nil, verbTense: nil, grammarNotes: nil,
            sourceType: .flashcard, sourceId: "deck", sourceTitle: "Deck", sourceUrl: nil, blockIndex: nil,
            mediaStart: nil, mediaEnd: nil, audioWordFile: nil, audioSentenceFile: nil, deckFolderName: nil
        )
    }
}
