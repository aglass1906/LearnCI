import XCTest
@testable import LearnCI

enum PublishedStoryFixture {
    static let names = ["story_book", "audio_story", "interactive_story", "comic_book", "picture_book", "dialogue_story"]

    /// Fixtures are read from the source tree so `sync-contracts.sh` output is used directly.
    static func data(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Contracts/fixtures/\(name)_v1_golden.json")
        return try Data(contentsOf: url)
    }

    static func package(_ name: String = "story_book") throws -> PublishedStoryV1.Package {
        try PublishedStoryValidator.decode(data(name))
    }

    static func json(_ name: String = "story_book", _ edit: (inout [String: Any]) -> Void) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data(name)) as? [String: Any])
        edit(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    static func adapt(_ package: PublishedStoryV1.Package) -> PublishedStoryAdapter {
        PublishedStoryAdapter(rowID: UUID(), package: package)
    }

    static func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PublishedStoryTests-\(UUID().uuidString)", isDirectory: true)
    }
}

final class PublishedStoryContractTests: XCTestCase {
    typealias V1 = PublishedStoryV1

    private func failure(_ data: Data?) -> PublishedStoryError? {
        do {
            _ = try PublishedStoryValidator.decode(data)
            return nil
        } catch {
            return error as? PublishedStoryError
        }
    }

    // MARK: Contract

    func testAllSixFixturesDecodeValidateAndRoundTrip() throws {
        var types = Set<V1.StoryType>()
        for name in PublishedStoryFixture.names {
            let package = try PublishedStoryFixture.package(name)
            XCTAssertEqual(package.metadata.storyType.rawValue, name)
            types.insert(package.metadata.storyType)
            let encoded = try JSONEncoder().encode(package)
            XCTAssertEqual(try PublishedStoryValidator.decode(encoded), package, name)

            let story = PublishedStoryFixture.adapt(package)
            XCTAssertEqual(story.pages.map(\.kind), [.prologue, .chapterIntro, .scene, .scene, .chapterIntro, .scene, .scene, .epilogue], name)
            XCTAssertEqual(story.hasAudio, name == "audio_story", name)
            XCTAssertTrue(story.hasTranslations, name)
        }
        XCTAssertEqual(types, Set(V1.StoryType.allCases))
    }

    func testUnsupportedVersionIsReportedBeforeOtherErrors() throws {
        let data = Data(#"{"published_format_version": 2, "chapters": "future shape"}"#.utf8)
        XCTAssertEqual(failure(data), .unsupportedVersion(2))
    }

    func testMissingAndMalformedPackages() throws {
        XCTAssertEqual(failure(nil), .missingPackage)
        XCTAssertEqual(failure(Data("[]".utf8)), .invalidPackage("published_format_version"))
        let missing = try PublishedStoryFixture.json { $0["chapters"] = nil }
        XCTAssertEqual(failure(missing), .invalidPackage("missing chapters"))
    }

    func testBrokenReferencesAreRejectedWithoutLeakingContent() throws {
        var package = try PublishedStoryFixture.package()
        package.textUnits[0].sceneID = "secret-content"
        XCTAssertThrowsError(try PublishedStoryValidator.validate(package)) { error in
            let failure = error as? PublishedStoryError
            XCTAssertEqual(failure, .invalidPackage("text unit scene"))
            XCTAssertFalse(failure?.logDetail.contains("secret-content") ?? true)
        }

        var duplicate = try PublishedStoryFixture.package()
        duplicate.textUnits.append(duplicate.textUnits[0])
        XCTAssertThrowsError(try PublishedStoryValidator.validate(duplicate))

        var badToken = try PublishedStoryFixture.package()
        badToken.textUnits[0].byLanguage["es"]?.tokens?[0].characterEnd = 9999
        XCTAssertThrowsError(try PublishedStoryValidator.validate(badToken))
    }

    func testUnknownFieldsAndCapabilitiesAreIgnored() throws {
        let data = try PublishedStoryFixture.json { object in
            object["future_field"] = ["x": 1]
            var metadata = object["metadata"] as! [String: Any]
            metadata["future_metadata"] = true
            object["metadata"] = metadata
            var learning = object["learning_manifest"] as! [String: Any]
            var capabilities = learning["capabilities"] as! [String: Any]
            capabilities["story"] = ["reading", "holographic_mode"]
            learning["capabilities"] = capabilities
            object["learning_manifest"] = learning
        }
        XCTAssertNil(failure(data))
    }

    // MARK: Unicode

    func testCodePointRanges() {
        // "e" + combining acute is two code points; the emoji is one code point and two UTF-16 units.
        let text = "😀 cafe\u{301} olé"
        XCTAssertEqual(CodePointRange.substring(of: text, start: 0, end: 1), "😀")
        XCTAssertEqual(CodePointRange.substring(of: text, start: 2, end: 7), "cafe\u{301}")
        XCTAssertEqual(CodePointRange.substring(of: text, start: 8, end: 11), "olé")
        XCTAssertNil(CodePointRange.range(in: text, start: 8, end: 12))
        XCTAssertNil(CodePointRange.range(in: text, start: -1, end: 2))
        XCTAssertNil(CodePointRange.range(in: text, start: 3, end: 3))
    }

    func testAdapterResolvesTokenRangeAfterAstralCharacter() throws {
        var package = try PublishedStoryFixture.package()
        let unitID = package.textUnits[0].id
        package.textUnits[0].byLanguage["es"] = V1.LocalizedTextEntry(
            text: "😀 hola", tokens: [V1.Token(id: "t", text: "hola", characterStart: 2, characterEnd: 6)], quotedSpeech: nil)
        let story = PublishedStoryFixture.adapt(package)
        let range = try XCTUnwrap(story.range(ofToken: "t", inUnit: unitID))
        XCTAssertEqual(story.unit(unitID).map { String($0.text[range]) }, "hola")
    }

    // MARK: Adapter

    func testParagraphsAndSpeakers() throws {
        let book = PublishedStoryFixture.adapt(try PublishedStoryFixture.package())
        let scene = try XCTUnwrap(book.pages.first { $0.kind == .scene })
        XCTAssertEqual(scene.units.count, 2)
        XCTAssertEqual(scene.paragraphs.count, 1)

        var package = try PublishedStoryFixture.package("audio_story")
        package.characters[0].portrait = V1.ImageRef(url: nil, storagePath: "audio-stories/p.png", alt: nil)
        let story = PublishedStoryFixture.adapt(package)
        let dialogue = try XCTUnwrap(story.pages.first { $0.kind == .scene })
        XCTAssertEqual(dialogue.paragraphs.count, 2)
        XCTAssertNil(dialogue.paragraphs[0].speaker)
        XCTAssertEqual(dialogue.paragraphs[1].speaker?.name, "Elena")
        XCTAssertEqual(dialogue.paragraphs[1].speaker?.portrait?.storagePath, "audio-stories/p.png")
    }

    func testReadingMatterFollowsSpineOrder() throws {
        var package = try PublishedStoryFixture.package()
        func addMatter(_ id: String, type: V1.Chapter.ChapterType, placement: V1.ReadingPage.Placement) {
            package.chapters.append(V1.Chapter(id: "ch_\(id)", sequence: 10, chapterType: type, title: id, introTitles: nil, image: nil,
                scenes: [V1.Scene(id: "sc_\(id)", sequence: 0, sceneType: .readingMatter, title: id, image: nil, replayHook: nil)]))
            var unit = package.textUnits[0]
            unit.id = "tu_\(id)"
            unit.chapterID = "ch_\(id)"
            unit.sceneID = "sc_\(id)"
            unit.kind = .readingMatter
            package.textUnits.append(unit)
            package.layout.readingMatterPages.append(V1.ReadingPage(id: id, placement: placement, kind: .glossary, title: "Title \(id)",
                chapterID: "ch_\(id)", sceneID: "sc_\(id)", textUnitIDs: [unit.id],
                headings: [V1.ReadingHeading(textUnitID: unit.id, heading: "Heading")]))
        }
        addMatter("front", type: .frontMatter, placement: .beforeChapters)
        addMatter("back", type: .backMatter, placement: .afterChapters)
        package.layout.spine.insert(V1.SpineEntry(kind: .readingMatter, chapterID: nil, sceneID: nil, readingPageID: "front"), at: 1)
        package.layout.spine.append(V1.SpineEntry(kind: .readingMatter, chapterID: nil, sceneID: nil, readingPageID: "back"))
        try PublishedStoryValidator.validate(package)

        let story = PublishedStoryFixture.adapt(package)
        XCTAssertEqual(story.pages.first?.kind, .frontMatter)
        XCTAssertEqual(story.pages.first?.title, "Title front")
        XCTAssertEqual(story.pages.first?.paragraphs.first?.heading, "Heading")
        XCTAssertEqual(story.pages.last?.kind, .backMatter)
    }

    func testImageFallbackOrder() throws {
        func ref(_ name: String) -> V1.ImageRef { V1.ImageRef(url: nil, storagePath: "audio-stories/\(name)", alt: nil) }
        var package = try PublishedStoryFixture.package("comic_book")
        package.metadata.coverArtPath = "audio-stories/cover"
        let panel = package.layout.geometry.pages[0].canvases[0].panels[0]
        let chapter = try XCTUnwrap(package.chapters.firstIndex { $0.id == panel.chapterID })
        let scene = try XCTUnwrap(package.chapters[chapter].scenes.firstIndex { $0.id == panel.sceneID })

        func resolved() -> String? { PublishedStoryFixture.adapt(package).image(forScene: panel.sceneID)?.storagePath }
        XCTAssertEqual(resolved(), "audio-stories/cover")
        package.chapters[chapter].image = ref("chapter")
        XCTAssertEqual(resolved(), "audio-stories/chapter")
        package.chapters[chapter].scenes[scene].image = ref("scene")
        XCTAssertEqual(resolved(), "audio-stories/scene")
        package.layout.geometry.pages[0].canvases[0].panels[0].image = ref("panel")
        XCTAssertEqual(resolved(), "audio-stories/panel")
    }

    // MARK: Media paths

    private let resolver = PublishedStoryMediaResolver(backendURL: "http://127.0.0.1:54321", bucket: "audio-stories")

    func testMediaPathsResolveInsideConfiguredBucket() {
        let base = "http://127.0.0.1:54321/storage/v1/object/public/audio-stories/"
        XCTAssertEqual(resolver.url(forPackagePath: "audio-stories/u/s/a.mp3")?.absoluteString, base + "u/s/a.mp3")
        XCTAssertEqual(resolver.url(forObjectKey: "u/s/cover art.jpg")?.absoluteString, base + "u/s/cover%20art.jpg")
        XCTAssertEqual(resolver.url(forSavedSource: base + "u/a.mp3")?.absoluteString, base + "u/a.mp3")
        XCTAssertNil(resolver.url(forSavedSource: "https://example.com/legacy.mp3"))
    }

    func testUnsafeMediaPathsAreRejected() {
        let rejected = [
            "other-bucket/a.mp3", "https://example.com/audio/a.mp3", "audio-stories", "audio-stories/",
            "audio-stories/../secret", "audio-stories/a/../../b", "audio-stories/a/./b", "audio-stories/a//b",
            "audio-stories/%2e%2e/b", "audio-stories/%252e%252e/b", "audio-stories/a%2F..%2Fb",
            "audio-stories/a\\..\\b", "audio-stories/a?x=1", "/audio-stories/a"
        ]
        for path in rejected { XCTAssertNil(resolver.url(forPackagePath: path), path) }
        XCTAssertNil(resolver.url(forObjectKey: "../a"))
        XCTAssertNil(resolver.url(forObjectKey: "https://example.com/a.jpg"))
        XCTAssertNil(resolver.url(forPackagePath: nil))
    }

    // MARK: Backend override

    func testBackendOverrideOnlyWhenAllowed() {
        let args = ["LearnCI", "-supabaseURL", "http://127.0.0.1:54321/", "-supabaseKey", "local", "-supabaseMediaBucket", "media"]
        let local = AppConfig.resolveBackend(arguments: args, allowsOverride: true)
        XCTAssertEqual(local.url, "http://127.0.0.1:54321")
        XCTAssertEqual(local.publicKey, "local")
        XCTAssertEqual(local.mediaBucket, "media")
        XCTAssertEqual(AppConfig.resolveBackend(arguments: args, allowsOverride: false), AppConfig.productionBackend)
        XCTAssertEqual(AppConfig.resolveBackend(arguments: Array(args.prefix(3)), allowsOverride: true), AppConfig.productionBackend)
        XCTAssertEqual(AppConfig.productionBackend.mediaBucket, "audio-stories")
    }
}
