import Foundation

/// Shared lookup so story card media can be found by deck folder and file name.
final class StoryCardMediaCatalog: @unchecked Sendable {
    struct Clip: Equatable, Sendable {
        let url: URL
        let start: TimeInterval?
        let end: TimeInterval?
    }

    static let shared = StoryCardMediaCatalog()

    private let lock = NSLock()
    private var items: [String: Clip] = [:]

    func register(folderName: String, filename: String, url: URL, start: TimeInterval? = nil, end: TimeInterval? = nil) {
        lock.lock()
        items[key(folderName, filename)] = Clip(url: url, start: start, end: end)
        lock.unlock()
    }

    func clip(folderName: String?, filename: String) -> Clip? {
        guard let folderName else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return items[key(folderName, filename)]
    }

    func url(folderName: String?, filename: String) -> URL? {
        clip(folderName: folderName, filename: filename)?.url
    }

    func remove(folderName: String) {
        lock.lock()
        items = items.filter { !$0.key.hasPrefix(folderName + "/") }
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        items.removeAll()
        lock.unlock()
    }

    private func key(_ folderName: String, _ filename: String) -> String {
        "\(folderName)/\(filename)"
    }
}
