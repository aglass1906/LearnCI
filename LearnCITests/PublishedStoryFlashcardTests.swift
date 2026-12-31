import XCTest
@testable import LearnCI

final class PublishedStoryFlashcardTests: XCTestCase {
    private let rowID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

    private func story(_ name: String = "story_book") throws -> PublishedStoryAdapter {
        PublishedStoryAdapter(rowID: rowID, package: try PublishedStoryFixture.package(name))
    }

    func testAllSixFixturesBuildWholeStoryAndChapterDecks() throws {
        for name in PublishedStoryFixture.names {
            let adapter = try story(name)
            XCTAssertTrue(adapter.hasLearningCapability("flashcards"), name)
            let whole = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
            XCTAssertEqual(whole.cards.count, 3, name)
            XCTAssertEqual(Set(whole.cards.map(\.wordTarget)), ["mercado", "fruta", "casa"], name)
            XCTAssertTrue(whole.cards.allSatisfy { $0.sourceReference != nil }, name)
            XCTAssertEqual(whole.id, PublishedStoryFlashcardDeckBuilder.deckID(rowID: rowID, scope: .wholeStory), name)

            let choices = PublishedStoryFlashcardDeckBuilder.choices(for: adapter)
            XCTAssertEqual(choices.first?.title, "Whole Story", name)
            XCTAssertEqual(choices.first?.cardCount, 3, name)
            XCTAssertGreaterThanOrEqual(choices.count, 2, name)

            for choice in choices where choice.scope != .wholeStory {
                let chapter = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: choice.scope)
                XCTAssertEqual(chapter.cards.count, choice.cardCount, "\(name) \(choice.title)")
                XCTAssertFalse(chapter.cards.isEmpty, name)
            }
        }
    }

    func testDuplicateLemmasMergeIntoOneCard() throws {
        let adapter = try story()
        let whole = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertEqual(whole.cards.filter { $0.wordTarget == "mercado" }.count, 1)
        XCTAssertEqual(whole.cards.first { $0.wordTarget == "mercado" }?.id, "voc_es_0_0")

        let chapterID = adapter.vocabulary.first { $0.id == "voc_es_1_0" }!.chapterID
        let chapter = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .chapter(chapterID))
        XCTAssertEqual(chapter.cards.first { $0.wordTarget == "mercado" }?.id, "voc_es_1_0")
    }

    func testMissingTranslationsAreSkipped() throws {
        var package = try PublishedStoryFixture.package()
        for index in package.learningManifest.vocabulary.indices {
            switch package.learningManifest.vocabulary[index].lemma {
            case "mercado": package.learningManifest.vocabulary[index].translation = nil
            case "fruta": package.learningManifest.vocabulary[index].translation = "   "
            default: break
            }
        }
        let adapter = PublishedStoryAdapter(rowID: rowID, package: package)
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertEqual(Set(deck.cards.map(\.wordTarget)), ["casa"])
        XCTAssertTrue(PublishedStoryFlashcardDeckBuilder.canStudy(adapter))
    }

    func testStoryWithoutUsableVocabularyHasNoDeck() throws {
        var package = try PublishedStoryFixture.package()
        package.learningManifest.vocabulary = []
        let adapter = PublishedStoryAdapter(rowID: rowID, package: package)
        XCTAssertFalse(PublishedStoryFlashcardDeckBuilder.canStudy(adapter))
        XCTAssertTrue(PublishedStoryFlashcardDeckBuilder.choices(for: adapter).isEmpty)
    }

    func testL0StoryStillBuildsADeck() throws {
        var package = try PublishedStoryFixture.package()
        package.metadata.level = "L0"
        let adapter = PublishedStoryAdapter(rowID: rowID, package: package)
        XCTAssertTrue(PublishedStoryFlashcardDeckBuilder.canStudy(adapter))
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertEqual(deck.cards.count, 3)
        XCTAssertEqual(deck.level, .superBeginner)
        XCTAssertEqual(deck.proficiencyLevel, 0)
    }

    func testLongPassagesUseTheSentenceAroundTheOccurrence() throws {
        var package = try PublishedStoryFixture.package()
        let unitID = try firstOccurrenceUnitID(in: package, lemma: "mercado")
        try rewrite(unitID: unitID, in: &package, target: "Hola. Elena recuerda el mercado. Adios.", native: "Hello. Elena remembers the market. Bye.")
        package.learningManifest.vocabulary[0].occurrences[0].characterStart = codePointIndex(of: "mercado", in: "Hola. Elena recuerda el mercado. Adios.")

        let adapter = PublishedStoryAdapter(rowID: rowID, package: package)
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        let card = try XCTUnwrap(deck.cards.first { $0.wordTarget == "mercado" })
        XCTAssertEqual(card.sentenceTarget, "Elena recuerda el mercado.")
        XCTAssertEqual(card.sentenceNative, "Elena remembers the market.")
    }

    func testMismatchedSentenceCountsKeepTheWholeUnit() throws {
        var package = try PublishedStoryFixture.package()
        let unitID = try firstOccurrenceUnitID(in: package, lemma: "mercado")
        try rewrite(unitID: unitID, in: &package, target: "Hola. Elena recuerda el mercado.", native: "Hello Elena remembers the market.")
        package.learningManifest.vocabulary[0].occurrences[0].characterStart = codePointIndex(of: "mercado", in: "Hola. Elena recuerda el mercado.")
        let adapter = PublishedStoryAdapter(rowID: rowID, package: package)
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        let card = try XCTUnwrap(deck.cards.first { $0.wordTarget == "mercado" })
        XCTAssertEqual(card.sentenceTarget, "Hola. Elena recuerda el mercado.")
    }

    private func firstOccurrenceUnitID(in package: PublishedStoryV1.Package, lemma: String) throws -> String {
        let adapter = PublishedStoryAdapter(rowID: rowID, package: package)
        let entry = try XCTUnwrap(adapter.vocabulary.first { $0.lemma == lemma })
        return try XCTUnwrap(PublishedStoryFlashcardDeckBuilder.firstOccurrence(of: entry, in: adapter)?.textUnitID)
    }

    private func rewrite(unitID: String, in package: inout PublishedStoryV1.Package, target: String, native: String) throws {
        let index = try XCTUnwrap(package.textUnits.firstIndex { $0.id == unitID })
        var spanish = try XCTUnwrap(package.textUnits[index].byLanguage["es"])
        var english = try XCTUnwrap(package.textUnits[index].byLanguage["en"])
        spanish.text = target
        english.text = native
        package.textUnits[index].byLanguage["es"] = spanish
        package.textUnits[index].byLanguage["en"] = english
        if let vocabIndex = package.learningManifest.vocabulary.firstIndex(where: { $0.lemma == "mercado" && $0.occurrences.contains { $0.textUnitID == unitID } }) {
            if let occIndex = package.learningManifest.vocabulary[vocabIndex].occurrences.firstIndex(where: { $0.textUnitID == unitID }) {
                package.learningManifest.vocabulary[vocabIndex].occurrences[occIndex].characterStart = codePointIndex(of: "mercado", in: target)
            }
        }
    }

    private func codePointIndex(of needle: String, in text: String) -> Int {
        let haystack = Array(text.unicodeScalars)
        let query = Array(needle.unicodeScalars)
        for start in 0...(haystack.count - query.count) where Array(haystack[start..<(start + query.count)]) == query {
            return start
        }
        return 0
    }

    func testAudioStoryCardsCarryClipAndWordTimingFilenames() throws {
        let adapter = try story("audio_story")
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        let card = try XCTUnwrap(deck.cards.first { $0.wordTarget == "mercado" })
        XCTAssertEqual(card.audioSentenceFile, "\(card.id)-sentence.mp3")
        XCTAssertEqual(card.audioWordFile, "\(card.id)-word.mp3")
        XCTAssertNotNil(card.sourceReference?.spokenUnitID)
        XCTAssertEqual(deck.nativeLanguage, .english)
    }

    func testStoryBookWithoutAudioOmitsCardAudio() throws {
        let adapter = try story("story_book")
        XCTAssertFalse(adapter.hasAudio)
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertTrue(deck.cards.allSatisfy { $0.audioWordFile == nil && $0.audioSentenceFile == nil })
    }

    func testMediaCatalogResolvesRegisteredFilesByFolderAndName() throws {
        let catalog = StoryCardMediaCatalog()
        let folder = PublishedStoryFlashcardDeckBuilder.folderName(for: rowID)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("story-card-\(UUID().uuidString).mp3")
        try Data("clip".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        catalog.register(folderName: folder, filename: "voc_es_0_0-word.mp3", url: file, start: 0.6, end: 0.8)
        let clip = try XCTUnwrap(catalog.clip(folderName: folder, filename: "voc_es_0_0-word.mp3"))
        XCTAssertEqual(clip.url, file)
        XCTAssertEqual(clip.start, 0.6)
        XCTAssertEqual(clip.end, 0.8)
        XCTAssertNil(catalog.url(folderName: "other", filename: "voc_es_0_0-word.mp3"))
    }

    func testSharedCatalogIsVisibleToAudioAndDataManagers() throws {
        let folder = "story-flashcards-test-\(UUID().uuidString)"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shared-\(UUID().uuidString).png")
        try Data("img".utf8).write(to: file)
        defer {
            StoryCardMediaCatalog.shared.remove(folderName: folder)
            try? FileManager.default.removeItem(at: file)
        }
        StoryCardMediaCatalog.shared.register(folderName: folder, filename: "card-image", url: file)
        XCTAssertEqual(DataManager().resolveURL(folderName: folder, filename: "card-image"), file)
        XCTAssertTrue(AudioManager.shared.audioExists(named: "card-image", folderName: folder))
    }

    func testPreparerLeavesCardsWithoutMediaWhenDownloadFails() async throws {
        let adapter = try story("audio_story")
        var deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        XCTAssertNotNil(deck.cards.first?.audioSentenceFile)

        let directory = PublishedStoryFixture.tempDirectory()
        let cache = PublishedStoryMediaCache(
            resolver: PublishedStoryMediaResolver(backendURL: "http://127.0.0.1:9", bucket: "audio-stories"),
            directory: directory,
            fetch: { _ in throw PublishedStoryMediaError.downloadFailed }
        )
        let catalog = StoryCardMediaCatalog()
        let prepared = try await PublishedStoryFlashcardPreparer(story: adapter, mediaCache: cache, catalog: catalog)
            .prepare(deck: deck) { _ in }
        XCTAssertTrue(prepared.cards.allSatisfy { $0.audioSentenceFile == nil && $0.audioWordFile == nil && $0.mediaFile == nil })
        deck = prepared
        XCTAssertEqual(deck.cards.count, 3)
    }

    func testBundledDecksDecodeWithoutASourceReference() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("LearnCI/Resources/Data/spanish_card_deck/spanish_top_10.json")
        let deck = try JSONDecoder().decode(CardDeck.self, from: Data(contentsOf: url))
        XCTAssertFalse(deck.cards.isEmpty)
        XCTAssertTrue(deck.cards.allSatisfy { $0.sourceReference == nil })
        XCTAssertNil(deck.nativeLanguage)
        XCTAssertFalse(deck.isStoryDeck)
    }
}
