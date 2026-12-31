#if DEBUG
import Foundation

/// One entry offered in the Environment picker.
nonisolated struct BackendEnvironment: Equatable, Sendable, Identifiable {
    enum Availability: Equatable, Sendable {
        case available(AppConfig.Backend)
        case unavailable(String)
    }

    let id: String
    let name: String
    /// Host and port, or nil when the URL is missing or invalid.
    let host: String?
    let availability: Availability

    init(_ backend: AppConfig.Backend) {
        id = backend.id
        name = backend.name
        host = backend.host
        availability = .available(backend)
    }

    init(id: String, name: String, host: String?, unavailable reason: String) {
        self.id = id
        self.name = name
        self.host = host
        availability = .unavailable(reason)
    }

    var backend: AppConfig.Backend? {
        if case .available(let backend) = availability { return backend }
        return nil
    }

    var unavailableReason: String? {
        if case .unavailable(let reason) = availability { return reason }
        return nil
    }
}

/// A problem with the whole environments file. Messages never contain key values.
nonisolated struct BackendConfigurationError: Error, Equatable, Sendable {
    let message: String
}

/// The parsed contents of `Config/BackendEnvironments.json`, with PROD last.
nonisolated struct BackendEnvironmentCatalog: Equatable, Sendable {
    let environments: [BackendEnvironment]
    let defaultID: String?

    static let fileName = "BackendEnvironments"
    static let productionOnly = BackendEnvironmentCatalog(environments: [BackendEnvironment(AppConfig.productionBackend)], defaultID: nil)

    func environment(id: String) -> BackendEnvironment? {
        environments.first { $0.id == id }
    }

    // MARK: Parsing

    private struct File: Decodable {
        let default_environment: String?
        let environments: [Entry]
    }

    private struct Entry: Decodable {
        let id: String?
        let name: String?
        let supabase_url: String?
        let publishable_key: String?
        let media_bucket: String?
        let web_portal_url: String?
    }

    /// A nil `data` means the file is absent and PROD is the only environment.
    static func parse(_ data: Data?) throws -> BackendEnvironmentCatalog {
        guard let data else { return productionOnly }
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch let error as DecodingError {
            throw BackendConfigurationError(message: describe(error))
        }

        var ids: [String] = []
        for (index, entry) in file.environments.enumerated() {
            guard let id = trimmed(entry.id) else {
                throw BackendConfigurationError(message: "Environment \(index + 1) has an empty or missing id.")
            }
            guard id.lowercased() != AppConfig.productionID else {
                throw BackendConfigurationError(message: "The id \"\(id)\" is reserved for the built-in PROD environment.")
            }
            guard !ids.contains(id) else {
                throw BackendConfigurationError(message: "The id \"\(id)\" is used by more than one environment.")
            }
            ids.append(id)
        }

        let defaultID = trimmed(file.default_environment)
        if let defaultID, defaultID != AppConfig.productionID, !ids.contains(defaultID) {
            throw BackendConfigurationError(message: "default_environment \"\(defaultID)\" does not match any environment id.")
        }

        let endpoints = file.environments.map { trimmed($0.supabase_url).flatMap(Endpoint.init) }
        let productionHost = URL(string: AppConfig.productionBackend.url)?.host?.lowercased()

        var environments: [BackendEnvironment] = []
        for (index, entry) in file.environments.enumerated() {
            let id = ids[index]
            let name = trimmed(entry.name) ?? id
            let endpoint = endpoints[index]
            func unavailable(_ reason: String) -> BackendEnvironment {
                BackendEnvironment(id: id, name: name, host: endpoint?.display, unavailable: reason)
            }

            guard let endpoint else {
                environments.append(unavailable(trimmed(entry.supabase_url) == nil
                    ? "supabase_url is missing."
                    : "supabase_url is not a valid http or https URL."))
                continue
            }
            if endpoint.host == productionHost {
                environments.append(unavailable("supabase_url uses the PROD host."))
                continue
            }
            let twins = endpoints.indices.filter { $0 != index && endpoints[$0]?.identity == endpoint.identity }
            if !twins.isEmpty {
                environments.append(unavailable("Shares its host and port with \(twins.map { ids[$0] }.joined(separator: ", "))."))
                continue
            }
            guard let key = trimmed(entry.publishable_key) else {
                environments.append(unavailable("publishable_key is missing."))
                continue
            }
            if let problem = keyProblem(key) {
                environments.append(unavailable(problem))
                continue
            }
            let bucket = trimmed(entry.media_bucket) ?? AppConfig.defaultMediaBucket
            guard bucket.unicodeScalars.allSatisfy(bucketCharacters.contains) else {
                environments.append(unavailable("media_bucket is not a valid bucket name."))
                continue
            }
            var portal: URL?
            if let raw = trimmed(entry.web_portal_url) {
                guard let parsed = Endpoint(raw) else {
                    environments.append(unavailable("web_portal_url is not a valid http or https URL."))
                    continue
                }
                portal = URL(string: parsed.normalized)
            }
            environments.append(BackendEnvironment(AppConfig.Backend(
                id: id, name: name, url: endpoint.normalized, publicKey: key, mediaBucket: bucket,
                webPortalURL: portal, storage: .environment(id: id, host: endpoint.identity)
            )))
        }
        environments.append(BackendEnvironment(AppConfig.productionBackend))
        return BackendEnvironmentCatalog(environments: environments, defaultID: defaultID)
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private static let bucketCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
    private static let keyCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    /// Reports the location of a decoding problem without echoing file contents.
    private static func describe(_ error: DecodingError) -> String {
        func path(_ keys: [CodingKey]) -> String {
            keys.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "\"\(path(context.codingPath + [key]))\" is missing."
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            let location = path(context.codingPath)
            return location.isEmpty ? "The file must contain a JSON object." : "\"\(location)\" has the wrong type."
        case .dataCorrupted:
            return "The file is not valid JSON."
        @unknown default:
            return "The file could not be read."
        }
    }

    // MARK: Keys

    /// Returns why a key cannot be used, or nil for a publishable or anon key.
    static func keyProblem(_ key: String) -> String? {
        let invalid = "publishable_key is not a publishable or anon key."
        if key.lowercased().hasPrefix("sb_secret_") {
            return "publishable_key is a secret key. Use a publishable key."
        }
        let prefix = "sb_publishable_"
        if key.hasPrefix(prefix) {
            let body = key.dropFirst(prefix.count)
            return !body.isEmpty && body.unicodeScalars.allSatisfy(keyCharacters.contains) ? nil : invalid
        }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(keyCharacters.contains) }) else {
            return invalid
        }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return invalid }
        switch claims["role"] as? String {
        case "anon": return nil
        case "service_role": return "publishable_key is a service_role key. Use a publishable or anon key."
        default: return invalid
        }
    }

    // MARK: URLs

    private struct Endpoint {
        let normalized: String
        let host: String
        let port: Int?
        let effectivePort: Int

        var display: String { port.map { "\(host):\($0)" } ?? host }
        var identity: String { "\(host):\(effectivePort)" }

        init?(_ raw: String) {
            guard !raw.contains(where: { $0.isWhitespace || "<>\"{}|\\^`".contains($0) }),
                  let components = URLComponents(string: raw, encodingInvalidCharacters: false),
                  let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  var host = components.host?.lowercased(), !host.isEmpty, host.first != ".",
                  components.user == nil, components.password == nil,
                  components.query == nil, components.fragment == nil else { return nil }
            if let port = components.port, !(1...65535).contains(port) { return nil }
            while host.hasSuffix(".") { host.removeLast() }
            var normalized = raw
            while normalized.hasSuffix("/") { normalized.removeLast() }
            guard URL(string: normalized)?.host != nil else { return nil }
            self.normalized = normalized
            self.host = host
            port = components.port
            effectivePort = components.port ?? (scheme == "https" ? 443 : 80)
        }
    }
}

// MARK: Launch resolution

/// The outcome of choosing this process's Backend.
nonisolated enum BackendLaunch: Equatable, Sendable {
    case active(AppConfig.Backend, BackendEnvironmentCatalog)
    case needsSelection(reason: String, BackendEnvironmentCatalog)
    case invalidConfiguration(String)

    static let argument = "-backendEnvironment"

    static let current: BackendLaunch = {
        let process = ProcessInfo.processInfo
        // Automated tests never depend on a developer's local environments file.
        if process.arguments.contains("-uiTesting") || process.environment["XCTestConfigurationFilePath"] != nil {
            return .active(AppConfig.productionBackend, .productionOnly)
        }
        var data: Data?
        if let url = Bundle.main.url(forResource: BackendEnvironmentCatalog.fileName, withExtension: "json") {
            guard let contents = try? Data(contentsOf: url) else {
                return .invalidConfiguration("The file could not be read.")
            }
            data = contents
        }
        return resolve(data: data, arguments: process.arguments, savedID: BackendSelectionStore().savedID)
    }()

    /// Only read after launch confirmed an active environment.
    var activeBackend: AppConfig.Backend {
        guard case .active(let backend, _) = self else {
            preconditionFailure("No Backend environment is active for this launch.")
        }
        return backend
    }

    /// Precedence: launch argument, saved choice, `default_environment`, then PROD.
    static func resolve(data: Data?, arguments: [String], savedID: String?) -> BackendLaunch {
        let catalog: BackendEnvironmentCatalog
        do {
            catalog = try BackendEnvironmentCatalog.parse(data)
        } catch {
            return .invalidConfiguration((error as? BackendConfigurationError)?.message ?? "The file could not be read.")
        }

        let id: String
        let source: String
        if let index = arguments.firstIndex(of: argument) {
            let value = index + 1 < arguments.count ? arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !value.isEmpty, !value.hasPrefix("-") else {
                return .needsSelection(reason: "The \(argument) launch argument needs an environment id.", catalog)
            }
            (id, source) = (value, "The launch argument asks for")
        } else if let savedID {
            (id, source) = (savedID, "Your saved choice is")
        } else if let defaultID = catalog.defaultID {
            (id, source) = (defaultID, "The default environment is")
        } else {
            return .active(AppConfig.productionBackend, catalog)
        }

        guard let environment = catalog.environment(id: id) else {
            return .needsSelection(reason: "\(source) \"\(id)\", which is not configured in this build.", catalog)
        }
        switch environment.availability {
        case .available(let backend):
            return .active(backend, catalog)
        case .unavailable(let reason):
            return .needsSelection(reason: "\(source) \(environment.name), which is unavailable. \(reason)", catalog)
        }
    }
}

/// Remembers the chosen environment id across launches, shared by all environments.
nonisolated struct BackendSelectionStore: @unchecked Sendable {
    static let key = "backendEnvironment.selectedID"
    var defaults: UserDefaults = .standard

    var savedID: String? {
        get { defaults.string(forKey: Self.key) }
        nonmutating set {
            if let newValue { defaults.set(newValue, forKey: Self.key) } else { defaults.removeObject(forKey: Self.key) }
        }
    }
}
#endif
