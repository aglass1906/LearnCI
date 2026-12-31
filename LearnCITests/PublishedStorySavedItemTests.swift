import SwiftData
import XCTest
@testable import LearnCI

@MainActor
final class PublishedStorySavedItemTests: XCTestCase {
    private let rowID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let userID = "11111111-2222-3333-4444-555555555555"
    private var container: ModelContainer!
    private var context: ModelContext!
    private var manager: SavedStudyWordManager!

    override func setUpWithError() throws {
        container = try ModelContainer(
            for: SavedStudyWord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        context = ModelContext(container)
        manager = SavedStudyWordManager(authManager: AuthManager())
    }

    private func story(_ package: PublishedStoryV1.Package? = nil) throws -> PublishedStoryAdapter {
        PublishedStoryAdapter(rowID: rowID, package: try package ?? PublishedStoryFixture.package())
    }

    private func match(_ lemma: String, occurrence index: Int = 0, in story: PublishedStoryAdapter) throws -> PublishedStoryAdapter.WordMatch {
        let entries = story.vocabulary.filter { $0.lemma == lemma }
        let entry = try XCTUnwrap(entries.first, lemma)
        let occurrence = entry.occurrences[index]
        return try XCTUnwrap(story.word(forToken: occurrence.tokenID, inUnit: occurrence.textUnitID))
    }

    private func saved() throws -> [SavedStudyWord] {
        try context.fetch(FetchDescriptor<SavedStudyWord>())
    }

    // MARK: Lookup

    func testOnlyWordsWithPublishedEntriesAreTappable() throws {
        let adapter = try story()
        var tappable = 0
        var plain = 0
        for page in adapter.pages {
            for unit in page.units {
                let words = adapter.words(inUnit: unit.id)
                for token in unit.tokens {
                    if words[token.id] != nil { tappable += 1 } else { plain += 1 }
                }
            }
        }
        XCTAssertGreaterThan(tappable, 0)
        XCTAssertGreaterThan(plain, 0)
        for entry in adapter.vocabulary {
            for occurrence in entry.occurrences {
                XCTAssertEqual(adapter.word(forToken: occurrence.tokenID, inUnit: occurrence.textUnitID)?.entry.lemma.isEmpty, false)
            }
        }
    }

    // MARK: Saving

    func testWordCaptureStoresSnapshotAndSourceReference() throws {
        let adapter = try story()
        let word = try match("mercado", in: adapter)
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: word, userID: userID))

        XCTAssertEqual(capture.word, "mercado")
        XCTAssertEqual(capture.lemma, "mercado")
        XCTAssertEqual(capture.translation, word.entry.translation)
        XCTAssertEqual(capture.sourceType, .story)
        XCTAssertEqual(capture.sourceId, rowID.uuidString.lowercased())
        XCTAssertEqual(capture.sourceTitle, adapter.metadata.title)
        XCTAssertEqual(capture.sentenceTarget?.isEmpty, false)

        let reference = try XCTUnwrap(capture.sourceReference)
        XCTAssertEqual(reference.textUnitID, word.occurrence.textUnitID)
        XCTAssertEqual(reference.tokenID, word.occurrence.tokenID)
        XCTAssertEqual(reference.vocabularyID, word.entry.id)
        XCTAssertEqual(reference.contentHash, adapter.unit(word.occurrence.textUnitID)?.contentHash)
        XCTAssertEqual(reference.publishedStoryID, rowID.uuidString.lowercased())
        XCTAssertEqual(reference.storyID, adapter.package.storyID)
    }

    func testSavingTheSameLemmaAgainKeepsTheEarlierContext() throws {
        let adapter = try story()
        let entry = try XCTUnwrap(adapter.vocabulary.first { $0.lemma == "mercado" && $0.occurrences.count > 1 })
        let first = try XCTUnwrap(adapter.word(forToken: entry.occurrences[0].tokenID, inUnit: entry.occurrences[0].textUnitID))
        let second = try XCTUnwrap(adapter.word(forToken: entry.occurrences[1].tokenID, inUnit: entry.occurrences[1].textUnitID))
        let firstCapture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: first, userID: userID))
        var secondCapture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: second, userID: userID))
        secondCapture.sourceReference?.textUnitID = "tu_elsewhere"

        manager.save(capture: firstCapture, in: context, enrich: false)
        manager.save(capture: secondCapture, in: context, enrich: false)

        let items = try saved()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].sentenceTarget, firstCapture.sentenceTarget)
        XCTAssertEqual(items[0].sourceReference?.textUnitID, firstCapture.sourceReference?.textUnitID)
    }

    func testSameLemmaFromAnotherStoryIsASeparateItem() throws {
        let adapter = try story()
        let other = PublishedStoryAdapter(rowID: UUID(), package: adapter.package)
        let word = try match("mercado", in: adapter)
        let otherWord = try match("mercado", in: other)
        manager.save(capture: try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: word, userID: userID)), in: context, enrich: false)
        manager.save(capture: try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: other, match: otherWord, userID: userID)), in: context, enrich: false)
        XCTAssertEqual(try saved().count, 2)
    }

    func testToggleSaveAddsAndRemovesAStoryWord() throws {
        let adapter = try story()
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: try match("fruta", in: adapter), userID: userID))
        XCTAssertFalse(manager.isSaved(capture: capture, in: context))
        XCTAssertTrue(manager.toggleSave(capture: capture, in: context, enrich: false))
        XCTAssertTrue(manager.isSaved(capture: capture, in: context))
        XCTAssertFalse(manager.toggleSave(capture: capture, in: context, enrich: false))
        XCTAssertTrue(try saved().isEmpty)
    }

    func testSavingNeverCallsAIEnrichment() async throws {
        var package = try PublishedStoryFixture.package()
        for index in package.learningManifest.vocabulary.indices {
            package.learningManifest.vocabulary[index].translation = nil
            package.learningManifest.vocabulary[index].partOfSpeech = nil
        }
        let adapter = try story(package)
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: try match("mercado", in: adapter), userID: userID))
        XCTAssertNil(capture.translation)
        let item = try XCTUnwrap(manager.save(capture: capture, in: context, enrich: false))
        for _ in 0..<5 { await Task.yield() }
        XCTAssertNil(item.translation)
        XCTAssertNil(item.partOfSpeech)
    }

    func testSentenceCaptureIsKeyedByUnitSoLongTextIsSafe() throws {
        var package = try PublishedStoryFixture.package()
        let index = try XCTUnwrap(package.textUnits.firstIndex { $0.byLanguage["es"] != nil })
        var entry = try XCTUnwrap(package.textUnits[index].byLanguage["es"])
        entry.text = String(repeating: "Elena camina despacio por el mercado. ", count: 200)
        package.textUnits[index].byLanguage["es"] = entry
        let adapter = try story(package)
        let unit = try XCTUnwrap(adapter.unit(package.textUnits[index].id))

        let capture = PublishedStoryStudyItems.sentenceCapture(story: adapter, unit: unit, userID: userID)
        XCTAssertEqual(capture.normalizedKey, "sentence:\(unit.id)")
        manager.save(capture: capture, in: context, enrich: false)
        manager.save(capture: capture, in: context, enrich: false)

        let items = try saved()
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(items[0].isStorySentence)
        XCTAssertEqual(items[0].word, unit.text.trimmingCharacters(in: .whitespacesAndNewlines))
        XCTAssertEqual(items[0].normalizedWord, "sentence:\(unit.id)")
        XCTAssertNil(items[0].sentenceTarget)
    }

    func testSourceReferenceSurvivesAFreshFetch() throws {
        let adapter = try story()
        let item = try savedWord(in: adapter)
        let expected = item.sourceReference
        try context.save()
        let fresh = ModelContext(container)
        let fetched = try XCTUnwrap(fresh.fetch(FetchDescriptor<SavedStudyWord>()).first)
        XCTAssertEqual(fetched.sourceReference, expected)
        XCTAssertNotNil(fetched.sourceReference)
    }

    func testSentenceWithoutTranslationStillSaves() throws {
        var package = try PublishedStoryFixture.package()
        let index = try XCTUnwrap(package.textUnits.firstIndex { $0.byLanguage["es"] != nil })
        package.textUnits[index].byLanguage["en"] = nil
        let adapter = try story(package)
        let unit = try XCTUnwrap(adapter.unit(package.textUnits[index].id))
        let capture = PublishedStoryStudyItems.sentenceCapture(story: adapter, unit: unit, userID: userID)
        XCTAssertNil(capture.translation)
        XCTAssertNotNil(manager.save(capture: capture, in: context, enrich: false))
    }

    func testStoryFlashcardSavesWhatTheReaderSaves() throws {
        let adapter = try story()
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: adapter, scope: .wholeStory)
        let card = try XCTUnwrap(deck.cards.first { $0.wordTarget == "mercado" })
        let fromCard = try XCTUnwrap(PublishedStoryStudyItems.capture(card: card, deck: deck, sourceTitle: adapter.metadata.title, userID: userID))
        let reference = try XCTUnwrap(card.sourceReference)
        let fromReader = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(
            story: adapter,
            match: try XCTUnwrap(adapter.word(forToken: try XCTUnwrap(reference.tokenID), inUnit: reference.textUnitID)),
            userID: userID
        ))

        XCTAssertEqual(fromCard.normalizedKey, fromReader.normalizedKey)
        XCTAssertEqual(fromCard.sourceId, fromReader.sourceId)
        XCTAssertEqual(fromCard.sourceReference, fromReader.sourceReference)
        manager.save(capture: fromCard, in: context, enrich: false)
        XCTAssertTrue(manager.isSaved(capture: fromReader, in: context))
    }

    // MARK: Sync

    func testSyncPayloadRoundTripsTheSourceReference() throws {
        let adapter = try story()
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: try match("casa", in: adapter), userID: userID))
        let item = try XCTUnwrap(manager.save(capture: capture, in: context, enrich: false))

        let dto = SavedStudyWordDTO(word: item)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let json = try encoder.encode(dto)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        let reference = try XCTUnwrap(object["source_reference"] as? [String: Any])
        XCTAssertEqual(reference["text_unit_id"] as? String, capture.sourceReference?.textUnitID)
        XCTAssertEqual(reference["content_hash"] as? String, capture.sourceReference?.contentHash)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(SavedStudyWordDTO.self, from: json)
        XCTAssertEqual(decoded.source_reference, capture.sourceReference)
        let restored = SavedStudyWord(id: decoded.id, capture: decoded.capture(userID: userID), createdAt: decoded.created_at)
        XCTAssertEqual(restored.sourceReference, item.sourceReference)
        XCTAssertEqual(restored.normalizedWord, item.normalizedWord)
        XCTAssertFalse(restored.isStorySentence)
    }

    func testRowsWithoutASourceReferenceStillDecode() throws {
        let json = """
        {"id":"\(UUID().uuidString)","user_id":"\(userID)","word":"hola","normalized_word":"hola","language_code":"es",
         "source_type":"story","source_id":"legacy","source_title":"Legacy","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let dto = try decoder.decode(SavedStudyWordDTO.self, from: Data(json.utf8))
        XCTAssertNil(dto.source_reference)
        let item = SavedStudyWord(id: dto.id, capture: dto.capture(userID: userID), createdAt: dto.created_at)
        XCTAssertNil(item.sourceReference)
        XCTAssertFalse(item.isStorySentence)
        XCTAssertEqual(item.normalizedWord, "hola")
    }

    func testSentenceRowsKeepTheirSentenceKindAfterSync() throws {
        let adapter = try story()
        let unit = try XCTUnwrap(adapter.pages.first?.units.first)
        let item = try XCTUnwrap(manager.save(
            capture: PublishedStoryStudyItems.sentenceCapture(story: adapter, unit: unit, userID: userID),
            in: context, enrich: false
        ))
        let restored = SavedStudyWord(id: item.id, capture: SavedStudyWordDTO(word: item).capture(userID: userID))
        XCTAssertTrue(restored.isStorySentence)
        XCTAssertEqual(restored.normalizedWord, item.normalizedWord)
    }

    // MARK: Revisions

    private func savedWord(in adapter: PublishedStoryAdapter) throws -> SavedStudyWord {
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: try match("mercado", in: adapter), userID: userID))
        return try XCTUnwrap(manager.save(capture: capture, in: context, enrich: false))
    }

    func testUnchangedUnitIsCurrent() throws {
        let adapter = try story()
        let item = try savedWord(in: adapter)
        XCTAssertEqual(PublishedStoryStudyItems.status(of: try XCTUnwrap(item.sourceReference), isSentence: false, in: adapter), .current)
    }

    func testMovedUnitStaysCurrentAndTheReferenceFollowsIt() throws {
        let adapter = try story()
        let item = try savedWord(in: adapter)
        let reference = try XCTUnwrap(item.sourceReference)

        var package = adapter.package
        let index = try XCTUnwrap(package.textUnits.firstIndex { $0.id == reference.textUnitID })
        package.textUnits[index].sceneID = "sc_moved"
        package.contentRevision += 1
        let moved = PublishedStoryAdapter(rowID: rowID, package: package)

        XCTAssertEqual(PublishedStoryStudyItems.status(of: reference, isSentence: false, in: moved), .current)
        let unit = try XCTUnwrap(PublishedStoryStudyItems.unit(for: reference, in: moved))
        XCTAssertTrue(item.relocate(to: unit, in: moved))
        XCTAssertEqual(item.sourceReference?.sceneID, "sc_moved")
        XCTAssertEqual(item.sourceReference?.contentRevision, package.contentRevision)
        XCTAssertEqual(item.sourceReference?.textUnitID, reference.textUnitID)
        XCTAssertFalse(item.relocate(to: unit, in: moved))
    }

    func testEditedUnitIsMarkedUpdatedAndKeepsTheSnapshotUntilAccepted() throws {
        let adapter = try story()
        let item = try savedWord(in: adapter)
        let reference = try XCTUnwrap(item.sourceReference)
        let snapshot = item.sentenceTarget

        var package = adapter.package
        let index = try XCTUnwrap(package.textUnits.firstIndex { $0.id == reference.textUnitID })
        var entry = try XCTUnwrap(package.textUnits[index].byLanguage["es"])
        entry.text = "Elena visita el mercado grande."
        package.textUnits[index].byLanguage["es"] = entry
        package.textUnits[index].contentHash = "sha256:edited"
        let edited = PublishedStoryAdapter(rowID: rowID, package: package)

        guard case .updated(let revision) = PublishedStoryStudyItems.status(of: reference, isSentence: false, in: edited) else {
            return XCTFail("Expected an updated status")
        }
        XCTAssertEqual(revision.contentHash, "sha256:edited")
        XCTAssertEqual(item.sentenceTarget, snapshot)
        XCTAssertEqual(item.sourceReference?.contentHash, reference.contentHash)

        item.accept(revision)
        XCTAssertEqual(item.sentenceTarget, revision.target)
        XCTAssertEqual(item.sourceReference?.contentHash, "sha256:edited")
        XCTAssertEqual(item.word, "mercado")
        XCTAssertEqual(PublishedStoryStudyItems.status(of: try XCTUnwrap(item.sourceReference), isSentence: false, in: edited), .current)
    }

    func testAcceptingASentenceUpdatesItsTextAndTranslation() throws {
        let adapter = try story()
        let unit = try XCTUnwrap(adapter.pages.first?.units.first)
        let item = try XCTUnwrap(manager.save(
            capture: PublishedStoryStudyItems.sentenceCapture(story: adapter, unit: unit, userID: userID),
            in: context, enrich: false
        ))
        let reference = try XCTUnwrap(item.sourceReference)

        var package = adapter.package
        let index = try XCTUnwrap(package.textUnits.firstIndex { $0.id == unit.id })
        var spanish = try XCTUnwrap(package.textUnits[index].byLanguage["es"])
        var english = try XCTUnwrap(package.textUnits[index].byLanguage["en"])
        spanish.text = "Una frase nueva."
        english.text = "A new sentence."
        package.textUnits[index].byLanguage["es"] = spanish
        package.textUnits[index].byLanguage["en"] = english
        package.textUnits[index].contentHash = "sha256:new"
        let edited = PublishedStoryAdapter(rowID: rowID, package: package)

        guard case .updated(let revision) = PublishedStoryStudyItems.status(of: reference, isSentence: true, in: edited) else {
            return XCTFail("Expected an updated status")
        }
        item.accept(revision)
        XCTAssertEqual(item.word, "Una frase nueva.")
        XCTAssertEqual(item.translation, "A new sentence.")
        XCTAssertEqual(item.normalizedWord, "sentence:\(unit.id)")
    }

    func testRemovedUnitIsUnavailableAndKeepsItsSnapshot() throws {
        let adapter = try story()
        let item = try savedWord(in: adapter)
        let reference = try XCTUnwrap(item.sourceReference)

        var package = adapter.package
        package.textUnits.removeAll { $0.id == reference.textUnitID }
        let trimmed = PublishedStoryAdapter(rowID: rowID, package: package)

        XCTAssertEqual(PublishedStoryStudyItems.status(of: reference, isSentence: false, in: trimmed), .unavailable)
        XCTAssertNil(PublishedStoryStudyItems.clipPlan(for: reference, isSentence: false, in: trimmed))
        XCTAssertEqual(item.word, "mercado")
        XCTAssertNotNil(item.translation)
        XCTAssertNotNil(item.sentenceTarget)
    }

    func testAReferenceNeverResolvesToAnotherStoryRowOrLanguage() throws {
        let adapter = try story()
        let item = try savedWord(in: adapter)
        var reference = try XCTUnwrap(item.sourceReference)

        reference.storyID = "another-story"
        XCTAssertEqual(PublishedStoryStudyItems.status(of: reference, isSentence: false, in: adapter), .unavailable)

        var otherRow = try XCTUnwrap(item.sourceReference)
        otherRow.publishedStoryID = UUID().uuidString.lowercased()
        XCTAssertEqual(PublishedStoryStudyItems.status(of: otherRow, isSentence: false, in: adapter), .unavailable)

        var otherLanguage = try XCTUnwrap(item.sourceReference)
        otherLanguage.languageCode = "fr"
        XCTAssertEqual(PublishedStoryStudyItems.status(of: otherLanguage, isSentence: false, in: adapter), .unavailable)
    }

    // MARK: Source audio

    func testClipIsResolvedFromTheCurrentPackageBySpokenUnitID() throws {
        let adapter = try story()
        let word = try match("mercado", in: adapter)
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: word, userID: userID))
        var reference = try XCTUnwrap(capture.sourceReference)
        guard let spokenID = reference.spokenUnitID else { return }

        let plan = try XCTUnwrap(PublishedStoryStudyItems.clipPlan(for: reference, isSentence: false, in: adapter))
        XCTAssertEqual(plan.clip.id, spokenID)
        XCTAssertEqual(plan.asset.id, plan.clip.audioAssetID)

        reference.spokenUnitID = "su_missing"
        let fallback = try XCTUnwrap(PublishedStoryStudyItems.clipPlan(for: reference, isSentence: false, in: adapter))
        XCTAssertEqual(fallback.clip.id, spokenID, "A missing clip ID falls back to the clip of the same unit only")
    }

    func testStoryWithoutAudioHasNoClip() throws {
        var package = try PublishedStoryFixture.package()
        package.audioManifest.spokenUnits = []
        let adapter = try story(package)
        let capture = try XCTUnwrap(PublishedStoryStudyItems.wordCapture(story: adapter, match: try match("mercado", in: adapter), userID: userID))
        XCTAssertNil(capture.sourceReference?.spokenUnitID)
        XCTAssertNil(PublishedStoryStudyItems.clipPlan(for: try XCTUnwrap(capture.sourceReference), isSentence: false, in: adapter))
    }
}
