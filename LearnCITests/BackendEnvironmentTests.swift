import Auth
import Supabase
import SwiftData
import XCTest
@testable import LearnCI

final class BackendEnvironmentTests: XCTestCase {
    private let key = "sb_publishable_fixture123"
    private var directory: URL!
    private var suites: [String] = []

    override func setUp() async throws {
        directory = PublishedStoryFixture.tempDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
        suites = []
    }

    // MARK: Helpers

    private func entry(_ id: String, url: String? = nil, key: String? = nil, _ extra: [String: Any] = [:]) -> [String: Any] {
        var entry: [String: Any] = ["id": id, "name": id.uppercased(), "supabase_url": url ?? "https://\(id).example.com",
                                    "publishable_key": key ?? self.key]
        entry.merge(extra) { _, new in new }
        return entry
    }

    private func file(_ entries: [[String: Any]], default defaultID: String? = nil) -> Data {
        var object: [String: Any] = ["environments": entries]
        if let defaultID { object["default_environment"] = defaultID }
        return try! JSONSerialization.data(withJSONObject: object)
    }

    private func jwt(role: String) -> String {
        func encode(_ text: String) -> String {
            Data(text.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        }
        return "\(encode(#"{"alg":"HS256"}"#)).\(encode(#"{"role":"\#(role)","iss":"supabase"}"#)).c2lnbmF0dXJl"
    }

    private func reason(_ entry: [String: Any]) throws -> String? {
        try BackendEnvironmentCatalog.parse(file([entry])).environments[0].unavailableReason
    }

    private func configError(_ data: Data, file: StaticString = #filePath, line: UInt = #line) -> String {
        do {
            _ = try BackendEnvironmentCatalog.parse(data)
            XCTFail("Expected a configuration error", file: file, line: line)
            return ""
        } catch {
            return (error as? BackendConfigurationError)?.message ?? ""
        }
    }

    private func activeID(_ launch: BackendLaunch) -> String? {
        if case .active(let backend, _) = launch { return backend.id }
        return nil
    }

    private func selectionReason(_ launch: BackendLaunch) -> String? {
        if case .needsSelection(let reason, _) = launch { return reason }
        return nil
    }

    private func makeStore() -> BackendSelectionStore {
        let suite = "BackendEnvironmentTests-\(UUID().uuidString)"
        suites.append(suite)
        return BackendSelectionStore(defaults: UserDefaults(suiteName: suite)!)
    }

    private func storage(_ id: String, _ host: String = "127.0.0.1:54321") -> BackendStorage {
        let storage = BackendStorage.environment(id: id, host: host)
        suites.append(storage.defaultsSuiteName!)
        return storage
    }

    private var sample: Data { file([entry("dev"), entry("test"), entry("broken", key: "")], default: "dev") }

    // MARK: Parsing

    func testMissingFileLeavesOnlyProduction() throws {
        let catalog = try BackendEnvironmentCatalog.parse(nil)
        XCTAssertEqual(catalog.environments.map(\.id), ["prod"])
        XCTAssertEqual(catalog.environments[0].backend, AppConfig.productionBackend)
        XCTAssertEqual(activeID(BackendLaunch.resolve(data: nil, arguments: [], savedID: nil)), "prod")
    }

    func testParsesEntriesInOrderWithProductionLast() throws {
        let data = file([
            entry("test", url: "http://127.0.0.1:54321/", ["media_bucket": "media", "web_portal_url": "https://portal.example.com"]),
            entry("dev")
        ], default: "dev")
        let catalog = try BackendEnvironmentCatalog.parse(data)
        XCTAssertEqual(catalog.environments.map(\.id), ["test", "dev", "prod"])
        XCTAssertEqual(catalog.defaultID, "dev")

        let test = try XCTUnwrap(catalog.environments[0].backend)
        XCTAssertEqual(test.name, "TEST")
        XCTAssertEqual(test.url, "http://127.0.0.1:54321")
        XCTAssertEqual(test.host, "127.0.0.1:54321")
        XCTAssertEqual(test.publicKey, key)
        XCTAssertEqual(test.mediaBucket, "media")
        XCTAssertEqual(test.webPortalURL?.absoluteString, "https://portal.example.com")

        let dev = try XCTUnwrap(catalog.environments[1].backend)
        XCTAssertEqual(dev.mediaBucket, "audio-stories")
        XCTAssertNil(dev.webPortalURL)
    }

    func testExampleFileParsesWithUnavailableEntries() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/BackendEnvironments.example.json")
        let catalog = try BackendEnvironmentCatalog.parse(Data(contentsOf: url))
        XCTAssertEqual(catalog.environments.map(\.id), ["dev", "test", "prod"])
        XCTAssertNil(catalog.environments[0].backend)
        XCTAssertNil(catalog.environments[1].backend)
    }

    // MARK: Validation

    func testIncompleteEntriesStayListedAsUnavailable() throws {
        XCTAssertEqual(try reason(["id": "dev"]), "supabase_url is missing.")
        XCTAssertEqual(try reason(["id": "dev", "supabase_url": "https://dev.example.com"]), "publishable_key is missing.")
        for url in ["dev.example.com", "ftp://dev.example.com", "https://", "https://<project>.supabase.co",
                    "https://user:pw@dev.example.com", "https://dev.example.com?x=1", "http://127.0.0.1:99999"] {
            XCTAssertEqual(try reason(entry("dev", url: url)), "supabase_url is not a valid http or https URL.", url)
        }
        XCTAssertNotNil(try reason(entry("dev", ["web_portal_url": "nope"])))
        XCTAssertNotNil(try reason(entry("dev", ["media_bucket": "../x"])))
    }

    func testOnlyPublishableAndAnonKeysAreAccepted() throws {
        XCTAssertNil(try reason(entry("dev", key: key)))
        XCTAssertNil(try reason(entry("dev", key: jwt(role: "anon"))))

        let secret = "sb_secret_fixture456"
        let service = jwt(role: "service_role")
        XCTAssertTrue(try XCTUnwrap(reason(entry("dev", key: secret))).contains("secret key"))
        XCTAssertTrue(try XCTUnwrap(reason(entry("dev", key: service))).contains("service_role"))
        for rejected in [secret, service, jwt(role: "authenticated"), "sb_publishable_", "plain", "a.b.c"] {
            let message = try XCTUnwrap(reason(entry("dev", key: rejected)))
            XCTAssertFalse(message.contains(rejected))
        }
        XCTAssertFalse(String(describing: AppConfig.productionBackend).contains(AppConfig.productionBackend.publicKey))
    }

    func testDuplicateHostsAreUnavailable() throws {
        let catalog = try BackendEnvironmentCatalog.parse(file([
            entry("a", url: "http://127.0.0.1:54321"),
            entry("b", url: "http://127.0.0.1:54421"),
            entry("c", url: "https://same.example.com"),
            entry("d", url: "https://SAME.example.com:443/"),
            entry("e", url: AppConfig.productionBackend.url),
            entry("f", url: AppConfig.productionBackend.url + ":8443")
        ]))
        XCTAssertEqual(catalog.environments.filter { $0.backend != nil }.map(\.id), ["a", "b", "prod"])
        XCTAssertTrue(try XCTUnwrap(catalog.environment(id: "c")?.unavailableReason).contains("d"))
        XCTAssertTrue(try XCTUnwrap(catalog.environment(id: "e")?.unavailableReason).contains("PROD"))
    }

    func testFileProblemsBlockLaunch() {
        XCTAssertEqual(configError(Data("{".utf8)), "The file is not valid JSON.")
        XCTAssertEqual(configError(Data("[]".utf8)), "The file must contain a JSON object.")
        XCTAssertEqual(configError(Data("{}".utf8)), "\"environments\" is missing.")
        XCTAssertEqual(configError(file([entry("dev", ["publishable_key": 12345])])), "\"environments[0].publishable_key\" has the wrong type.")
        XCTAssertTrue(configError(file([entry("dev"), entry("dev", url: "https://other.example.com")])).contains("\"dev\""))
        XCTAssertTrue(configError(file([entry(" ")])).contains("empty"))
        XCTAssertTrue(configError(file([["name": "DEV"]])).contains("missing id"))
        XCTAssertTrue(configError(file([entry("prod")])).contains("reserved"))
        XCTAssertTrue(configError(file([entry("dev")], default: "qa")).contains("\"qa\""))
        XCTAssertEqual(BackendLaunch.resolve(data: Data("{".utf8), arguments: [], savedID: "prod"),
                       .invalidConfiguration("The file is not valid JSON."))
    }

    // MARK: Resolution

    func testPrecedence() {
        func resolve(_ data: Data, _ args: [String] = [], saved: String? = nil) -> String? {
            activeID(BackendLaunch.resolve(data: data, arguments: ["LearnCI"] + args, savedID: saved))
        }
        XCTAssertEqual(resolve(sample, ["-backendEnvironment", "test"], saved: "prod"), "test")
        XCTAssertEqual(resolve(sample, saved: "prod"), "prod")
        XCTAssertEqual(resolve(sample), "dev")
        XCTAssertEqual(resolve(file([entry("dev")])), "prod")
        // The replaced override arguments have no effect.
        XCTAssertEqual(resolve(file([entry("dev")]), ["-supabaseURL", "http://127.0.0.1:1", "-supabaseKey", key]), "prod")
    }

    func testUnknownOrUnavailableSelectionNeverFallsBack() throws {
        XCTAssertTrue(try XCTUnwrap(selectionReason(.resolve(data: sample, arguments: ["-backendEnvironment", "qa"], savedID: "dev"))).contains("qa"))
        XCTAssertNotNil(selectionReason(.resolve(data: sample, arguments: ["-backendEnvironment"], savedID: "dev")))
        XCTAssertNotNil(selectionReason(.resolve(data: sample, arguments: ["-backendEnvironment", "broken"], savedID: nil)))
        XCTAssertTrue(try XCTUnwrap(selectionReason(.resolve(data: sample, arguments: [], savedID: "removed"))).contains("removed"))
        XCTAssertNotNil(selectionReason(.resolve(data: nil, arguments: [], savedID: "dev")))
        XCTAssertTrue(try XCTUnwrap(selectionReason(.resolve(data: sample, arguments: [], savedID: "broken"))).contains("publishable_key"))
        XCTAssertNotNil(selectionReason(.resolve(data: file([entry("dev", key: "")], default: "dev"), arguments: [], savedID: nil)))
    }

    // MARK: Switching

    func testSwitchSavesStopsAudioAndCancelRestores() throws {
        let store = makeStore()
        let manager = BackendEnvironmentManager(launch: .resolve(data: sample, arguments: [], savedID: nil), store: store, arguments: [])
        var stops = 0
        manager.stopAudio = { stops += 1 }
        let (dev, test, broken) = (manager.environments[0], manager.environments[1], manager.environments[2])

        manager.confirmSwitch(to: dev)
        manager.confirmSwitch(to: broken)
        XCTAssertNil(manager.pending)
        XCTAssertEqual(stops, 0)

        manager.confirmSwitch(to: test)
        XCTAssertEqual(manager.pending?.id, "test")
        XCTAssertEqual(manager.active?.id, "dev")
        XCTAssertEqual(store.savedID, "test")
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(activeID(.resolve(data: sample, arguments: [], savedID: store.savedID)), "test")

        manager.cancelSwitch()
        XCTAssertNil(manager.pending)
        XCTAssertNil(store.savedID)
    }

    func testRecoveryFromRemovedEnvironment() {
        let store = makeStore()
        store.savedID = "removed"
        let manager = BackendEnvironmentManager(launch: .resolve(data: nil, arguments: [], savedID: store.savedID), store: store, arguments: [])
        XCTAssertNil(manager.active)
        manager.confirmSwitch(to: manager.environments[0])
        XCTAssertEqual(store.savedID, "prod")
        manager.cancelSwitch()
        XCTAssertEqual(store.savedID, "removed")
    }

    // MARK: Storage isolation

    func testProductionKeepsOriginalLocations() {
        let production = AppConfig.productionBackend.storage
        XCTAssertEqual(production, .production)
        XCTAssertTrue(production.defaults === UserDefaults.standard)
        XCTAssertEqual(production.storyCacheDirectory(), URL.cachesDirectory.appendingPathComponent("PublishedStories", isDirectory: true))
        XCTAssertEqual(production.supportDirectory(), URL.applicationSupportDirectory)
        let schema = Schema([PublishedStorySummary.self])
        XCTAssertEqual(production.modelConfiguration(schema: schema).url, ModelConfiguration(schema: schema, isStoredInMemoryOnly: false).url)
        XCTAssertNil(AuthManager.authOptions(for: production).storageKey)
    }

    func testStorageIsKeyedByIDAndHost() {
        let dev = storage("dev")
        XCTAssertEqual(dev, storage("dev"))
        XCTAssertNotEqual(dev, storage("test"))
        XCTAssertNotEqual(dev, storage("dev", "127.0.0.1:54421"))
        XCTAssertNotEqual(dev, storage("dev", "other.example.com:443"))
        XCTAssertNotEqual(storage("a/b"), storage("a-b"))
        XCTAssertFalse(storage("../x").namespace!.contains("/"))
    }

    func testDefaultsAndQueueAreIsolated() throws {
        let dev = storage("dev-\(UUID().uuidString)"), test = storage("test-\(UUID().uuidString)")
        dev.defaults.set("value", forKey: "podcastLastFullRefresh")
        XCTAssertNil(test.defaults.string(forKey: "podcastLastFullRefresh"))
        XCTAssertEqual(dev.defaults.string(forKey: "podcastLastFullRefresh"), "value")

        let item = CarPlayMediaItem(id: "podcast:1", kind: .podcast, title: "T", subtitle: "S",
                                    url: URL(string: "https://example.com/a.mp3")!, duration: 1, resumePosition: 0, date: Date())
        dev.defaults.set(try JSONEncoder().encode([item]), forKey: "playbackQueue.items.v1")
        let downloads = MediaDownloadManager(defaults: dev.defaults, rootDirectory: directory)
        XCTAssertEqual(PlaybackQueueManager(audioManager: .shared, downloads: downloads, defaults: dev.defaults).items.map(\.id), ["podcast:1"])
        XCTAssertTrue(PlaybackQueueManager(audioManager: .shared, downloads: downloads, defaults: test.defaults).items.isEmpty)
    }

    func testDownloadsAreIsolated() throws {
        let dev = storage("dev-\(UUID().uuidString)"), test = storage("test-\(UUID().uuidString)")
        var managers: [MediaDownloadManager] = []
        for storage in [dev, test] {
            let root = storage.supportDirectory(in: directory)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let media = root.appendingPathComponent("a.mp3")
            try Data([1]).write(to: media)
            storage.defaults.set(["podcast:1": media.path], forKey: "mediaDownloads.records.v1")
            managers.append(MediaDownloadManager(defaults: storage.defaults, rootDirectory: root))
        }
        managers[0].deleteAll()
        XCTAssertEqual(managers[0].downloadedCount, 0)
        XCTAssertEqual(MediaDownloadManager(defaults: test.defaults, rootDirectory: test.supportDirectory(in: directory)).downloadedCount, 1)
    }

    func testStoryCachesAndStoresAreIsolated() throws {
        let dev = storage("dev"), test = storage("test")
        let schema = Schema([PublishedStorySummary.self])
        func container(_ storage: BackendStorage) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: [storage.modelConfiguration(schema: schema, base: directory)])
        }
        func count(_ storage: BackendStorage) throws -> Int {
            let store = try container(storage)
            return try withExtendedLifetime(store) { try store.mainContext.fetchCount(FetchDescriptor<PublishedStorySummary>()) }
        }
        func cache(_ storage: BackendStorage) -> PublishedStoryPackageCache {
            PublishedStoryPackageCache(directory: storage.storyCacheDirectory(in: directory))
        }
        let id = UUID()
        let row = PublishedStorySummaryDTO(id: id, user_id: UUID(), pipeline_id: nil, title: "T", language: "es",
                                           native_language: "en", level: 2, remote_cover_path: nil, is_public: true,
                                           created_at: nil, updated_at: nil, story_type: "story_book")
        for storage in [dev, test] {
            let store = try container(storage)
            store.mainContext.insert(PublishedStorySummary(dto: row))
            try store.mainContext.save()
            cache(storage).store(.init(updatedAt: "t", package: Data([1])), for: id)
        }

        let devStore = try container(dev)
        XCTAssertEqual(try devStore.mainContext.fetchCount(FetchDescriptor<PublishedStorySummary>()), 1)
        try devStore.mainContext.delete(model: PublishedStorySummary.self)
        try devStore.mainContext.save()
        cache(dev).clear()

        XCTAssertEqual(try count(dev), 0)
        XCTAssertEqual(try count(test), 1)
        XCTAssertNil(cache(dev).entry(for: id))
        XCTAssertNotNil(cache(test).entry(for: id))
        XCTAssertEqual(try count(storage("dev", "other:443")), 0)
    }

    func testSessionsAreIsolated() throws {
        let dev = AuthManager.authOptions(for: storage("dev-\(UUID().uuidString)", "127.0.0.1:1"))
        let test = AuthManager.authOptions(for: storage("test-\(UUID().uuidString)", "127.0.0.1:2"))
        let devKey = try XCTUnwrap(dev.storageKey)
        XCTAssertNotEqual(devKey, test.storageKey)
        try dev.storage.store(key: devKey, value: Data([1]))
        defer { try? dev.storage.remove(key: devKey) }
        XCTAssertEqual(try dev.storage.retrieve(key: devKey), Data([1]))
        XCTAssertNil(try? test.storage.retrieve(key: devKey))
        XCTAssertNil(try? AuthManager.authOptions(for: .production).storage.retrieve(key: devKey))
    }

    // MARK: Release

    func testReleaseAlwaysUsesProductionWithoutSelecting() {
        var consulted = false
        let backend = AppConfig.launchBackend(for: .release) {
            consulted = true
            return BackendLaunch.resolve(data: sample, arguments: ["-backendEnvironment", "test"], savedID: "dev").activeBackend
        }
        XCTAssertEqual(backend, AppConfig.productionBackend)
        XCTAssertFalse(consulted)
        XCTAssertEqual(AppConfig.launchBackend(for: .debug) { BackendLaunch.resolve(data: sample, arguments: [], savedID: nil).activeBackend }.id, "dev")
    }

    func testUnitTestHostIgnoresLocalEnvironments() {
        XCTAssertEqual(AppConfig.backend, AppConfig.productionBackend)
    }
}
