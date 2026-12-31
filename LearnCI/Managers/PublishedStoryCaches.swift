import CryptoKit
import Foundation
import ImageIO
import UIKit

nonisolated enum PublishedStoryStorage {
    /// Separate roots per Backend environment so their data never mixes.
    static var root: URL { BackendStorage.current.storyCacheDirectory() }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Keeps the last valid package for each published row.
nonisolated struct PublishedStoryPackageCache: Sendable {
    struct Entry: Codable, Equatable, Sendable {
        let updatedAt: String?
        let package: Data
    }

    let directory: URL

    init(directory: URL = PublishedStoryStorage.root.appendingPathComponent("packages", isDirectory: true)) {
        self.directory = directory
    }

    private func file(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).plist")
    }

    func entry(for id: UUID) -> Entry? {
        guard let data = try? Data(contentsOf: file(id)) else { return nil }
        return try? PropertyListDecoder().decode(Entry.self, from: data)
    }

    func store(_ entry: Entry, for id: UUID) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(entry) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(id), options: .atomic)
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: file(id))
    }

    /// Drops every cached package whose row is not in `ids`.
    func retain(_ ids: Set<UUID>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent)
            if id.map(ids.contains) != true { try? FileManager.default.removeItem(at: file) }
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: directory)
    }
}

nonisolated enum PublishedStoryMediaError: Error, Equatable {
    case rejectedPath
    case downloadFailed
    case hashMismatch
}

/// Downloads story media on demand. Audio is keyed by the asset's `content_hash`.
final class PublishedStoryMediaCache {
    typealias Fetch = (URL) async throws -> Data

    let resolver: PublishedStoryMediaResolver
    private let directory: URL
    private let fetch: Fetch
    private var inFlight: [String: Task<URL, Error>] = [:]
    private let images = NSCache<NSString, UIImage>()

    init(
        resolver: PublishedStoryMediaResolver = .configured,
        directory: URL = PublishedStoryStorage.root.appendingPathComponent("media", isDirectory: true),
        fetch: @escaping Fetch = PublishedStoryMediaCache.download
    ) {
        self.resolver = resolver
        self.directory = directory
        self.fetch = fetch
        images.totalCostLimit = 80 * 1024 * 1024
    }

    static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
            throw PublishedStoryMediaError.downloadFailed
        }
        return data
    }

    // MARK: Audio

    func cachedAudioURL(for asset: PublishedStoryV1.AudioAsset) -> URL? {
        let url = audioFile(for: asset)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func audioURL(for asset: PublishedStoryV1.AudioAsset) async throws -> URL {
        guard let remote = resolver.url(forPackagePath: asset.storagePath) else { throw PublishedStoryMediaError.rejectedPath }
        let expected = Self.digest(asset.contentHash)
        return try await file(at: audioFile(for: asset), from: remote, expectedDigest: expected)
    }

    private func audioFile(for asset: PublishedStoryV1.AudioAsset) -> URL {
        let key = Self.digest(asset.contentHash) ?? PublishedStoryStorage.sha256(Data(asset.contentHash.utf8))
        var ext = (asset.storagePath as NSString).pathExtension.lowercased()
        if ext.isEmpty || ext.count > 5 || !ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { ext = "mp3" }
        return directory.appendingPathComponent("audio", isDirectory: true).appendingPathComponent("\(key).\(ext)")
    }

    private static func digest(_ hash: String) -> String? {
        PublishedStoryCheck.matches(hash, "^sha256:[0-9a-f]{64}$") ? String(hash.dropFirst(7)) : nil
    }

    // MARK: Images

    func cachedImage(for url: URL) -> UIImage? {
        images.object(forKey: url.absoluteString as NSString)
    }

    func cachedImageFile(for url: URL) -> URL? {
        let local = imageFile(for: url)
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }

    func imageFileURL(for url: URL) async -> URL? {
        _ = await image(for: url)
        return cachedImageFile(for: url)
    }

    private func imageFile(for url: URL) -> URL {
        let key = PublishedStoryStorage.sha256(Data(url.absoluteString.utf8))
        return directory.appendingPathComponent("images", isDirectory: true).appendingPathComponent(key)
    }

    func image(for url: URL) async -> UIImage? {
        if let cached = cachedImage(for: url) { return cached }
        let local = imageFile(for: url)
        guard let file = try? await file(at: local, from: url, expectedDigest: nil) else { return nil }
        guard let image = await Self.decodeImage(file) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        images.setObject(image, forKey: url.absoluteString as NSString, cost: Int(image.size.width * image.size.height * 4))
        return image
    }

    @concurrent
    private nonisolated static func decodeImage(_ file: URL) async -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1400
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    // MARK: Storage

    func clear() {
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        images.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }

    private func file(at local: URL, from remote: URL, expectedDigest: String?) async throws -> URL {
        if FileManager.default.fileExists(atPath: local.path) { return local }
        let key = local.path
        if let running = inFlight[key] { return try await running.value }
        let fetch = self.fetch
        let task = Task<URL, Error> {
            let data = try await fetch(remote)
            try Task.checkCancellation()
            if let expectedDigest, PublishedStoryStorage.sha256(data) != expectedDigest {
                throw PublishedStoryMediaError.hashMismatch
            }
            try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: local, options: .atomic)
            return local
        }
        inFlight[key] = task
        defer { if inFlight[key] == task { inFlight[key] = nil } }
        return try await task.value
    }
}
