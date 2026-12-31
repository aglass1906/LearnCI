import Foundation
import SwiftData

@MainActor
final class CarPlayCatalogProvider {
    private let modelContainer: ModelContainer

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    func podcasts(limit: Int = 40) -> [CarPlayMediaItem] {
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<PodcastEpisode>(
            sortBy: [SortDescriptor(\PodcastEpisode.publishedDate, order: .reverse)]
        )
        descriptor.fetchLimit = limit

        guard let episodes = try? context.fetch(descriptor) else { return [] }
        return episodes.compactMap(makePodcastItem)
    }

    func listenNow(limit: Int = 12) -> [CarPlayMediaItem] {
        let combined = podcasts(limit: limit)
        return Array(combined.sorted { $0.date > $1.date }.prefix(limit))
    }

    func restorableQueueItems() -> [CarPlayMediaItem] {
        let context = ModelContext(modelContainer)
        let episodes = (try? context.fetch(FetchDescriptor<PodcastEpisode>())) ?? []
        return episodes.compactMap(makePodcastItem)
    }

    private func makePodcastItem(_ episode: PodcastEpisode) -> CarPlayMediaItem? {
        guard let url = episode.playableAudioURL else { return nil }
        return CarPlayMediaItem(
            id: "podcast:\(episode.id.uuidString)",
            kind: .podcast,
            title: episode.title,
            subtitle: episode.show?.title ?? "Podcast",
            url: url,
            duration: episode.duration,
            resumePosition: episode.playbackPosition,
            date: episode.publishedDate,
            artworkURL: episode.show?.artworkUrl.flatMap(URL.init(string:))
        )
    }
}
