import Foundation

/// The single access point features use to read a validated published story.
/// Everything is resolved for the package's target language.
nonisolated final class PublishedStoryAdapter: Sendable {
    typealias V1 = PublishedStoryV1

    struct Image: Equatable, Sendable {
        let storagePath: String
        let alt: String?
    }

    struct Speaker: Equatable, Sendable {
        let id: String
        let name: String
        let portrait: Image?
    }

    struct Unit: Identifiable, Equatable, Sendable {
        let id: String
        let chapterID: String
        let sceneID: String
        let kind: V1.TextUnitKind
        let text: String
        let translation: String?
        let tokens: [V1.Token]
        let speaker: Speaker?
        let paragraphStart: Bool
        let heading: String?
        let contentHash: String
    }

    struct Paragraph: Identifiable, Equatable, Sendable {
        let units: [Unit]
        var id: String { units[0].id }
        var speaker: Speaker? { units[0].speaker }
        var heading: String? { units[0].heading }
    }

    enum PageKind: Equatable, Sendable {
        case frontMatter, prologue, chapterIntro, scene, epilogue, backMatter
    }

    struct Page: Identifiable, Equatable, Sendable {
        let id: String
        let kind: PageKind
        let chapterID: String
        let sceneID: String
        let chapterTitle: String
        let title: String
        let titleTranslation: String?
        let startsChapter: Bool
        let image: Image?
        let units: [Unit]
        let paragraphs: [Paragraph]
    }

    /// A published vocabulary entry together with the token occurrence that links it to the text.
    struct WordMatch: Equatable, Sendable {
        let entry: V1.VocabularyEntry
        let occurrence: V1.VocabularyOccurrence
    }

    let rowID: UUID
    let package: V1.Package
    let chapters: [V1.Chapter]
    let pages: [Page]
    let cover: Image?
    let playback: PublishedStoryPlaybackPlan
    let episodes: PublishedStoryEpisodePlan

    private let chaptersByID: [String: V1.Chapter]
    private let scenesByID: [String: V1.Scene]
    private let unitsByID: [String: Unit]
    private let speakersByID: [String: Speaker]
    private let clipsByUnit: [String: V1.SpokenUnit]
    private let assetsByID: [String: V1.AudioAsset]
    private let panelsByScene: [String: [V1.Panel]]
    private let vocabularyByToken: [String: [String: WordMatch]]

    var metadata: V1.StoryMetadata { package.metadata }
    var targetLanguage: String { package.metadata.targetLanguage }
    var nativeLanguage: String { package.metadata.nativeLanguage }
    var hasAudio: Bool { !playback.sections.isEmpty }
    /// True when the package declares the `podcast` capability and has at least one episode with audio.
    var hasPlayableEpisodes: Bool { hasLearningCapability("podcast") && episodes.isPlayable }
    var hasTranslations: Bool { pages.contains { $0.units.contains { $0.translation != nil } } }
    var vocabulary: [V1.VocabularyEntry] {
        package.learningManifest.vocabulary.filter { $0.languageCode == targetLanguage }
    }

    func hasLearningCapability(_ name: String) -> Bool {
        let capabilities = package.learningManifest.capabilities
        if capabilities.story.contains(name) { return true }
        return capabilities.byLanguage[targetLanguage]?.story.contains(name) == true
    }

    /// True when the package marks this text unit with the capability, at the story level or for the target language.
    func unitHasCapability(_ unitID: String, _ name: String) -> Bool {
        let capabilities = package.learningManifest.capabilities
        if capabilities.textUnits?[unitID]?.contains(name) == true { return true }
        return capabilities.byLanguage[targetLanguage]?.textUnits[unitID]?.contains(name) == true
    }

    init(rowID: UUID, package: V1.Package) {
        self.rowID = rowID
        self.package = package
        let target = package.metadata.targetLanguage
        let native = package.metadata.nativeLanguage

        let cover = Self.image(path: package.metadata.coverArtPath, alt: nil)
        self.cover = cover

        let chapters = package.chapters.sorted { $0.sequence < $1.sequence }.map { chapter -> V1.Chapter in
            var chapter = chapter
            chapter.scenes.sort { $0.sequence < $1.sequence }
            return chapter
        }
        self.chapters = chapters
        var chaptersByID: [String: V1.Chapter] = [:]
        var scenesByID: [String: V1.Scene] = [:]
        var chapterOfScene: [String: String] = [:]
        for chapter in chapters {
            chaptersByID[chapter.id] = chapter
            for scene in chapter.scenes {
                scenesByID[scene.id] = scene
                chapterOfScene[scene.id] = chapter.id
            }
        }
        self.chaptersByID = chaptersByID
        self.scenesByID = scenesByID

        var speakers: [String: Speaker] = [:]
        for character in package.characters {
            speakers[character.speakerID] = Speaker(id: character.speakerID, name: character.name, portrait: Self.image(character.portrait))
        }
        speakersByID = speakers

        var headings: [String: String] = [:]
        var readingPages: [String: V1.ReadingPage] = [:]
        for page in package.layout.readingMatterPages {
            readingPages[page.id] = page
            for heading in page.headings { headings[heading.textUnitID] = heading.heading }
        }

        var unitsByID: [String: Unit] = [:]
        var unitsByScene: [String: [Unit]] = [:]
        for unit in package.textUnits.sorted(by: { $0.sequence < $1.sequence }) {
            guard let entry = unit.byLanguage[target] else { continue }
            let translation = native == target ? nil : unit.byLanguage[native]?.text
            let resolved = Unit(
                id: unit.id, chapterID: unit.chapterID, sceneID: unit.sceneID, kind: unit.kind,
                text: entry.text,
                translation: (translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : translation,
                tokens: entry.tokens ?? [],
                speaker: unit.speakerID.flatMap { speakers[$0] },
                paragraphStart: unit.paragraphStart,
                heading: headings[unit.id],
                contentHash: unit.contentHash
            )
            unitsByID[unit.id] = resolved
            unitsByScene[unit.sceneID, default: []].append(resolved)
        }
        self.unitsByID = unitsByID

        var words: [String: [String: WordMatch]] = [:]
        for entry in package.learningManifest.vocabulary where entry.languageCode == target {
            for occurrence in entry.occurrences where unitsByID[occurrence.textUnitID] != nil {
                if words[occurrence.textUnitID]?[occurrence.tokenID] == nil {
                    words[occurrence.textUnitID, default: [:]][occurrence.tokenID] = WordMatch(entry: entry, occurrence: occurrence)
                }
            }
        }
        vocabularyByToken = words

        var panels: [String: [V1.Panel]] = [:]
        for page in package.layout.geometry.pages {
            for canvas in page.canvases {
                for panel in canvas.panels { panels[panel.sceneID, default: []].append(panel) }
            }
        }
        panelsByScene = panels

        var pages: [Page] = []
        var seenChapters = Set<String>()
        var seenPages = Set<String>()
        func append(id: String, kind: PageKind, chapter: V1.Chapter, scene: V1.Scene, title: String, titleTranslation: String?, units: [Unit]) {
            guard !units.isEmpty, seenPages.insert(id).inserted else { return }
            let image = Self.resolveImage(panel: panels[scene.id]?.first, scene: scene, chapter: chapter, cover: cover)
            pages.append(Page(
                id: id, kind: kind, chapterID: chapter.id, sceneID: scene.id, chapterTitle: chapter.title,
                title: title, titleTranslation: titleTranslation,
                startsChapter: seenChapters.insert(chapter.id).inserted,
                image: image, units: units, paragraphs: Self.paragraphs(units)
            ))
        }
        for entry in package.layout.spine {
            switch entry.kind {
            case .cover, .vocabulary, .quiz:
                continue
            case .readingMatter:
                guard let reading = entry.readingPageID.flatMap({ readingPages[$0] }),
                      let chapter = chaptersByID[reading.chapterID], let scene = scenesByID[reading.sceneID] else { continue }
                append(id: reading.id, kind: reading.placement == .beforeChapters ? .frontMatter : .backMatter,
                       chapter: chapter, scene: scene, title: reading.title, titleTranslation: nil,
                       units: reading.textUnitIDs.compactMap { unitsByID[$0] })
            case .chapterIntro, .scene:
                guard let chapterID = entry.chapterID ?? entry.sceneID.flatMap({ chapterOfScene[$0] }),
                      let chapter = chaptersByID[chapterID] else { continue }
                let isIntro = entry.kind == .chapterIntro
                let scenes: [V1.Scene]
                if let sceneID = entry.sceneID {
                    scenes = scenesByID[sceneID].map { [$0] } ?? []
                } else {
                    scenes = chapter.scenes.filter { ($0.sceneType == .chapterIntro) == isIntro }
                }
                for scene in scenes {
                    let units = unitsByScene[scene.id] ?? []
                    if isIntro {
                        let translated = native == target ? nil : chapter.introTitles?[native]
                        append(id: scene.id, kind: .chapterIntro, chapter: chapter, scene: scene,
                               title: chapter.introTitles?[target] ?? scene.title, titleTranslation: translated, units: units)
                    } else {
                        let kind: PageKind
                        switch chapter.chapterType {
                        case .prologue: kind = .prologue
                        case .epilogue: kind = .epilogue
                        case .frontMatter: kind = .frontMatter
                        case .backMatter: kind = .backMatter
                        case .chapter: kind = .scene
                        }
                        append(id: scene.id, kind: kind, chapter: chapter, scene: scene, title: scene.title, titleTranslation: nil, units: units)
                    }
                }
            }
        }
        self.pages = pages

        var assets: [String: V1.AudioAsset] = [:]
        for asset in package.audioManifest.assets { assets[asset.id] = asset }
        assetsByID = assets
        var clips: [String: V1.SpokenUnit] = [:]
        for clip in package.audioManifest.spokenUnits where clip.languageCode == target {
            for id in clip.textUnitIDs where clips[id] == nil { clips[id] = clip }
        }
        clipsByUnit = clips
        playback = PublishedStoryPlaybackPlan(manifest: package.audioManifest, language: target, pages: pages, chapters: chaptersByID)
        episodes = PublishedStoryEpisodePlan(package: package, pages: pages)
    }

    // MARK: Lookup

    func chapter(_ id: String) -> V1.Chapter? { chaptersByID[id] }
    func scene(_ id: String) -> V1.Scene? { scenesByID[id] }
    func unit(_ id: String) -> Unit? { unitsByID[id] }
    func speaker(_ id: String) -> Speaker? { speakersByID[id] }
    func units(inScene id: String) -> [Unit] { pages.filter { $0.sceneID == id }.flatMap(\.units) }
    func panels(inScene id: String) -> [V1.Panel] { panelsByScene[id] ?? [] }
    func clip(forUnit id: String) -> V1.SpokenUnit? { clipsByUnit[id] }

    /// The tokens of a unit that have a published vocabulary entry. Only these words are tappable.
    func words(inUnit id: String) -> [String: WordMatch] { vocabularyByToken[id] ?? [:] }
    func word(forToken tokenID: String, inUnit unitID: String) -> WordMatch? { vocabularyByToken[unitID]?[tokenID] }
    func spokenUnit(_ id: String) -> V1.SpokenUnit? {
        package.audioManifest.spokenUnits.first { $0.id == id && $0.languageCode == targetLanguage }
    }
    func asset(_ id: String) -> V1.AudioAsset? { assetsByID[id] }

    /// Reading order of text units on the story pages, used to pick a lemma's first occurrence.
    func readingOrder(ofUnit id: String) -> Int {
        var index = 0
        for page in pages {
            for unit in page.units {
                if unit.id == id { return index }
                index += 1
            }
        }
        return Int.max
    }

    /// Panel or scene image, then the chapter image, then the cover.
    func image(forPanel panel: V1.Panel) -> Image? {
        Self.resolveImage(panel: panel, scene: scenesByID[panel.sceneID], chapter: chaptersByID[panel.chapterID], cover: cover)
    }

    func image(forScene id: String) -> Image? {
        guard let chapter = chapters.first(where: { $0.scenes.contains { $0.id == id } }) else { return cover }
        return Self.resolveImage(panel: panelsByScene[id]?.first, scene: scenesByID[id], chapter: chapter, cover: cover)
    }

    /// The range of a token inside its unit's target-language text.
    func range(ofToken tokenID: String, inUnit unitID: String) -> Range<String.Index>? {
        guard let unit = unitsByID[unitID], let token = unit.tokens.first(where: { $0.id == tokenID }) else { return nil }
        return CodePointRange.range(in: unit.text, start: token.characterStart, end: token.characterEnd)
    }

    // MARK: Building

    private static func image(_ ref: V1.ImageRef?) -> Image? {
        image(path: ref?.storagePath, alt: ref?.alt)
    }

    private static func image(path: String?, alt: String?) -> Image? {
        guard let path, !path.isEmpty else { return nil }
        return Image(storagePath: path, alt: alt)
    }

    private static func resolveImage(panel: V1.Panel?, scene: V1.Scene?, chapter: V1.Chapter?, cover: Image?) -> Image? {
        image(panel?.image) ?? image(scene?.image) ?? image(chapter?.image) ?? cover
    }

    /// Joins units into paragraphs. Dialogue and headed entries stand on their own line.
    static func paragraphs(_ units: [Unit]) -> [Paragraph] {
        var groups: [[Unit]] = []
        for unit in units {
            if let previous = groups.last?.last,
               !unit.paragraphStart, unit.heading == nil,
               unit.kind != .dialogueTurn, previous.kind != .dialogueTurn {
                groups[groups.count - 1].append(unit)
            } else {
                groups.append([unit])
            }
        }
        return groups.map(Paragraph.init)
    }
}
