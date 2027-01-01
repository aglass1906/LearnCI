import XCTest
@testable import LearnCI

final class PublishedStoryGameTests: XCTestCase {
    private let rowID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

    private func source(scene: String) -> LearningCardSourceReference {
        LearningCardSourceReference(
            publishedStoryID: rowID.uuidString.lowercased(), storyID: "story", contentRevision: 1, languageCode: "es",
            chapterID: "ch1", sceneID: scene, textUnitID: "tu_\(scene)", contentHash: "h"
        )
    }

    private func card(
        _ index: Int,
        word: String? = nil,
        meaning: String? = nil,
        scene: String? = nil,
        image: Bool = false,
        wordAudio: Bool = false,
        pos: String? = nil,
        cefr: String? = nil
    ) -> LearningCard {
        LearningCard(
            id: "voc_\(index)",
            wordTarget: word ?? "palabra\(index)",
            wordNative: meaning ?? "word\(index)",
            sentenceTarget: "Frase \(index).",
            sentenceNative: "Sentence \(index).",
            audioWordFile: wordAudio ? "voc_\(index)-word.mp3" : nil,
            audioSentenceFile: wordAudio ? "voc_\(index)-sentence.mp3" : nil,
            mediaFile: image ? "voc_\(index)-image" : nil,
            sourceReference: source(scene: scene ?? "sc_\(index)"),
            partOfSpeech: pos,
            cefrLevel: cefr
        )
    }

    private func cards(_ count: Int, image: Bool = false, wordAudio: Bool = false) -> [LearningCard] {
        (0..<count).map { card($0, image: image, wordAudio: wordAudio) }
    }

    // MARK: - Eligibility thresholds

    func testGameThresholds() {
        XCTAssertEqual(StoryGameProfile(cards: cards(1)).supportedModes, [.story])
        XCTAssertEqual(StoryGameProfile(cards: cards(2)).supportedModes, [.story])
        XCTAssertEqual(
            StoryGameProfile(cards: cards(3)).supportedModes,
            [.story, .memoryMatch, .linker, .multipleChoice, .wordRain]
        )
        XCTAssertFalse(StoryGameProfile(cards: cards(5)).supportedModes.contains(.wordCrush))
        XCTAssertTrue(StoryGameProfile(cards: cards(6)).supportedModes.contains(.wordCrush))
        XCTAssertTrue(StoryGameProfile(cards: []).supportedModes.isEmpty)
    }

    func testOptionCountsFollowTheDeckSize() {
        let three = StoryGameProfile(cards: cards(3))
        XCTAssertEqual(three.multipleChoiceOptionCounts, [2, 3])
        XCTAssertEqual(three.wordRainWordCounts, 2...3)
        XCTAssertEqual(three.wordCrushGridSizes, [])

        let six = StoryGameProfile(cards: cards(6))
        XCTAssertEqual(six.multipleChoiceOptionCounts, [2, 3, 4])
        XCTAssertEqual(six.wordRainWordCounts, 2...5)
        XCTAssertEqual(six.wordCrushGridSizes, [.small])

        XCTAssertEqual(StoryGameProfile(cards: cards(10)).wordCrushGridSizes, [.small, .medium])
        XCTAssertEqual(StoryGameProfile(cards: cards(15)).wordCrushGridSizes, [.small, .medium, .large])
    }

    func testClampBringsSavedOptionsInsideTheDeck() {
        var config = GameConfiguration.from(preset: .inputFocus)
        config.multipleChoiceOptionCount = 4
        config.wordRainWordCount = 5
        config.memoryMatchMode = .pictureToWord
        config.wordCrushDisplayMode = .imageToWord
        config.multipleChoiceStimulusMode = .audioOnly
        StoryGameProfile(cards: cards(3)).clamp(&config)
        XCTAssertEqual(config.multipleChoiceOptionCount, 3)
        XCTAssertEqual(config.wordRainWordCount, 3)
        XCTAssertEqual(config.memoryMatchMode, .wordToWord)
        XCTAssertEqual(config.wordCrushDisplayMode, .wordToWord)
        XCTAssertEqual(config.multipleChoiceStimulusMode, .sentenceAndAudio)
    }

    // MARK: - Distinct cards

    func testDuplicateWordsAndTranslationsAreDropped() {
        let all = [
            card(0, word: "casa", meaning: "house"),
            card(1, word: "hogar", meaning: "house"),
            card(2, word: "CASA", meaning: "home"),
            card(3, word: "perro", meaning: " Dog "),
            card(4, word: "can", meaning: "dog"),
            card(5, word: "gato", meaning: "cat")
        ]
        XCTAssertEqual(StoryGameProfile.distinctCards(all).map(\.id), ["voc_0", "voc_3", "voc_5"])
    }

    // MARK: - Pictures and audio

    func testSharedSceneImagesCountOnce() {
        let shared = [
            card(0, scene: "sc_a", image: true),
            card(1, scene: "sc_a", image: true),
            card(2, scene: "sc_b", image: true),
            card(3, scene: "sc_b", image: true),
            card(4, scene: "sc_c", image: true)
        ]
        let profile = StoryGameProfile(cards: shared)
        XCTAssertEqual(profile.distinctImageCount, 3)
        XCTAssertEqual(StoryGameProfile.onePerImage(shared).map(\.id), ["voc_0", "voc_2", "voc_4"])
        XCTAssertEqual(profile.memoryMatchModes, [.wordToWord, .wordToPicture, .pictureToWord])
        XCTAssertTrue(profile.linkerRounds.contains(.image))
    }

    func testPictureOptionsNeedEnoughDistinctImages() {
        let twoScenes = [
            card(0, scene: "sc_a", image: true), card(1, scene: "sc_a", image: true),
            card(2, scene: "sc_b", image: true), card(3, scene: "sc_b", image: true)
        ]
        let profile = StoryGameProfile(cards: twoScenes)
        XCTAssertEqual(profile.memoryMatchModes, [.wordToWord])
        XCTAssertEqual(profile.linkerRounds, [.word])

        let noImages = StoryGameProfile(cards: cards(8))
        XCTAssertEqual(noImages.memoryMatchModes, [.wordToWord])
        XCTAssertEqual(noImages.wordCrushDisplayModes, [.wordToWord, .wordToSentence])
        XCTAssertEqual(StoryGameProfile(cards: cards(6, image: true)).wordCrushDisplayModes.last, .imageToWord)
    }

    func testAudioOptionsNeedAudioOnEveryCard() {
        XCTAssertEqual(StoryGameProfile(cards: cards(4)).linkerRounds, [.word])
        XCTAssertFalse(StoryGameProfile(cards: cards(4)).multipleChoiceStimulusModes.contains(.audioOnly))

        let audio = StoryGameProfile(cards: cards(4, wordAudio: true))
        XCTAssertEqual(audio.linkerRounds, [.word, .audio])
        XCTAssertTrue(audio.multipleChoiceStimulusModes.contains(.audioOnly))

        var partial = cards(4, wordAudio: true)
        partial[2].audioWordFile = nil
        partial[2].audioSentenceFile = nil
        let profile = StoryGameProfile(cards: partial)
        XCTAssertEqual(profile.linkerRounds, [.word])
        XCTAssertFalse(profile.multipleChoiceStimulusModes.contains(.audioOnly))
    }

    // MARK: - Multiple Choice wrong answers

    func testWrongAnswersAreDeterministicAndExcludeTheAnswer() {
        let deck = (0..<8).map { card($0) }
        let first = MultipleChoiceManager.storyDistractors(for: deck[0], in: deck, count: 3)
        let second = MultipleChoiceManager.storyDistractors(for: deck[0], in: deck.reversed(), count: 3)
        XCTAssertEqual(first.count, 3)
        XCTAssertFalse(first.contains { $0.id == "voc_0" })
        XCTAssertEqual(Set(first.map(\.id)), Set(second.map(\.id)))
    }

    func testWrongAnswersPreferSamePartOfSpeechAndLevel() {
        let target = card(0, pos: "noun", cefr: "A1")
        let deck = [
            target,
            card(1, pos: "verb", cefr: "A1"),
            card(2, pos: "noun", cefr: "C1"),
            card(3, pos: "noun", cefr: "A2"),
            card(4, pos: "adjective", cefr: "A1"),
            card(5, pos: "noun", cefr: "A1")
        ]
        let picked = MultipleChoiceManager.storyDistractors(for: target, in: deck, count: 3)
        XCTAssertEqual(Set(picked.map(\.id)), ["voc_5", "voc_3", "voc_2"])
    }

    func testWrongAnswersSkipDuplicateMeanings() {
        let target = card(0, word: "casa", meaning: "house")
        let deck = [
            target,
            card(1, word: "hogar", meaning: "House"),
            card(2, word: "gato", meaning: "cat"),
            card(3, word: "felino", meaning: "cat"),
            card(4, word: "perro", meaning: "dog")
        ]
        let picked = MultipleChoiceManager.storyDistractors(for: target, in: deck, count: 3)
        XCTAssertEqual(Set(picked.map { $0.wordNative.lowercased() }), ["cat", "dog"])
    }

    func testWrongAnswersNeverComeFromTheQuestionSentence() {
        var target = card(0, word: "grupo", meaning: "group")
        target.sentenceTarget = "Un grupo de amigos fue a la Biblioteca del fin de semana."
        let deck = [
            target,
            card(1, word: "amigo", meaning: "friend"),
            card(2, word: "biblioteca", meaning: "library"),
            card(3, word: "fin de semana", meaning: "weekend"),
            card(4, word: "perro", meaning: "dog"),
            card(5, word: "gato", meaning: "cat")
        ]
        let picked = MultipleChoiceManager.storyDistractors(for: target, in: deck, count: 3)
        XCTAssertEqual(Set(picked.map(\.wordTarget)), ["perro", "gato"])
    }

    func testStoryChallengeUsesTextAnswersEvenWithPictures() {
        let deck = CardDeck(
            id: "d", language: .spanish, level: nil, title: "t", description: nil,
            cards: cards(4, image: true), proficiencyLevel: nil, supportedModes: nil,
            gameConfiguration: nil, defaults: nil, coverImage: nil, baseFolderName: nil
        )
        let challenge = MultipleChoiceManager.shared.generateChallenge(for: deck.cards[0], deck: deck, sessionCards: deck.cards, optionCount: 3)
        XCTAssertEqual(challenge.options.count, 3)
        XCTAssertEqual(challenge.mode, .text)
        XCTAssertTrue(challenge.options.contains { $0.id == "voc_0" })
    }

    func testBundledCardsKeepTheirPictureMode() {
        var plain = LearningCard(id: "a", wordTarget: "uno", wordNative: "one", sentenceTarget: "", sentenceNative: "", mediaFile: "uno.png")
        plain.sourceReference = nil
        let others = (0..<4).map { LearningCard(id: "b\($0)", wordTarget: "w\($0)", wordNative: "n\($0)", sentenceTarget: "", sentenceNative: "", mediaFile: "i\($0).png") }
        let deck = CardDeck(
            id: "d", language: .spanish, level: nil, title: "t", description: nil,
            cards: [plain] + others, proficiencyLevel: nil, supportedModes: nil,
            gameConfiguration: nil, defaults: nil, coverImage: nil, baseFolderName: nil
        )
        let challenge = MultipleChoiceManager.shared.generateChallenge(for: plain, deck: deck, sessionCards: deck.cards)
        XCTAssertEqual(challenge.mode, .image)
        XCTAssertNil(DataManager().storyGameProfile(for: PublishedStoryGameDeckBuilder.metadata(for: deck)))
    }

    // MARK: - Story game decks

    private func story(_ name: String = "story_book") throws -> PublishedStoryAdapter {
        PublishedStoryAdapter(rowID: rowID, package: try PublishedStoryFixture.package(name))
    }

    func testStoryGameDeckIsLockedToTheStoryAndOffersSupportedGames() throws {
        let adapter = try story()
        let deck = PublishedStoryGameDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertEqual(deck.cards.count, 3)
        XCTAssertEqual(deck.id, PublishedStoryGameDeckBuilder.deckID(rowID: rowID, scope: .wholeStory))
        XCTAssertNotEqual(deck.id, PublishedStoryFlashcardDeckBuilder.deckID(rowID: rowID, scope: .wholeStory))
        XCTAssertEqual(deck.baseFolderName, PublishedStoryGameDeckBuilder.folderName(for: rowID))
        XCTAssertTrue(deck.isStoryDeck)
        XCTAssertEqual(deck.supportedModes, [.story, .memoryMatch, .linker, .multipleChoice, .wordRain])
        XCTAssertEqual(PublishedStoryGameDeckBuilder.gameTypes(for: deck), [.memoryMatch, .multipleChoice, .linker, .wordRain, .story])
        XCTAssertTrue(PublishedStoryGameDeckBuilder.canPlay(adapter))

        let metadata = PublishedStoryGameDeckBuilder.metadata(for: deck)
        XCTAssertEqual(metadata.folderName, "Virtual")
        XCTAssertEqual(metadata.supportedModes, deck.supportedModes)
    }

    func testStoryGameDeckKeepsReadingOrder() throws {
        let adapter = try story()
        let games = PublishedStoryGameDeckBuilder.build(story: adapter, scope: .wholeStory)
        let flashcards = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertEqual(games.cards.map(\.id), flashcards.cards.map(\.id))
        XCTAssertEqual(games.cards.map(\.order), [0, 1, 2])
    }

    func testStoryGameChoicesListEveryPlayableScope() throws {
        let adapter = try story()
        let choices = PublishedStoryGameDeckBuilder.choices(for: adapter)
        XCTAssertEqual(choices.first?.title, "Whole Story")
        XCTAssertGreaterThanOrEqual(choices.count, 2)
        // A scope with no vocabulary games is still listed when another game can play there.
        for choice in choices where choice.noun == "word" {
            let deck = PublishedStoryGameDeckBuilder.build(story: adapter, scope: choice.scope)
            XCTAssertEqual(choice.cardCount, deck.cards.count)
            XCTAssertFalse(PublishedStoryGameDeckBuilder.gameTypes(for: deck).isEmpty)
        }
    }

    func testStoryCardsCarryPartOfSpeechForWrongAnswers() throws {
        let adapter = try story()
        let deck = PublishedStoryGameDeckBuilder.build(story: adapter, scope: .wholeStory)
        for card in deck.cards {
            let entry = adapter.vocabulary.first { $0.id == card.id }
            XCTAssertEqual(card.partOfSpeech, entry?.partOfSpeech)
            XCTAssertEqual(card.cefrLevel, entry?.estimatedCefr)
        }
    }

    func testModesRefreshAfterMediaIsLost() throws {
        let adapter = try story("audio_story")
        var deck = PublishedStoryGameDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertTrue(StoryGameProfile(cards: deck.cards).linkerRounds.contains(.audio))
        for index in deck.cards.indices {
            deck.cards[index].audioWordFile = nil
            deck.cards[index].audioSentenceFile = nil
        }
        let refreshed = PublishedStoryGameDeckBuilder.refreshingModes(of: deck)
        XCTAssertEqual(StoryGameProfile(cards: refreshed.cards).linkerRounds, [.word])
        XCTAssertEqual(refreshed.supportedModes, deck.supportedModes)
    }

    func testStoryGameDeckSurvivesEncodingWithPartOfSpeech() throws {
        let original = card(0, pos: "noun", cefr: "B1")
        let decoded = try JSONDecoder().decode(LearningCard.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded.partOfSpeech, "noun")
        XCTAssertEqual(decoded.cefrLevel, "B1")
    }
}
