import Foundation

/// Why a published story cannot be opened. Payloads carry field or rule names only,
/// never story content, so they are safe to log.
nonisolated enum PublishedStoryError: Error, Equatable, Sendable {
    case unavailable
    case missingPackage
    case unsupportedVersion(Int)
    case invalidPackage(String)
    case network

    var kind: String {
        switch self {
        case .unavailable: return "unavailable"
        case .missingPackage: return "missing_package"
        case .unsupportedVersion: return "unsupported_version"
        case .invalidPackage: return "invalid_package"
        case .network: return "network"
        }
    }

    var logDetail: String {
        switch self {
        case .unsupportedVersion(let version): return "\(kind)(\(version))"
        case .invalidPackage(let rule): return "\(kind)(\(rule))"
        default: return kind
        }
    }
}

nonisolated enum PublishedStoryCheck {
    static func require(_ condition: Bool, _ rule: String) throws {
        guard condition else { throw PublishedStoryError.invalidPackage(rule) }
    }

    static func matches(_ value: String, _ pattern: String) -> Bool {
        guard let range = value.range(of: pattern, options: .regularExpression) else { return false }
        return range == value.startIndex..<value.endIndex
    }

    static func isDateTime(_ value: String) -> Bool {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value)) != nil
            || (try? Date.ISO8601FormatStyle().parse(value)) != nil
    }
}

/// Converts the contract's zero-based, end-exclusive Unicode code-point offsets.
nonisolated enum CodePointRange {
    static func range(in text: String, start: Int, end: Int) -> Range<String.Index>? {
        guard start >= 0, end > start else { return nil }
        let scalars = text.unicodeScalars
        guard let lower = scalars.index(scalars.startIndex, offsetBy: start, limitedBy: scalars.endIndex),
              let upper = scalars.index(lower, offsetBy: end - start, limitedBy: scalars.endIndex) else { return nil }
        return lower..<upper
    }

    static func substring(of text: String, start: Int, end: Int) -> String? {
        range(in: text, start: start, end: end).map { String(text.unicodeScalars[$0]) }
    }
}

/// Decodes and validates `PublishedStoryPackageV1`, mirroring
/// `scripts/package-validation.js` in LearnCI_Contracts.
nonisolated enum PublishedStoryValidator {
    static let supportedVersion = 1

    private struct Envelope: Decodable {
        let published_format_version: Int
    }

    static func decode(_ data: Data?) throws -> PublishedStoryV1.Package {
        guard let data, !data.isEmpty else { throw PublishedStoryError.missingPackage }
        let decoder = JSONDecoder()
        let version: Int
        do {
            version = try decoder.decode(Envelope.self, from: data).published_format_version
        } catch {
            throw PublishedStoryError.invalidPackage("published_format_version")
        }
        guard version == supportedVersion else { throw PublishedStoryError.unsupportedVersion(version) }

        let package: PublishedStoryV1.Package
        do {
            package = try decoder.decode(PublishedStoryV1.Package.self, from: data)
        } catch let error as DecodingError {
            throw PublishedStoryError.invalidPackage(describe(error))
        } catch {
            throw PublishedStoryError.invalidPackage("decoding")
        }
        try validate(package)
        return package
    }

    /// Names the failing field without including any decoded value.
    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .keyNotFound(let key, _): return "missing \(key.stringValue)"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            return "invalid \(context.codingPath.last?.stringValue ?? "root")"
        @unknown default: return "decoding"
        }
    }

    private static func check(_ condition: Bool, _ rule: String) throws {
        try PublishedStoryCheck.require(condition, rule)
    }

    private static func index<T>(_ items: [T], _ rule: String, _ key: (T) -> String) throws -> [String: T] {
        var map: [String: T] = [:]
        map.reserveCapacity(items.count)
        for item in items {
            let id = key(item)
            try check(map[id] == nil, "duplicate \(rule)")
            map[id] = item
        }
        return map
    }

    static func validate(_ p: PublishedStoryV1.Package) throws {
        try p.validateStructure()
        let target = p.metadata.targetLanguage

        let chapters = try index(p.chapters, "chapter") { $0.id }
        let scenes = try index(p.chapters.flatMap(\.scenes), "scene") { $0.id }
        var sceneChapters: [String: String] = [:]
        for chapter in p.chapters {
            for scene in chapter.scenes { sceneChapters[scene.id] = chapter.id }
        }
        let units = try index(p.textUnits, "text unit") { $0.id }
        let characters = try index(p.characters, "character") { $0.speakerID }
        let assets = try index(p.audioManifest.assets, "audio asset") { $0.id }
        let spoken = try index(p.audioManifest.spokenUnits, "spoken unit") { $0.id }
        let vocabulary = try index(p.learningManifest.vocabulary, "vocabulary") { $0.id }
        _ = try index(p.learningManifest.questions, "question") { $0.id }
        _ = try index(p.learningManifest.cloze, "cloze") { $0.id }
        _ = try index(p.learningManifest.grammar, "grammar") { $0.id }
        _ = try index(p.podcast.episodes, "podcast episode") { $0.id }

        func localized(_ id: String, _ language: String) -> PublishedStoryV1.LocalizedTextEntry? {
            units[id]?.byLanguage[language]
        }
        func speaker(_ id: String?, _ rule: String) throws {
            if let id { try check(characters[id] != nil, rule) }
        }
        func validRange(_ count: Int, _ start: Int, _ end: Int) -> Bool {
            start >= 0 && end > start && end <= count
        }

        try check(p.layout.reader.storyType == p.metadata.storyType, "layout story type")
        try check(p.podcast.languageCode == target, "podcast language")

        var tokens: [String: [String: [String: PublishedStoryV1.Token]]] = [:]
        for unit in p.textUnits {
            try check(sceneChapters[unit.sceneID] == unit.chapterID, "text unit scene")
            try check(unit.byLanguage[target] != nil, "text unit target language")
            try speaker(unit.speakerID, "text unit speaker")
            if unit.kind == .dialogueTurn {
                try check(!(unit.speakerID ?? "").isEmpty, "dialogue speaker")
            } else {
                try check(unit.speakerID == nil, "non-dialogue speaker")
            }
            for (language, entry) in unit.byLanguage {
                let scalars = Array(entry.text.unicodeScalars)
                tokens[unit.id, default: [:]][language] = try index(entry.tokens ?? [], "token") { $0.id }
                var previous = 0
                for token in entry.tokens ?? [] {
                    try check(validRange(scalars.count, token.characterStart, token.characterEnd)
                        && token.characterStart >= previous
                        && scalars[token.characterStart..<token.characterEnd].elementsEqual(token.text.unicodeScalars),
                        "token range")
                    previous = token.characterEnd
                }
                var quoteEnd = 0
                for quote in entry.quotedSpeech ?? [] {
                    try speaker(quote.speakerID, "quoted speech speaker")
                    try check(validRange(scalars.count, quote.characterStart, quote.characterEnd)
                        && quote.characterStart >= quoteEnd, "quoted speech range")
                    quoteEnd = quote.characterEnd
                }
            }
        }
        func token(_ unit: String, _ language: String, _ id: String) -> PublishedStoryV1.Token? {
            tokens[unit]?[language]?[id]
        }

        for scene in scenes.values {
            guard let hook = scene.replayHook else { continue }
            try check(scenes[hook.targetSceneID] != nil, "replay scene")
            if let unitID = hook.targetTextUnitID {
                try check(units[unitID]?.sceneID == hook.targetSceneID, "replay text unit")
            }
        }

        let reading = try index(p.layout.readingMatterPages, "reading page") { $0.id }
        for entry in p.layout.spine {
            if let chapterID = entry.chapterID { try check(chapters[chapterID] != nil, "spine chapter") }
            if let sceneID = entry.sceneID {
                try check(scenes[sceneID] != nil && (entry.chapterID == nil || sceneChapters[sceneID] == entry.chapterID), "spine scene")
            }
            if let pageID = entry.readingPageID { try check(reading[pageID] != nil, "spine reading page") }
        }
        func checkUnits(_ ids: [String], chapter: String, scene: String?, _ rule: String) throws {
            for id in ids {
                guard let unit = units[id] else { throw PublishedStoryError.invalidPackage(rule) }
                try check(unit.chapterID == chapter && (scene == nil || unit.sceneID == scene), rule)
            }
        }
        for page in reading.values {
            try check(sceneChapters[page.sceneID] == page.chapterID, "reading page scene")
            try checkUnits(page.textUnitIDs, chapter: page.chapterID, scene: page.sceneID, "reading page unit")
            for heading in page.headings {
                try check(page.textUnitIDs.contains(heading.textUnitID), "reading page heading")
            }
        }
        for page in p.layout.geometry.pages {
            for canvas in page.canvases {
                for panel in canvas.panels {
                    try check(sceneChapters[panel.sceneID] == panel.chapterID, "panel scene")
                    try checkUnits(panel.textUnitIDs, chapter: panel.chapterID, scene: panel.sceneID, "panel unit")
                }
            }
        }

        for item in spoken.values {
            try check(assets[item.audioAssetID] != nil, "spoken unit asset")
            try speaker(item.speakerID, "spoken unit speaker")
            for id in item.textUnitIDs { try check(localized(id, item.languageCode) != nil, "spoken unit text") }
            for timing in item.wordTimings {
                try check(item.textUnitIDs.contains(timing.textUnitID)
                    && token(timing.textUnitID, item.languageCode, timing.tokenID) != nil, "timing token")
                try check(timing.endMs >= timing.startMs, "timing range")
            }
        }
        let audio = p.audioManifest
        for track in audio.sceneTracks + audio.introTracks + audio.chapterTracks {
            try check(chapters[track.chapterID] != nil, "track chapter")
            if let sceneID = track.sceneID { try check(sceneChapters[sceneID] == track.chapterID, "track scene") }
            try check(assets[track.audioAssetID] != nil, "track asset")
            for offset in track.offsets {
                try check(spoken[offset.spokenUnitID] != nil, "track spoken unit")
                try check(offset.endMs >= offset.startMs, "track offset")
            }
        }
        for cue in audio.soundCues {
            try check(units[cue.anchorTextUnitID] != nil, "sound cue anchor")
            try check(assets[cue.audioAssetID] != nil, "sound cue asset")
        }
        for episode in p.podcast.episodes {
            try check(chapters[episode.chapterID] != nil, "podcast chapter")
            try checkUnits(episode.textUnitIDs, chapter: episode.chapterID, scene: nil, "podcast unit")
            for id in episode.audioAssetIDs { try check(assets[id] != nil, "podcast audio") }
        }

        let learning = p.learningManifest
        for word in learning.vocabulary {
            try check(chapters[word.chapterID] != nil, "vocabulary chapter")
            for occurrence in word.occurrences {
                guard let unit = units[occurrence.textUnitID],
                      let entry = unit.byLanguage[word.languageCode],
                      unit.chapterID == word.chapterID,
                      let found = token(unit.id, word.languageCode, occurrence.tokenID) else {
                    throw PublishedStoryError.invalidPackage("vocabulary occurrence")
                }
                if occurrence.characterStart != nil || occurrence.characterEnd != nil {
                    guard let start = occurrence.characterStart, let end = occurrence.characterEnd else {
                        throw PublishedStoryError.invalidPackage("vocabulary range")
                    }
                    try check(validRange(entry.text.unicodeScalars.count, start, end)
                        && found.characterStart < end && found.characterEnd > start, "vocabulary range")
                }
            }
        }
        for note in learning.vocabularyNotes { try check(chapters[note.chapterID] != nil, "vocabulary note chapter") }
        for question in learning.questions {
            try check(chapters[question.chapterID] != nil, "question chapter")
            try check(question.options.count >= 2 && question.options.indices.contains(question.correctIndex), "question answer")
            for text in question.byLanguage.values {
                try check(text.options.count == question.options.count, "question options")
            }
        }
        func checkLearning(_ unit: String, _ language: String, _ ids: [String]) throws {
            try check(localized(unit, language) != nil && !ids.isEmpty
                && ids.allSatisfy { token(unit, language, $0) != nil }, "learning tokens")
        }
        for item in learning.grammar { try checkLearning(item.textUnitID, item.languageCode, item.tokenIDs) }
        for item in learning.cloze {
            try checkLearning(item.textUnitID, item.languageCode, item.tokenIDs)
            if let id = item.vocabularyID { try check(vocabulary[id] != nil, "cloze vocabulary") }
        }
    }
}
