import SwiftData
import XCTest
@testable import LearnCI

private final class FakeStoryBackend: PublishedStoryBackend {
    var rows: [PublishedStorySummaryDTO] = []
    var packages: [UUID: PublishedStoryPackageDTO] = [:]
    var offline = false
    var packageFetches = 0

    private func check() throws {
        if offline { throw URLError(.notConnectedToInternet) }
    }

    func fetchSummaries(userID: UUID) async throws -> [PublishedStorySummaryDTO] {
        try check()
        return rows
    }

    func fetchRevision(id: UUID, userID: UUID) async throws -> PublishedStoryRevisionDTO? {
        try check()
        return packages[id].map { PublishedStoryRevisionDTO(id: id, updated_at: $0.updatedAt) }
    }

    func fetchPackage(id: UUID, userID: UUID) async throws -> PublishedStoryPackageDTO? {
        try check()
        packageFetches += 1
        return packages[id]
    }
}

final class PublishedStoryLibraryTests: XCTestCase {
    private let user = UUID()
    private var backend: FakeStoryBackend!
    private var container: ModelContainer!
    private var directory: URL!
    private var logs: [String] = []
    private var library: PublishedStoryLibrary!

    private var context: ModelContext { container.mainContext }
    private var cache: PublishedStoryPackageCache { PublishedStoryPackageCache(directory: directory) }

    override func setUp() async throws {
        backend = FakeStoryBackend()
        directory = PublishedStoryFixture.tempDirectory()
        logs = []
        container = try ModelContainer(for: PublishedStorySummary.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        library = PublishedStoryLibrary(backend: backend, packageCache: cache,
                                        mediaCache: PublishedStoryMediaCache(directory: directory.appendingPathComponent("media")),
                                        log: { [unowned self] in logs.append($0) })
    }

    override func tearDown() async throws {
        cache.clear()
    }

    private func row(_ id: UUID = UUID(), owner: UUID? = nil, isPublic: Bool = true, title: String = "Title") -> PublishedStorySummaryDTO {
        PublishedStorySummaryDTO(id: id, user_id: owner ?? UUID(), pipeline_id: nil, title: title, language: "es",
                                 native_language: "en", level: 2, remote_cover_path: nil, is_public: isPublic,
                                 created_at: "2026-12-30T10:00:00.123456+00:00", updated_at: "2026-12-30T10:00:00+00:00",
                                 story_type: "story_book")
    }

    private func stored() throws -> [PublishedStorySummary] {
        try context.fetch(FetchDescriptor<PublishedStorySummary>())
    }

    private func store(_ id: UUID, _ data: Data?, at stamp: String = "t1") {
        backend.packages[id] = PublishedStoryPackageDTO(id: id, updatedAt: stamp, package: data)
    }

    private func openError(_ id: UUID) async -> PublishedStoryError? {
        do {
            _ = try await library.open(id: id, userID: user.uuidString, context: context)
            return nil
        } catch {
            return error as? PublishedStoryError
        }
    }

    // MARK: Sync

    func testSummaryQuerySelectsOnlySummaryColumns() {
        let columns = PublishedStorySummaryDTO.columns.split(separator: ",").map(String.init)
        XCTAssertEqual(columns, ["id", "user_id", "pipeline_id", "title", "language", "native_language", "level",
                                 "remote_cover_path", "is_public", "created_at", "updated_at",
                                 "story_type:published_package_json->metadata->>story_type"])
    }

    func testLevelLabels() {
        XCTAssertEqual((0...6).map(PublishedStoryFormat.level), ["L0", "A1", "A2", "B1", "B2", "C1", "C2"])
        XCTAssertNotNil(PublishedStoryFormat.date("2026-12-30T10:00:00.123456+00:00"))
    }

    func testSyncKeepsVisibleRowsAndPrunesStaleOnes() async throws {
        let shared = row(), mine = row(owner: user, isPublic: false), hidden = row(isPublic: false)
        backend.rows = [shared, mine, hidden]
        await library.sync(context: context, userID: user.uuidString)
        XCTAssertEqual(Set(try stored().map(\.id)), [shared.id, mine.id])
        XCTAssertEqual(try stored().first?.storyType, .storyBook)

        store(mine.id, try PublishedStoryFixture.data("story_book"))
        _ = try await library.open(id: mine.id, userID: user.uuidString, context: context)
        backend.rows = [row(shared.id, owner: shared.user_id, title: "Renamed")]
        await library.sync(context: context, userID: user.uuidString)
        XCTAssertEqual(try stored().map(\.title), ["Renamed"])
        XCTAssertNil(cache.entry(for: mine.id))

        backend.rows = []
        await library.sync(context: context, userID: user.uuidString)
        XCTAssertTrue(try stored().isEmpty)
        XCTAssertTrue(library.hasSynced)
    }

    func testFailedSyncIsIsolatedAndKeepsCache() async throws {
        backend.rows = [row()]
        await library.sync(context: context, userID: user.uuidString)

        let auth = AuthManager()
        let sync = SyncManager(authManager: auth, storyLibrary: library)
        auth.state = .authenticated(userID: user.uuidString, email: nil, fullName: nil, avatarURL: nil)
        backend.offline = true
        await sync.syncPublishedStories(modelContext: context)

        XCTAssertTrue(library.syncFailed)
        XCTAssertFalse(library.isSyncing)
        XCTAssertNil(sync.errorMessage)
        XCTAssertEqual(try stored().count, 1)
    }

    // MARK: Opening

    func testCachedPackageIsReusedUntilUpdatedAtChanges() async throws {
        let id = UUID()
        store(id, try PublishedStoryFixture.data("story_book"))
        _ = try await library.open(id: id, userID: user.uuidString, context: context)
        _ = try await library.open(id: id, userID: user.uuidString, context: context)
        XCTAssertEqual(backend.packageFetches, 1)

        store(id, try PublishedStoryFixture.data("comic_book"), at: "t2")
        let updated = try await library.open(id: id, userID: user.uuidString, context: context)
        XCTAssertEqual(updated.metadata.storyType, .comicBook)
        XCTAssertEqual(backend.packageFetches, 2)

        backend.offline = true
        let offline = try await library.open(id: id, userID: user.uuidString, context: context)
        XCTAssertEqual(offline.metadata.storyType, .comicBook)
    }

    func testOpenFailures() async throws {
        let id = UUID()
        backend.offline = true
        var error = await openError(id)
        XCTAssertEqual(error, .network)
        backend.offline = false

        store(id, nil)
        error = await openError(id)
        XCTAssertEqual(error, .missingPackage)

        store(id, Data(#"{"published_format_version": 3}"#.utf8))
        error = await openError(id)
        XCTAssertEqual(error, .unsupportedVersion(3))

        store(id, try PublishedStoryFixture.json { object in
            var metadata = object["metadata"] as! [String: Any]
            metadata["story_type"] = "private-content"
            object["metadata"] = metadata
        })
        error = await openError(id)
        XCTAssertEqual(error?.kind, "invalid_package")
        XCTAssertNil(cache.entry(for: id))
        XCTAssertTrue(logs.last?.contains(id.uuidString.lowercased()) ?? false)
        XCTAssertFalse(logs.joined().contains("private-content"))
    }

    func testStoryUnpublishedAfterSyncIsRemoved() async throws {
        let entry = row()
        backend.rows = [entry]
        await library.sync(context: context, userID: user.uuidString)
        let error = await openError(entry.id)
        XCTAssertEqual(error, .unavailable)
        XCTAssertTrue(try stored().isEmpty)
    }

    func testPackageRowDecoding() throws {
        let id = UUID()
        let json = #"[{"id":"\#(id.uuidString)","updated_at":"t","published_package_json":{"published_format_version":1}}]"#
        let decoded = try XCTUnwrap(PublishedStoryPackageDTO.decodeFirst(from: Data(json.utf8)))
        XCTAssertEqual(decoded.id, id)
        XCTAssertNotNil(decoded.package)
        XCTAssertNil(try PublishedStoryPackageDTO.decodeFirst(from: Data("[]".utf8)))
        let empty = #"[{"id":"\#(id.uuidString)","published_package_json":null}]"#
        XCTAssertNil(try PublishedStoryPackageDTO.decodeFirst(from: Data(empty.utf8))?.package)
    }

    // MARK: Media cache

    func testAudioIsCachedByContentHash() async throws {
        let audio = Data("audio".utf8)
        var fetches = 0
        let media = PublishedStoryMediaCache(resolver: .init(backendURL: "http://localhost", bucket: "audio-stories"),
                                             directory: directory) { _ in fetches += 1; return audio }
        func asset(_ path: String, hash: String = PublishedStoryStorage.sha256(audio)) -> PublishedStoryV1.AudioAsset {
            .init(id: path, storagePath: path, contentHash: "sha256:" + hash, durationMs: 1,
                  mediaType: nil, byteSize: nil, provider: nil, model: nil)
        }
        let first = try await media.audioURL(for: asset("audio-stories/a.mp3"))
        let second = try await media.audioURL(for: asset("audio-stories/b.mp3"))
        XCTAssertEqual(first, second)
        XCTAssertEqual(fetches, 1)

        do {
            _ = try await media.audioURL(for: asset("audio-stories/c.mp3", hash: String(repeating: "0", count: 64)))
            XCTFail("Expected a hash mismatch")
        } catch {
            XCTAssertEqual(error as? PublishedStoryMediaError, .hashMismatch)
        }
        let image = await media.image(for: URL(string: "http://localhost/broken.png")!)
        XCTAssertNil(image)
    }
}
