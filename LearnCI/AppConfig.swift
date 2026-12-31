import Foundation

/// Configuration settings for the app, handling different environments (Debug vs Release).
struct AppConfig {

    nonisolated struct Backend: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
        let id: String
        let name: String
        let url: String
        let publicKey: String
        let mediaBucket: String
        var webPortalURL: URL? = nil
        var storage: BackendStorage = .production

        /// Host with its port when one is given, such as `127.0.0.1:54321`.
        var host: String {
            guard let parsed = URL(string: url), let host = parsed.host?.lowercased() else { return "" }
            return parsed.port.map { "\(host):\($0)" } ?? host
        }

        // Keeps the key out of logs and test failure messages.
        var description: String { "Backend(\(id), \(host))" }
        var debugDescription: String { description }
    }

    nonisolated static let defaultMediaBucket = "audio-stories"
    nonisolated static let productionID = "prod"

    nonisolated static let productionBackend = Backend(
        id: productionID,
        name: "PROD",
        url: "https://vuygqrbludhuywupcbma.supabase.co",
        publicKey: "sb_publishable_xoxgBdG_hlMfn3SxbTJesA_gKfFkq70",
        mediaBucket: defaultMediaBucket
    )

    nonisolated enum BuildConfiguration: Sendable {
        case debug
        case release
    }

    /// The Backend for the life of this process. See `docs/governance/architecture/02-BACKEND-ENVIRONMENTS.md`.
    nonisolated static let backend: Backend = {
        #if DEBUG
        return launchBackend(for: .debug) { BackendLaunch.current.activeBackend }
        #else
        return launchBackend(for: .release) { productionBackend }
        #endif
    }()

    /// Release builds always use PROD and never consult `debugSelection`.
    nonisolated static func launchBackend(for configuration: BuildConfiguration, debugSelection: () -> Backend) -> Backend {
        switch configuration {
        case .release: productionBackend
        case .debug: debugSelection()
        }
    }

    /// Supabase project URL
    nonisolated static var supabaseProjectURL: String { backend.url }

    /// Supabase public (anon or publishable) key
    nonisolated static var supabasePublicKey: String { backend.publicKey }

    /// Storage bucket that holds published story media
    nonisolated static var storyMediaBucket: String { backend.mediaBucket }

    /// The base URL for the Web Portal.
    static var webPortalBaseURL: URL {
        #if DEBUG
        // The active environment's portal, else the development URL
        return backend.webPortalURL ?? URL(string: "http://localhost:3000")!
        #else
        // Production / Release URL
        return URL(string: "https://learn-ci-web.vercel.app")!
        #endif
    }
}
