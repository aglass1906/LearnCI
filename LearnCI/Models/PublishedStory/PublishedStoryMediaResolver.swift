import Foundation

/// Resolves published story media against the configured Backend's public storage.
nonisolated struct PublishedStoryMediaResolver: Equatable, Sendable {
    let backendURL: String
    let bucket: String

    static var configured: PublishedStoryMediaResolver {
        PublishedStoryMediaResolver(backendURL: AppConfig.supabaseProjectURL, bucket: AppConfig.storyMediaBucket)
    }

    private var publicBase: String { "\(backendURL)/storage/v1/object/public/" }

    /// Resolves a package path of the form `<bucket>/<object key>`.
    func url(forPackagePath path: String?) -> URL? {
        guard let path, let slash = path.firstIndex(of: "/"), path[..<slash] == bucket else { return nil }
        return url(forObjectKey: String(path[path.index(after: slash)...]))
    }

    /// Resolves an object key inside the configured bucket, such as `stories.remote_cover_path`.
    func url(forObjectKey key: String?) -> URL? {
        guard let key, !key.isEmpty else { return nil }
        let segments = key.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/;?#%")
        var encoded: [String] = []
        for segment in segments {
            guard Self.isSafe(segment), let part = segment.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
            encoded.append(part)
        }
        return URL(string: publicBase + bucket + "/" + encoded.joined(separator: "/"))
    }

    /// Resolves a source reference stored on a saved study word. Only references into the
    /// configured bucket resolve.
    func url(forSavedSource source: String) -> URL? {
        let prefix = publicBase + bucket + "/"
        if source.hasPrefix(prefix) {
            return url(forObjectKey: String(source.dropFirst(prefix.count)).removingPercentEncoding)
        }
        return url(forPackagePath: source)
    }

    private static func isSafe(_ segment: String) -> Bool {
        guard let decoded = segment.removingPercentEncoding else { return false }
        for candidate in [segment, decoded] {
            if candidate.isEmpty || candidate == "." || candidate == ".." { return false }
            if candidate.contains(where: { "/\\:?#".contains($0) }) { return false }
            if candidate.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) { return false }
        }
        // Reject double-encoded traversal such as %252e%252e.
        if let twice = decoded.removingPercentEncoding, twice == "." || twice == ".." || twice.contains("/") || twice.contains("\\") {
            return false
        }
        return true
    }
}
