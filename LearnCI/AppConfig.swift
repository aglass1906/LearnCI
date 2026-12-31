import Foundation

/// Configuration settings for the app, handling different environments (Debug vs Release).
struct AppConfig {

    nonisolated struct Backend: Equatable, Sendable {
        let url: String
        let publicKey: String
        let mediaBucket: String
        var isOverride = false
    }

    nonisolated static let defaultMediaBucket = "audio-stories"

    nonisolated static let productionBackend = Backend(
        url: "https://vuygqrbludhuywupcbma.supabase.co",
        publicKey: "sb_publishable_xoxgBdG_hlMfn3SxbTJesA_gKfFkq70",
        mediaBucket: defaultMediaBucket
    )

    nonisolated static let backend: Backend = {
        #if DEBUG
        return resolveBackend(arguments: ProcessInfo.processInfo.arguments, allowsOverride: true)
        #else
        return productionBackend
        #endif
    }()

    /// Applies `-supabaseURL`, `-supabaseKey`, and optional `-supabaseMediaBucket` launch
    /// arguments. Both URL and key are required; otherwise production is used.
    nonisolated static func resolveBackend(arguments: [String], allowsOverride: Bool) -> Backend {
        guard allowsOverride else { return productionBackend }
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            let value = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        guard var url = value("-supabaseURL"), let key = value("-supabaseKey"),
              let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https", parsed.host != nil else { return productionBackend }
        while url.hasSuffix("/") { url.removeLast() }
        return Backend(url: url, publicKey: key, mediaBucket: value("-supabaseMediaBucket") ?? defaultMediaBucket, isOverride: true)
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
        // Development / Debug URL
        return URL(string: "http://localhost:3000")!
        #else
        // Production / Release URL
        return URL(string: "https://learn-ci-web.vercel.app")!
        #endif
    }
}
