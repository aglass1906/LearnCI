import Foundation

/// Continuous listening order for one published story.
/// Per chapter in reading order: the intro track, then the chapter track, or else scene
/// tracks, or else ordered spoken-unit clips.
nonisolated struct PublishedStoryPlaybackPlan: Equatable, Sendable {
    typealias V1 = PublishedStoryV1

    enum Source: Equatable, Sendable {
        case introTrack, chapterTrack, sceneTrack, clip
    }

    struct Span: Equatable, Sendable {
        let spokenUnitID: String
        let textUnitIDs: [String]
        let startMs: Int
        let endMs: Int
        /// Timings relative to `startMs`.
        let wordTimings: [V1.WordTiming]
    }

    struct Cue: Equatable, Sendable {
        let id: String
        let asset: V1.AudioAsset
        let volume: Double
    }

    struct Item: Identifiable, Equatable, Sendable {
        let id: String
        let source: Source
        let asset: V1.AudioAsset
        let durationMs: Int
        let spans: [Span]
        var cuesBefore: [Cue] = []
        var cuesAfter: [Cue] = []

        /// The text unit and word active at `timeMs` inside this item.
        func highlight(atMs timeMs: Int) -> Highlight? {
            guard let span = spans.last(where: { $0.startMs <= timeMs }) ?? spans.first else { return nil }
            let local = timeMs - span.startMs
            if let timing = span.wordTimings.last(where: { $0.startMs <= local }) {
                let isActive = local < timing.endMs || (timing.endMs == timing.startMs && local == timing.startMs)
                return Highlight(textUnitID: timing.textUnitID, tokenID: isActive ? timing.tokenID : nil)
            }
            return Highlight(textUnitID: span.textUnitIDs[0], tokenID: nil)
        }
    }

    struct Section: Identifiable, Equatable, Sendable {
        let id: String
        let chapterID: String
        let title: String
        var items: [Item]
        var durationMs: Int { items.reduce(0) { $0 + $1.durationMs } }
    }

    struct Highlight: Equatable, Sendable {
        let textUnitID: String
        let tokenID: String?
    }

    let sections: [Section]
    /// Audio for one prologue, scene, or epilogue by scene ID: its scene track, or else its ordered unit clips.
    let sceneItems: [String: [Item]]

    init(manifest: V1.AudioManifest, language: String, pages: [PublishedStoryAdapter.Page], chapters: [String: V1.Chapter]) {
        let assets = Dictionary(manifest.assets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let spoken = manifest.spokenUnits.filter { $0.languageCode == language }
        let spokenByID = Dictionary(spoken.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var clipByUnit: [String: V1.SpokenUnit] = [:]
        for clip in spoken {
            for id in clip.textUnitIDs where clipByUnit[id] == nil { clipByUnit[id] = clip }
        }
        let cuesByUnit = Dictionary(grouping: manifest.soundCues, by: \.anchorTextUnitID)

        func track(_ tracks: [V1.AudioTrack], chapter: String, scene: String? = nil) -> V1.AudioTrack? {
            tracks.first { $0.languageCode == language && $0.chapterID == chapter && (scene == nil || $0.sceneID == scene) }
        }

        func item(_ track: V1.AudioTrack, _ source: Source) -> Item? {
            guard let asset = assets[track.audioAssetID] else { return nil }
            let spans = track.offsets.sorted { $0.startMs < $1.startMs }.compactMap { offset -> Span? in
                guard let clip = spokenByID[offset.spokenUnitID] else { return nil }
                return Span(spokenUnitID: clip.id, textUnitIDs: clip.textUnitIDs, startMs: offset.startMs,
                            endMs: offset.endMs, wordTimings: clip.wordTimings.sorted { $0.startMs < $1.startMs })
            }
            return Item(id: track.id, source: source, asset: asset, durationMs: track.durationMs, spans: spans)
        }

        func cues(_ ids: [String], _ placement: V1.SoundCue.Placement) -> [Cue] {
            ids.flatMap { cuesByUnit[$0] ?? [] }.filter { $0.placement == placement }.compactMap { cue in
                assets[cue.audioAssetID].map { Cue(id: cue.id, asset: $0, volume: cue.volume) }
            }
        }

        func clips(_ page: PublishedStoryAdapter.Page) -> [Item] {
            var seen = Set<String>()
            return page.units.compactMap { unit in
                guard let clip = clipByUnit[unit.id], seen.insert(clip.id).inserted,
                      var result = Self.clipItem(clip, assets: assets) else { return nil }
                result.cuesBefore = cues(clip.textUnitIDs, .before)
                result.cuesAfter = cues(clip.textUnitIDs, .after)
                return result
            }
        }

        func pageItems(_ page: PublishedStoryAdapter.Page) -> [Item] {
            if let found = track(manifest.sceneTracks, chapter: page.chapterID, scene: page.sceneID),
               let result = item(found, .sceneTrack) { return [result] }
            return clips(page)
        }

        var sections: [Section] = []
        var playedChapterTracks = Set<String>()
        var index = 0
        while index < pages.count {
            let page = pages[index]
            if page.kind == .chapterIntro {
                let items: [Item]
                if let found = track(manifest.introTracks, chapter: page.chapterID, scene: page.sceneID)
                    ?? manifest.introTracks.first(where: { $0.languageCode == language && $0.chapterID == page.chapterID && $0.sceneID == nil }),
                   let result = item(found, .introTrack) {
                    items = [result]
                } else {
                    items = pageItems(page)
                }
                if !items.isEmpty {
                    sections.append(Section(id: page.id, chapterID: page.chapterID, title: "\(page.chapterTitle) · \(page.title)", items: items))
                }
                index += 1
                continue
            }

            var run: [PublishedStoryAdapter.Page] = []
            while index < pages.count, pages[index].chapterID == page.chapterID, pages[index].kind != .chapterIntro {
                run.append(pages[index])
                index += 1
            }
            let items: [Item]
            if let found = track(manifest.chapterTracks, chapter: page.chapterID), let result = item(found, .chapterTrack) {
                items = playedChapterTracks.insert(found.id).inserted ? [result] : []
            } else {
                items = run.flatMap(pageItems)
            }
            if !items.isEmpty {
                sections.append(Section(id: page.id, chapterID: page.chapterID, title: chapters[page.chapterID]?.title ?? page.title, items: items))
            }
        }
        self.sections = sections

        var byScene: [String: [Item]] = [:]
        for page in pages where page.kind == .prologue || page.kind == .scene || page.kind == .epilogue {
            let items = pageItems(page)
            if !items.isEmpty { byScene[page.sceneID] = items }
        }
        sceneItems = byScene
    }

    static func clipItem(_ clip: V1.SpokenUnit, assets: [String: V1.AudioAsset]) -> Item? {
        guard let asset = assets[clip.audioAssetID] else { return nil }
        let span = Span(spokenUnitID: clip.id, textUnitIDs: clip.textUnitIDs, startMs: 0, endMs: clip.durationMs,
                        wordTimings: clip.wordTimings.sorted { $0.startMs < $1.startMs })
        return Item(id: clip.id, source: .clip, asset: asset, durationMs: clip.durationMs, spans: [span])
    }
}
