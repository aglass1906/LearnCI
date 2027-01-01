import XCTest
@testable import LearnCI

/// A generator with a fixed sequence, so shuffles are repeatable.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}

final class StoryOrderingGamesTests: XCTestCase {
    private let rowID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

    private func adapter(_ edit: (inout PublishedStoryV1.Package) -> Void = { _ in }) throws -> PublishedStoryAdapter {
        var package = try PublishedStoryFixture.package("audio_story")
        edit(&package)
        return PublishedStoryAdapter(rowID: rowID, package: package)
    }

    private func unit(_ text: String, tokens: [(String, String, Int, Int)]) -> PublishedStoryAdapter.Unit {
        PublishedStoryAdapter.Unit(
            id: "u", chapterID: "c", sceneID: "s", kind: .narrationSentence, text: text, translation: nil,
            tokens: tokens.map { PublishedStoryV1.Token(id: $0.0, text: $0.1, characterStart: $0.2, characterEnd: $0.3) },
            speaker: nil, paragraphStart: true, heading: nil, contentHash: "h"
        )
    }

    private func words(_ texts: [String]) -> [(String, String, Int, Int)] {
        var position = 0
        return texts.enumerated().map { index, text in
            defer { position += text.unicodeScalars.count + 1 }
            return ("t\(index)", text, position, position + text.unicodeScalars.count)
        }
    }

    // MARK: - Shuffling

    func testShuffleNeverStartsInTheCorrectOrder() {
        var generator = SeededGenerator(state: 7)
        for keys in [["a", "b"], ["a", "b", "c"], ["a", "a", "b"], ["a", "b", "a", "b"], ["la", "casa", "y", "la", "casa"]] {
            for _ in 0..<200 {
                let order = OrderingRules.shuffledIndices(keys: keys, using: &generator)
                XCTAssertEqual(order.sorted(), Array(keys.indices))
                XCTAssertNotEqual(order.map { keys[$0] }, keys)
            }
        }
    }

    func testShuffleOfIdenticalKeysReturnsTheOriginalOrder() {
        XCTAssertEqual(OrderingRules.shuffledIndices(keys: ["a", "a", "a"]), [0, 1, 2])
        XCTAssertEqual(OrderingRules.shuffledIndices(keys: ["a"]), [0])
        XCTAssertEqual(OrderingRules.shuffledIndices(keys: []), [])
    }

    // MARK: - Word Order exercises

    func testTokenCountMustBeThreeToTwelve() {
        XCTAssertNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit("a b", tokens: words(["a", "b"]))))
        XCTAssertNotNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit("a b c", tokens: words(["a", "b", "c"]))))
        let twelve = (1...12).map { "w\($0)" }
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit(twelve.joined(separator: " "), tokens: words(twelve))), twelve)
        let thirteen = (1...13).map { "w\($0)" }
        XCTAssertNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit(thirteen.joined(separator: " "), tokens: words(thirteen))))
    }

    func testUnitWhoseTokensAreAllIdenticalIsExcluded() {
        XCTAssertNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit("no no no", tokens: words(["no", "no", "no"]))))
        XCTAssertNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit("No no NO", tokens: words(["No", "no", "NO"]))))
        XCTAssertNotNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit("no no sí", tokens: words(["no", "no", "sí"]))))
    }

    func testTokensWithoutTextAreReadFromTheirCodePointRange() {
        // No spaces between words, and the emoji is one code point but two UTF-16 units.
        let text = "😀我喜欢猫咪"
        let tokens = [("a", "", 0, 1), ("b", "", 1, 2), ("c", "", 2, 4), ("d", "", 4, 6)]
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit(text, tokens: tokens)), ["😀", "我", "喜欢", "猫咪"])
        XCTAssertNil(PublishedStoryOrderingDeckBuilder.wordOrderTokens(for: unit(text, tokens: [("a", "", 0, 1), ("b", "", 1, 2), ("bad", "", 40, 45)])))
    }

    func testWordOrderDeckUsesCapableUnitsAndTheirTranslation() throws {
        let story = try adapter()
        let deck = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: story, scope: .wholeStory)
        let first = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(first.wordOrder?.tokens, ["Elena", "recuerda", "el", "mercado"])
        XCTAssertEqual(first.wordOrder?.sentence, "Elena recuerda el mercado.")
        XCTAssertEqual(first.sentenceNative, "Elena remembers the market.")
        XCTAssertEqual(deck.supportedModes, [.wordOrder])
        XCTAssertEqual(deck.baseFolderName, PublishedStoryOrderingDeckBuilder.wordOrderFolderName(for: rowID))
        XCTAssertTrue(deck.cards.allSatisfy { story.unitHasCapability($0.id, "word_order") })

        let withoutCapability = try adapter { package in
            package.learningManifest.capabilities.textUnits = [:]
            for key in package.learningManifest.capabilities.byLanguage.keys {
                package.learningManifest.capabilities.byLanguage[key]?.textUnits = [:]
            }
        }
        let empty = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: withoutCapability, scope: .wholeStory)
        XCTAssertTrue(empty.cards.isEmpty)
        XCTAssertFalse(PublishedStoryOrderingDeckBuilder.isPlayable(empty))
    }

    func testChapterScopeKeepsOnlyThatChaptersSentences() throws {
        let story = try adapter()
        let chapter = try XCTUnwrap(story.chapters.first { $0.id.hasPrefix("ch_d8f23c54") })
        let deck = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: story, scope: .chapter(chapter.id))
        XCTAssertFalse(deck.cards.isEmpty)
        XCTAssertTrue(deck.cards.allSatisfy { story.unit($0.id)?.chapterID == chapter.id })
        XCTAssertLessThan(deck.cards.count, PublishedStoryOrderingDeckBuilder.buildWordOrder(story: story, scope: .wholeStory).cards.count)
    }

    func testSentenceClipIsKeptWhenTheStoryHasOne() throws {
        let story = try adapter()
        let deck = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: story, scope: .wholeStory)
        for card in deck.cards {
            XCTAssertEqual(card.audioSentenceFile != nil, story.clip(forUnit: card.id) != nil)
        }
        let silent = try adapter { $0.audioManifest.spokenUnits = [] }
        let silentDeck = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: silent, scope: .wholeStory)
        XCTAssertFalse(silentDeck.cards.isEmpty)
        XCTAssertTrue(silentDeck.cards.allSatisfy { $0.audioSentenceFile == nil })
    }

    // MARK: - Word Order play

    private func round(_ tokens: [String]) -> PreparedWordOrder {
        PreparedWordOrder(tokens: tokens, sentence: tokens.joined(separator: " "))
    }

    private func arrange(_ model: WordOrderGameViewModel, _ texts: [String]) {
        for text in texts {
            guard let token = model.bank.first(where: { $0.text == text }) else { return XCTFail("\(text) not in bank") }
            model.place(token)
        }
    }

    func testRepeatedWordsAreInterchangeable() {
        let model = WordOrderGameViewModel()
        var generator = SeededGenerator(state: 3)
        model.load(round(["la", "casa", "y", "la", "casa"]), using: &generator)
        XCTAssertEqual(model.bank.count, 5)
        XCTAssertFalse(model.bank.map(\.text) == ["la", "casa", "y", "la", "casa"])
        // Taking the first "la" from the bank is as good as the second.
        arrange(model, ["la", "casa", "y", "la", "casa"])
        XCTAssertTrue(model.canCheck)
        XCTAssertEqual(model.check(), .correct)
        XCTAssertTrue(model.solvedFirstTry)
    }

    func testCheckNeedsEveryWordPlacedAndTapsMoveWordsBack() throws {
        let model = WordOrderGameViewModel()
        model.load(round(["uno", "dos", "tres"]))
        XCTAssertFalse(model.canCheck)
        XCTAssertNil(model.check())
        arrange(model, ["uno", "dos"])
        XCTAssertFalse(model.canCheck)
        let placed = try XCTUnwrap(model.placed.first)
        model.remove(placed)
        XCTAssertEqual(model.placed.map(\.text), ["dos"])
        XCTAssertTrue(model.bank.contains(placed))
        arrange(model, ["uno", "tres"])
        XCTAssertTrue(model.canCheck)
        XCTAssertEqual(model.attempts, 0)
    }

    func testWrongAnswerAllowsOneRetryThenShowsTheCorrectOrder() {
        let model = WordOrderGameViewModel()
        model.load(round(["uno", "dos", "tres"]))
        arrange(model, ["tres", "dos", "uno"])
        XCTAssertEqual(model.check(), .retry)
        XCTAssertFalse(model.isFinished)
        XCTAssertTrue(model.isRetrying)
        // Rearranging clears the message and keeps playing.
        model.remove(model.placed[0])
        XCTAssertFalse(model.isRetrying)
        arrange(model, ["tres"])
        XCTAssertEqual(model.check(), .revealed)
        XCTAssertTrue(model.isFinished)
        XCTAssertFalse(model.isCorrect)
        XCTAssertEqual(model.placed.map(\.text), ["uno", "dos", "tres"])
        XCTAssertTrue(model.bank.isEmpty)
        // A finished round cannot be changed or checked again.
        model.remove(model.placed[0])
        XCTAssertEqual(model.placed.count, 3)
        XCTAssertNil(model.check())
    }

    func testCorrectRetryCountsAsCorrectButNotFirstTry() {
        let model = WordOrderGameViewModel()
        model.load(round(["uno", "dos", "tres"]))
        arrange(model, ["dos", "uno", "tres"])
        XCTAssertEqual(model.check(), .retry)
        while let token = model.placed.first { model.remove(token) }
        arrange(model, ["uno", "dos", "tres"])
        XCTAssertEqual(model.check(), .correct)
        XCTAssertTrue(model.isCorrect)
        XCTAssertFalse(model.solvedFirstTry)
    }

    // MARK: - Scene Ordering exercises

    func testRoundsHoldThreeToFiveScenes() {
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 0), [])
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 2), [])
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 3), [3])
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 5), [5])
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 6), [3, 3])
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 7), [4, 3])
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: 11), [4, 4, 3])
        for count in 3...60 {
            let sizes = PublishedStoryOrderingDeckBuilder.roundSizes(forSceneCount: count)
            XCTAssertEqual(sizes.reduce(0, +), count)
            XCTAssertTrue(sizes.allSatisfy { (3...5).contains($0) }, "\(count) scenes")
        }
    }

    /// The fixture's chapters have two scenes each; this adds scenes so one chapter has `count`.
    private func story(sceneCount count: Int, capability: Bool = true) throws -> PublishedStoryAdapter {
        try adapter { package in
            if capability { package.learningManifest.capabilities.story.append("scene_ordering") }
            guard let index = package.chapters.firstIndex(where: { $0.id.hasPrefix("ch_d8f23c54") }) else { return }
            var scenes = package.chapters[index].scenes.filter { $0.sceneType == .scene }
            let intro = package.chapters[index].scenes.filter { $0.sceneType != .scene }
            while scenes.count < count {
                var extra = scenes[0]
                extra.id = "sc_extra_\(scenes.count)"
                extra.sequence = 100 + scenes.count
                extra.title = "Extra \(scenes.count)"
                scenes.append(extra)
            }
            package.chapters[index].scenes = intro + Array(scenes.prefix(count))
        }
    }

    private func chapterID(_ story: PublishedStoryAdapter) -> String {
        story.chapters.first { $0.id.hasPrefix("ch_d8f23c54") }!.id
    }

    func testChapterWithThreeScenesMakesOneRoundInStoryOrder() throws {
        let story = try story(sceneCount: 3)
        let deck = PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: .chapter(chapterID(story)))
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(deck.cards.count, 1)
        let scenes = try XCTUnwrap(card.sceneOrder).scenes
        XCTAssertEqual(scenes.count, 3)
        XCTAssertEqual(scenes.map(\.id), story.chapters.first { $0.id == chapterID(story) }!.scenes.filter { $0.sceneType == .scene }.map(\.id))
        XCTAssertEqual(scenes[0].title, "Scene 1.1")
        XCTAssertFalse(scenes[0].firstLine.isEmpty)
        XCTAssertEqual(deck.supportedModes, [.sceneOrdering])
        XCTAssertTrue(deck.isStoryDeck)
    }

    func testChaptersWithFewerThanThreeScenesAreSkipped() throws {
        let story = try story(sceneCount: 2)
        XCTAssertTrue(PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: .wholeStory).cards.isEmpty)
        let threeScenes = try self.story(sceneCount: 3)
        // Only the chapter with enough scenes makes a round, and the whole story is the sum of its chapters.
        XCTAssertEqual(PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: threeScenes, scope: .wholeStory).cards.count, 1)
        XCTAssertTrue(PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: threeScenes, scope: .chapter("ch_epilogue")).cards.isEmpty)
    }

    func testSceneOrderingNeedsTheStoryCapability() throws {
        let story = try story(sceneCount: 4, capability: false)
        let deck = PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: .wholeStory)
        XCTAssertTrue(deck.cards.isEmpty)
        XCTAssertFalse(PublishedStoryOrderingDeckBuilder.isPlayable(deck))
    }

    func testSceneWithoutAnImageHasNoImageFile() throws {
        let story = try story(sceneCount: 3)
        let deck = PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: .wholeStory)
        for scene in try XCTUnwrap(deck.cards.first?.sceneOrder).scenes {
            XCTAssertEqual(scene.imageFile != nil, story.image(forScene: scene.id) != nil)
        }
    }

    // MARK: - Scene Ordering play

    private func sceneRound(_ count: Int) -> PreparedSceneOrder {
        PreparedSceneOrder(
            chapterTitle: "Capítulo",
            scenes: (1...count).map { PreparedSceneOrder.Scene(id: "s\($0)", title: "Escena \($0)", firstLine: "Línea \($0)", imageFile: nil) }
        )
    }

    func testScenesNeverStartInOrder() {
        var generator = SeededGenerator(state: 11)
        let model = SceneOrderGameViewModel()
        for count in 3...5 {
            for _ in 0..<100 {
                model.load(sceneRound(count), using: &generator)
                XCTAssertFalse(model.matchesAnswer)
                XCTAssertEqual(Set(model.arranged.map(\.id)).count, count)
            }
        }
    }

    func testMoveButtonsAndDragReorderScenes() {
        let model = SceneOrderGameViewModel()
        model.load(sceneRound(3))
        let target = ["s1", "s2", "s3"]
        // Use the move controls until the order matches.
        for (position, id) in target.enumerated() {
            while let current = model.arranged.firstIndex(where: { $0.id == id }), current > position {
                model.move(model.arranged[current], by: -1)
            }
        }
        XCTAssertEqual(model.arranged.map(\.id), target)
        // The top scene cannot move up and the bottom one cannot move down.
        model.move(model.arranged[0], by: -1)
        model.move(model.arranged[2], by: 1)
        XCTAssertEqual(model.arranged.map(\.id), target)
        // A drag of the first scene to the end.
        model.move(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(model.arranged.map(\.id), ["s2", "s3", "s1"])
    }

    func testSceneWrongAnswerAllowsOneRetryThenShowsTheCorrectOrder() {
        let model = SceneOrderGameViewModel()
        var generator = SeededGenerator(state: 5)
        model.load(sceneRound(4), using: &generator)
        XCTAssertEqual(model.check(), .retry)
        XCTAssertFalse(model.isFinished)
        XCTAssertEqual(model.check(), .revealed)
        XCTAssertTrue(model.isFinished)
        XCTAssertFalse(model.isCorrect)
        XCTAssertEqual(model.arranged.map(\.id), ["s1", "s2", "s3", "s4"])
        model.move(model.arranged[0], by: 1)
        XCTAssertEqual(model.arranged.map(\.id), ["s1", "s2", "s3", "s4"])
        XCTAssertNil(model.check())
    }

    func testSceneCorrectOnFirstCheck() {
        let model = SceneOrderGameViewModel()
        model.load(sceneRound(3))
        for (position, id) in ["s1", "s2", "s3"].enumerated() {
            while let current = model.arranged.firstIndex(where: { $0.id == id }), current > position {
                model.move(model.arranged[current], by: -1)
            }
        }
        XCTAssertEqual(model.check(), .correct)
        XCTAssertTrue(model.solvedFirstTry)
    }

    // MARK: - Session

    func testOrderingDecksOfferOnlyTheirOwnGame() throws {
        let word = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: try adapter(), scope: .wholeStory)
        XCTAssertEqual(StoryGameProfile(cards: word.cards).supportedModes, [.wordOrder])
        let scenes = PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: try story(sceneCount: 3), scope: .wholeStory)
        XCTAssertEqual(StoryGameProfile(cards: scenes.cards).supportedModes, [.sceneOrdering])
        XCTAssertEqual(PublishedStoryGameDeckBuilder.gameTypes(forDecks: [scenes, word]), [.wordOrder, .sceneOrdering])
    }

    func testStoryWithOnlyOrderingContentStillOffersGames() throws {
        let story = try adapter { package in
            package.learningManifest.capabilities.story.removeAll { $0 == "flashcards" || $0 == "listening" }
            package.learningManifest.cloze = []
            for key in package.learningManifest.capabilities.byLanguage.keys {
                package.learningManifest.capabilities.byLanguage[key]?.story.removeAll { $0 == "flashcards" }
            }
        }
        XCTAssertTrue(PublishedStoryGameDeckBuilder.canPlay(story))
        XCTAssertEqual(PublishedStoryGameDeckBuilder.choices(for: story).first?.noun, "sentence")
        XCTAssertEqual(Set(PublishedStoryGameDeckBuilder.ownDecks(story: story, scope: .wholeStory).keys), [.wordOrder])
    }

    func testSessionPlaysAtMostTenRoundsAndNeverUsesTheSmartQueue() throws {
        var deck = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: try adapter(), scope: .wholeStory)
        let template = try XCTUnwrap(deck.cards.first)
        deck.cards = (0..<14).map { index in
            var card = template
            card.id = "round-\(index)"
            return card
        }
        let model = GameSessionViewModel(audioManager: AudioManager.shared)
        model.startSession(
            deck: deck, selectedPreset: .inputFocus, customConfig: GameConfiguration.from(preset: .inputFocus),
            gameType: .wordOrder, order: .smart, confirmationStyle: .quiz, navigationStyle: .buttons,
            autoNextDelay: 1, ttsRate: 0.5, useTTSFallback: false, sessionDuration: 5, sessionCardGoal: 20
        )
        defer { model.endSession() }
        XCTAssertEqual(model.sessionCardGoal, 10)
        XCTAssertEqual(model.sessionCards.count, 10)
        XCTAssertNotEqual(model.sessionConfig.order, .smart)
    }

    // MARK: - Settings and audio

    func testOrderingSettingsDefaultToAutoplayAndEverythingShown() {
        let config = GameConfiguration.from(preset: .inputFocus)
        XCTAssertEqual(config.wordOrderAudio, .autoplay)
        XCTAssertEqual(config.wordOrderTranslation, .visible)
        XCTAssertTrue(config.wordOrderReplayAfterAnswer)
        XCTAssertTrue(config.sceneOrderAudioButtons)
        XCTAssertTrue(config.sceneOrderShowPictures)
        XCTAssertTrue(config.sceneOrderShowFirstLine)
    }

    func testOrderingSettingsSurviveSavingAndOldSettingsGetDefaults() throws {
        var config = GameConfiguration.from(preset: .inputFocus)
        config.wordOrderAudio = .manual
        config.wordOrderTranslation = .hint
        config.wordOrderReplayAfterAnswer = false
        config.sceneOrderAudioButtons = false
        config.sceneOrderShowPictures = false
        config.sceneOrderShowFirstLine = false
        let decoded = try JSONDecoder().decode(GameConfiguration.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(decoded.wordOrderAudio, .manual)
        XCTAssertEqual(decoded.wordOrderTranslation, .hint)
        XCTAssertFalse(decoded.wordOrderReplayAfterAnswer)
        XCTAssertFalse(decoded.sceneOrderAudioButtons)
        XCTAssertFalse(decoded.sceneOrderShowPictures)
        XCTAssertFalse(decoded.sceneOrderShowFirstLine)

        // Settings saved before these options existed decode with the defaults.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        for key in ["wordOrderAudio", "wordOrderTranslation", "wordOrderReplayAfterAnswer",
                    "sceneOrderAudioButtons", "sceneOrderShowPictures", "sceneOrderShowFirstLine"] {
            object.removeValue(forKey: key)
        }
        let legacy = try JSONDecoder().decode(GameConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.wordOrderAudio, .autoplay)
        XCTAssertTrue(legacy.sceneOrderShowPictures)
    }

    func testSceneAudioBelongsToTheFirstLineWhenItHasARecording() throws {
        let story = try story(sceneCount: 3)
        let deck = PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: story, scope: .wholeStory)
        let scenes = try XCTUnwrap(deck.cards.first?.sceneOrder).scenes
        for scene in scenes {
            // A scene with no text has no first line and so nothing to play.
            guard let unitID = scene.firstLineUnitID else {
                XCTAssertNil(scene.audioFile)
                continue
            }
            XCTAssertEqual(story.unit(unitID)?.text, scene.firstLine)
            XCTAssertEqual(scene.audioFile != nil, story.clip(forUnit: unitID) != nil)
        }
        let silent = try adapter { package in
            package.learningManifest.capabilities.story.append("scene_ordering")
            package.audioManifest.spokenUnits = []
        }
        XCTAssertTrue(PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: silent, scope: .wholeStory)
            .cards.allSatisfy { $0.sceneOrder?.scenes.allSatisfy { $0.audioFile == nil } == true })
    }

    func testProfileReportsWhetherTheOrderingDecksHaveAudio() throws {
        let word = PublishedStoryOrderingDeckBuilder.buildWordOrder(story: try adapter(), scope: .wholeStory)
        XCTAssertEqual(StoryGameProfile(cards: word.cards).hasSentenceAudio, word.cards.contains { $0.audioSentenceFile != nil })
        var silent = word
        for index in silent.cards.indices { silent.cards[index].audioSentenceFile = nil }
        XCTAssertFalse(StoryGameProfile(cards: silent.cards).hasSentenceAudio)

        var scenes = PublishedStoryOrderingDeckBuilder.buildSceneOrder(story: try story(sceneCount: 3), scope: .wholeStory)
        for index in scenes.cards.indices {
            for scene in scenes.cards[index].sceneOrder?.scenes.indices ?? 0..<0 {
                scenes.cards[index].sceneOrder?.scenes[scene].audioFile = nil
            }
        }
        XCTAssertFalse(StoryGameProfile(cards: scenes.cards).hasSceneAudio)
    }
}
