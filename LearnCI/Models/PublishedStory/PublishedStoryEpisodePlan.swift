import Foundation

/// The playable podcast episodes of one published story.
/// Episodes follow reading order (`layout.spine`), not the order Studio wrote them in.
/// Each episode is one `PublishedStoryPlaybackPlan.Section`, so several audio files play as one timeline.
nonisolated struct PublishedStoryEpisodePlan: Equatable, Sendable {
    typealias V1 = PublishedStoryV1
    typealias Plan = PublishedStoryPlaybackPlan

    struct Episode: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let kind: V1.PodcastEpisode.Kind
        let chapterID: String
        let textUnitIDs: [String]
        let section: Plan.Section
        var durationMs: Int { section.durationMs }
    }

    let episodes: [Episode]
    var sections: [Plan.Section] { episodes.map(\.section) }
    var isPlayable: Bool { !episodes.isEmpty }
    var totalDurationMs: Int { episodes.reduce(0) { $0 + $1.durationMs } }

    init(package: V1.Package, pages: [PublishedStoryAdapter.Page]) {
        let language = package.metadata.targetLanguage
        let assets = Dictionary(package.audioManifest.assets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let spoken = package.audioManifest.spokenUnits.filter { $0.languageCode == language }
        let spokenByID = Dictionary(spoken.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let manifest = package.audioManifest
        let tracks: [(V1.AudioTrack, Plan.Source)] =
            manifest.introTracks.map { ($0, .introTrack) } +
            manifest.chapterTracks.map { ($0, .chapterTrack) } +
            manifest.sceneTracks.map { ($0, .sceneTrack) }

        var rank: [String: Int] = [:]
        for unit in pages.flatMap(\.units) where rank[unit.id] == nil { rank[unit.id] = rank.count }

        func item(_ track: V1.AudioTrack, _ source: Plan.Source) -> Plan.Item? {
            guard let asset = assets[track.audioAssetID] else { return nil }
            let spans = track.offsets.sorted { $0.startMs < $1.startMs }.compactMap { offset -> Plan.Span? in
                guard let clip = spokenByID[offset.spokenUnitID] else { return nil }
                return Plan.Span(spokenUnitID: clip.id, textUnitIDs: clip.textUnitIDs, startMs: offset.startMs,
                                 endMs: offset.endMs, wordTimings: clip.wordTimings.sorted { $0.startMs < $1.startMs })
            }
            return Plan.Item(id: track.id, source: source, asset: asset, durationMs: track.durationMs, spans: spans)
        }

        func items(for episode: V1.PodcastEpisode) -> [Plan.Item] {
            let units = Set(episode.textUnitIDs)
            var seen = Set<String>()
            return episode.audioAssetIDs.compactMap { assetID in
                guard assets[assetID] != nil else { return nil }
                // A shared asset prefers the track of the episode's own chapter.
                let matches = tracks.filter { $0.0.languageCode == language && $0.0.audioAssetID == assetID }
                if let match = matches.first(where: { $0.0.chapterID == episode.chapterID }) ?? matches.first,
                   let result = item(match.0, match.1) {
                    return seen.insert(result.id).inserted ? result : nil
                }
                let clips = spoken.filter { $0.audioAssetID == assetID }
                guard let clip = clips.first(where: { !units.isDisjoint(with: $0.textUnitIDs) }) ?? clips.first,
                      let result = Plan.clipItem(clip, assets: assets) else { return nil }
                return seen.insert(result.id).inserted ? result : nil
            }
        }

        var built: [(order: Int, index: Int, episode: Episode)] = []
        for (index, source) in package.podcast.episodes.enumerated() {
            let playable = items(for: source)
            guard !playable.isEmpty else { continue }
            let section = Plan.Section(id: source.id, chapterID: source.chapterID, title: source.title, items: playable)
            let order = source.textUnitIDs.compactMap { rank[$0] }.min() ?? Int.max
            built.append((order, index, Episode(id: source.id, title: source.title, kind: source.kind,
                                                chapterID: source.chapterID, textUnitIDs: source.textUnitIDs, section: section)))
        }
        episodes = built.sorted { ($0.order, $0.index) < ($1.order, $1.index) }.map(\.episode)
    }
}

extension PublishedStoryEpisodePlan.Episode {
    var kindLabel: String {
        switch kind {
        case .chapterIntro: return "Chapter intro"
        case .chapter: return "Chapter"
        case .prologue: return "Prologue"
        case .epilogue: return "Epilogue"
        case .readingMatter: return "Reading matter"
        }
    }
}
