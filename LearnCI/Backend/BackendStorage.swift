import CryptoKit
import Foundation
import SwiftData

/// Where one Backend's local data lives. PROD keeps the app's original locations;
/// every other environment gets its own directories, defaults suite, and session storage.
nonisolated struct BackendStorage: Equatable, Sendable {
    /// Nil for PROD.
    let namespace: String?

    static let production = BackendStorage(namespace: nil)
    static let directoryName = "BackendEnvironments"

    /// Storage for the Backend this process uses.
    static var current: BackendStorage { AppConfig.backend.storage }

    /// `UserDefaults` for values that refer to the active Backend's data.
    /// Device preferences stay in `UserDefaults.standard`.
    nonisolated(unsafe) static let currentDefaults: UserDefaults = current.defaults

    #if DEBUG
    /// Keyed by `id` and host, so pointing an `id` at another host starts empty.
    static func environment(id: String, host: String) -> BackendStorage {
        let digest = SHA256.hash(data: Data("\(id)\u{0}\(host)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let readable = "\(id)-\(host)".lowercased().unicodeScalars.prefix(60).map { scalar -> Character in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) ? Character(scalar) : "-"
        }
        return BackendStorage(namespace: "\(String(readable))-\(digest)")
    }
    #endif

    // MARK: Defaults and session

    var defaultsSuiteName: String? { namespace.map { "com.sankofaplex.LearnCI.backend.\($0)" } }

    var defaults: UserDefaults {
        guard let defaultsSuiteName else { return .standard }
        guard let suite = UserDefaults(suiteName: defaultsSuiteName) else {
            preconditionFailure("Could not open defaults for \(defaultsSuiteName)")
        }
        return suite
    }

    /// Nil keeps the Supabase SDK's default Keychain service and session key.
    var sessionStorageKey: String? { namespace.map { "learnci-\($0)-auth-token" } }
    var sessionKeychainService: String? { namespace.map { "com.sankofaplex.LearnCI.session.\($0)" } }

    // MARK: Directories

    /// Root for files that must persist, such as downloads.
    func supportDirectory(in base: URL = .applicationSupportDirectory) -> URL { scoped(base) }

    /// Root for files that can be downloaded again.
    func cachesDirectory(in base: URL = .cachesDirectory) -> URL { scoped(base) }

    func storyCacheDirectory(in base: URL = .cachesDirectory) -> URL {
        cachesDirectory(in: base).appendingPathComponent("PublishedStories", isDirectory: true)
    }

    private func scoped(_ base: URL) -> URL {
        guard let namespace else { return base }
        return base.appendingPathComponent(Self.directoryName, isDirectory: true)
            .appendingPathComponent(namespace, isDirectory: true)
    }

    // MARK: SwiftData

    func modelConfiguration(schema: Schema, inMemory: Bool = false, base: URL = .applicationSupportDirectory) -> ModelConfiguration {
        guard namespace != nil, !inMemory else {
            return ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        let directory = supportDirectory(in: base)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return ModelConfiguration(schema: schema, url: directory.appendingPathComponent("LearnCI.store"))
    }
}
