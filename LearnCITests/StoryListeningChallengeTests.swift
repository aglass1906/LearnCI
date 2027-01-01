import XCTest
@testable import LearnCI

final class StoryListeningChallengeTests: XCTestCase {
    private let rowID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

    private func adapter(_ edit: (inout PublishedStoryV1.Package) -> Void = { _ in }) throws -> PublishedStoryAdapter {
        var package = try PublishedStoryFixture.package("audio_story")
        edit(&package)
        return PublishedStoryAdapter(rowID: rowID, package: package)
    }

    private func unit(_ text: String, tokens: [(String, Int, Int)]) -> PublishedStoryAdapter.Unit {
        PublishedStoryAdapter.Unit(
            id: "u", chapterID: "c", sceneID: "s", kind: .narrationSentence, text: text, translation: nil,
            tokens: tokens.map { PublishedStoryV1.Token(id: $0.0, text: "", characterStart: $0.1, characterEnd: $0.2) },
            speaker: nil, paragraphStart: true, heading: nil, contentHash: "h"
        )
    }

    // MARK: - Blanking

    func testRepeatedWordBlanksOnlyTheReferencedToken() {
        // "la casa y la casa": the second "casa" (code points 12..16) is the answer.
        let item = unit("la casa y la casa", tokens: [("a", 3, 7), ("b", 13, 17)])
        XCTAssertEqual(PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: ["b"]), "la casa y la _______")
        XCTAssertEqual(PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: ["a"]), "la _______ y la casa")
    }

    func testMultiTokenAnswerBlanksTheWholeRange() {
        let item = unit("Ella dijo buenos días a todos", tokens: [("a", 10, 16), ("b", 17, 21)])
        XCTAssertEqual(
            PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: ["a", "b"]),
            "Ella dijo _______ a todos"
        )
    }

    func testRangesCountUnicodeCodePointsNotUTF16() {
        // The emoji is one code point but two UTF-16 units, and "é" may be one or two scalars.
        let text = "😀 ¿Cómo está? Mañana vamos"
        let start = text.unicodeScalars.distance(from: text.unicodeScalars.startIndex, to: text.range(of: "Mañana")!.lowerBound.samePosition(in: text.unicodeScalars)!)
        let item = unit(text, tokens: [("m", start, start + 6)])
        XCTAssertEqual(PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: ["m"]), "😀 ¿Cómo está? _______ vamos")
    }

    func testUnknownTokenOrBadRangeIsRejected() {
        let item = unit("hola mundo", tokens: [("a", 0, 4), ("bad", 20, 25)])
        XCTAssertNil(PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: ["missing"]))
        XCTAssertNil(PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: ["bad"]))
        XCTAssertNil(PublishedStoryClozeDeckBuilder.blankedSentence(unit: item, tokenIDs: []))
    }

    func testWrongAnswersAreCleanedButNeverPadded() {
        XCTAssertEqual(
            PublishedStoryClozeDeckBuilder.wrongAnswers([" fruta ", "FRUTA", "casa", "", "Mercado"], answer: "mercado"),
            ["fruta", "casa"]
        )
        XCTAssertEqual(PublishedStoryClozeDeckBuilder.wrongAnswers(["mercado"], answer: "Mercado"), [])
    }

    // MARK: - Deck

    func testBuildsOneCardPerUsableEntryUsingTheEntryID() throws {
        let story = try adapter()
        let deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        let usable = story.package.learningManifest.cloze.filter {
            story.unitHasCapability($0.textUnitID, "audio_cloze") && story.clip(forUnit: $0.textUnitID) != nil
        }
        XCTAssertFalse(deck.cards.isEmpty)
        XCTAssertEqual(deck.cards.map(\.id), usable.map(\.id))
        for card in deck.cards {
            let entry = try XCTUnwrap(usable.first { $0.id == card.id })
            let cloze = try XCTUnwrap(card.cloze)
            XCTAssertEqual(cloze.answer, entry.answer)
            XCTAssertEqual(cloze.wrongAnswers, entry.distractors)
            XCTAssertTrue(cloze.sentenceWithBlank.contains(PublishedStoryClozeDeckBuilder.blank))
            XCTAssertNotNil(card.audioSentenceFile)
        }
        XCTAssertEqual(deck.baseFolderName, PublishedStoryClozeDeckBuilder.folderName(for: rowID))
        XCTAssertEqual(deck.supportedModes, [.audioCloze])
    }

    func testStoryWithoutRecordedAudioHasNoCards() throws {
        let story = try adapter { $0.audioManifest.spokenUnits = [] }
        let deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        XCTAssertTrue(deck.cards.isEmpty)
        XCTAssertFalse(PublishedStoryClozeDeckBuilder.isPlayable(deck))
        // The ordering games can still play, but Listening Challenge is not offered.
        XCTAssertNil(PublishedStoryGameDeckBuilder.ownDecks(story: story, scope: .wholeStory)[.audioCloze])
    }

    func testCardsOtherThanTheTargetLanguageOrWithoutCapabilityAreSkipped() throws {
        let story = try adapter { package in
            for index in package.learningManifest.cloze.indices where index % 2 == 0 {
                package.learningManifest.cloze[index].languageCode = "fr"
            }
        }
        let all = try adapter()
        let deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        XCTAssertLessThan(deck.cards.count, PublishedStoryClozeDeckBuilder.build(story: all, scope: .wholeStory).cards.count)
    }

    func testEntryWithoutWrongAnswersIsSkipped() throws {
        let story = try adapter { package in
            for index in package.learningManifest.cloze.indices { package.learningManifest.cloze[index].distractors = [] }
        }
        XCTAssertTrue(PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory).cards.isEmpty)
    }

    func testAtLeastThreeExercisesAreNeeded() throws {
        let story = try adapter()
        var deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        XCTAssertGreaterThanOrEqual(deck.cards.count, 3)
        deck.cards = Array(deck.cards.prefix(2))
        XCTAssertFalse(PublishedStoryClozeDeckBuilder.isPlayable(PublishedStoryClozeDeckBuilder.refreshingModes(of: deck)))
    }

    func testCardWhoseAudioFailedToDownloadIsDropped() throws {
        let story = try adapter()
        var deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        let before = deck.cards.count
        deck.cards[0].audioSentenceFile = nil
        let refreshed = PublishedStoryClozeDeckBuilder.refreshingModes(of: deck)
        XCTAssertEqual(refreshed.cards.count, before - 1)
        XCTAssertFalse(refreshed.cards.contains { $0.id == deck.cards[0].id })
    }

    func testGamesChoiceIsOfferedWhenTheVocabularyIsTooSmall() throws {
        let story = try adapter { package in
            // No flashcard vocabulary: only Listening Challenge remains.
            package.learningManifest.capabilities.story.removeAll { $0 == "flashcards" }
            for key in package.learningManifest.capabilities.byLanguage.keys {
                package.learningManifest.capabilities.byLanguage[key]?.story.removeAll { $0 == "flashcards" }
            }
        }
        XCTAssertTrue(PublishedStoryGameDeckBuilder.canPlay(story))
        let choices = PublishedStoryGameDeckBuilder.choices(for: story)
        XCTAssertEqual(choices.first?.noun, "listening exercise")
        let listening = try XCTUnwrap(PublishedStoryGameDeckBuilder.ownDecks(story: story, scope: .wholeStory)[.audioCloze])
        XCTAssertEqual(PublishedStoryGameDeckBuilder.gameTypes(forDecks: [listening]), [.audioCloze])
    }

    // MARK: - Options and audio

    func testTwoWrongAnswersOfferOnlyTwoAndThreeOptions() throws {
        let story = try adapter()
        let deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        XCTAssertTrue(deck.cards.allSatisfy { $0.cloze?.wrongAnswers.count == 2 })
        let profile = StoryGameProfile(cards: deck.cards)
        XCTAssertEqual(profile.audioClozeOptionCounts, [2, 3])
        var config = GameConfiguration.from(preset: .inputFocus)
        config.audioClozeOptionCount = 4
        profile.clamp(&config)
        XCTAssertEqual(config.audioClozeOptionCount, 3)
    }

    func testChallengeUsesPublishedWrongAnswersWithoutPadding() throws {
        let story = try adapter()
        let card = try XCTUnwrap(PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory).cards.first)
        let cloze = try XCTUnwrap(card.cloze)
        for _ in 0..<20 {
            let challenge = ClozeManager.shared.generateChallenge(for: card, distractors: [], optionCount: 4)
            XCTAssertEqual(Set(challenge.options), Set([cloze.answer] + cloze.wrongAnswers))
            XCTAssertEqual(challenge.options.count, 3)
            XCTAssertEqual(challenge.missingWord, cloze.answer)
            XCTAssertEqual(challenge.sentenceWithBlank, cloze.sentenceWithBlank)
        }
        let two = ClozeManager.shared.generateChallenge(for: card, distractors: [], optionCount: 2)
        XCTAssertEqual(two.options.count, 2)
        XCTAssertTrue(two.options.contains(cloze.answer))
        XCTAssertTrue(two.options.contains(cloze.wrongAnswers[0]))
    }

    func testBundledCardsKeepTheExistingBehavior() {
        let card = LearningCard(id: "b", wordTarget: "perro", wordNative: "dog", sentenceTarget: "El perro corre", sentenceNative: "")
        let others = ["gato", "casa", "sol"].map { LearningCard(id: $0, wordTarget: $0, wordNative: $0, sentenceTarget: "", sentenceNative: "") }
        let challenge = ClozeManager.shared.generateChallenge(for: card, distractors: others, optionCount: 4)
        XCTAssertEqual(challenge.options.count, 4)
        XCTAssertEqual(challenge.sentenceWithBlank, "El _______ corre")
    }

    func testWordThenSentenceNeedsWordTimingsOnEveryCard() throws {
        let story = try adapter()
        var deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        if StoryGameProfile(cards: deck.cards).allCardsHaveWordAudio {
            XCTAssertEqual(StoryGameProfile(cards: deck.cards).audioClozeAudioSequences, [.wordThenSentence, .sentenceOnly])
        }
        deck.cards[0].audioWordFile = nil
        let profile = StoryGameProfile(cards: deck.cards)
        XCTAssertEqual(profile.audioClozeAudioSequences, [.sentenceOnly])
        var config = GameConfiguration.from(preset: .inputFocus)
        config.audioClozeAudioSequence = .wordThenSentence
        profile.clamp(&config)
        XCTAssertEqual(config.audioClozeAudioSequence, .sentenceOnly)
    }

    func testMultiTokenAnswerIsTimedAcrossAllItsTokens() throws {
        let story = try adapter()
        let clip = try XCTUnwrap(story.package.audioManifest.spokenUnits.first { !$0.wordTimings.isEmpty })
        let timings = clip.wordTimings
        let unitID = timings[0].textUnitID
        let range = try XCTUnwrap(PublishedStoryClozeDeckBuilder.wordRange(in: clip, unitID: unitID, tokenIDs: [timings[0].tokenID, timings[1].tokenID]))
        XCTAssertEqual(range.start, TimeInterval(timings[0].startMs) / 1000)
        XCTAssertEqual(range.end, TimeInterval(timings[1].endMs) / 1000)
        XCTAssertNil(PublishedStoryClozeDeckBuilder.wordRange(in: clip, unitID: unitID, tokenIDs: [timings[0].tokenID, "missing"]))
    }

    func testListeningDeckDoesNotOfferOtherGames() throws {
        let story = try adapter()
        let deck = PublishedStoryClozeDeckBuilder.build(story: story, scope: .wholeStory)
        XCTAssertEqual(StoryGameProfile(cards: deck.cards).supportedModes, [.audioCloze])
        XCTAssertTrue(DataManager().storyGameProfile(for: PublishedStoryGameDeckBuilder.metadata(for: deck)) == nil)
    }
}
