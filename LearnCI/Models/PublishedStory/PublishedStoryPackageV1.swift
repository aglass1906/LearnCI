import Foundation

// Codable models for PublishedStoryPackageV1, following
// schemas/published-story/v1/schema.json in LearnCI_Contracts.
// Unknown keys are ignored so optional additions stay readable.

nonisolated enum PublishedStoryV1 {
    nonisolated enum StoryType: String, Codable, Sendable, CaseIterable {
        case storyBook = "story_book"
        case audioStory = "audio_story"
        case interactiveStory = "interactive_story"
        case comicBook = "comic_book"
        case pictureBook = "picture_book"
        case dialogueStory = "dialogue_story"
    }

    nonisolated enum AudioStyle: String, Codable, Sendable, CaseIterable {
        case single
        case dramatized
    }

    nonisolated enum TextUnitKind: String, Codable, Sendable, CaseIterable {
        case dialogueTurn = "dialogue_turn"
        case narrationSentence = "narration_sentence"
        case narrationSegment = "narration_segment"
        case caption
        case chapterIntro = "chapter_intro"
        case readingMatter = "reading_matter"
    }

    nonisolated enum SpokenUnitKind: String, Codable, Sendable, CaseIterable {
        case speakerTurn = "speaker_turn"
        case narrationSentence = "narration_sentence"
        case narrationSegment = "narration_segment"
        case chapterIntro = "chapter_intro"
        case readingMatter = "reading_matter"
    }

    nonisolated enum StoryLineageOrigin: String, Codable, Sendable, CaseIterable {
        case curated
        case remix
        case personalizedFromLearning = "personalized_from_learning"
        case fullyCustom = "fully_custom"
    }

    nonisolated struct Package: Codable, Sendable, Equatable {
        var publishedFormatVersion: Int
        var storyID: String
        var contentRevision: Int
        var contentHash: String
        var publishedAt: String
        var metadata: StoryMetadata
        var chapters: [Chapter]
        var characters: [StoryCharacter]
        var textUnits: [TextUnit]
        var layout: Layout
        var audioManifest: AudioManifest
        var podcast: Podcast
        var learningManifest: LearningManifest
        var lineage: StoryLineage

        enum CodingKeys: String, CodingKey {
            case publishedFormatVersion = "published_format_version"
            case storyID = "story_id"
            case contentRevision = "content_revision"
            case contentHash = "content_hash"
            case publishedAt = "published_at"
            case metadata
            case chapters
            case characters
            case textUnits = "text_units"
            case layout
            case audioManifest = "audio_manifest"
            case podcast
            case learningManifest = "learning_manifest"
            case lineage
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(publishedFormatVersion == 1, "Package.published_format_version")
            try PublishedStoryCheck.require(PublishedStoryCheck.matches(storyID, #"^[0-9a-fA-F-]+$|^story_[a-zA-Z0-9_-]+$"#), "Package.story_id")
            try PublishedStoryCheck.require(contentRevision >= 1, "Package.content_revision")
            try PublishedStoryCheck.require(PublishedStoryCheck.matches(contentHash, #"^sha256:[0-9a-f]{64}$"#), "Package.content_hash")
            try PublishedStoryCheck.require(PublishedStoryCheck.isDateTime(publishedAt), "Package.published_at")
            for item in chapters { try item.validateStructure() }
            for item in textUnits { try item.validateStructure() }
            try layout.validateStructure()
            try audioManifest.validateStructure()
            try podcast.validateStructure()
            try learningManifest.validateStructure()
        }
    }

    nonisolated struct ImageRef: Codable, Sendable, Equatable {
        var url: String? 
        var storagePath: String? 
        var alt: String? 

        enum CodingKeys: String, CodingKey {
            case url
            case storagePath = "storage_path"
            case alt
        }
    }

    nonisolated struct StoryMetadata: Codable, Sendable, Equatable {
        var title: String
        var description: String? 
        var targetLanguage: String
        var nativeLanguage: String
        var level: String? 
        var storyType: StoryType
        var audioStyle: AudioStyle
        var titlesByLanguage: [String: String]? 
        var coverArtURL: String? 
        var coverArtPath: String? 

        enum CodingKeys: String, CodingKey {
            case title
            case description
            case targetLanguage = "target_language"
            case nativeLanguage = "native_language"
            case level
            case storyType = "story_type"
            case audioStyle = "audio_style"
            case titlesByLanguage = "titles_by_language"
            case coverArtURL = "cover_art_url"
            case coverArtPath = "cover_art_path"
        }
    }

    nonisolated struct Chapter: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum ChapterType: String, Codable, Sendable, CaseIterable {
            case chapter
            case prologue
            case epilogue
            case frontMatter = "front_matter"
            case backMatter = "back_matter"
        }

        var id: String
        var sequence: Int
        var chapterType: ChapterType
        var title: String
        var introTitles: [String: String]? 
        var image: ImageRef? 
        var scenes: [Scene]

        enum CodingKeys: String, CodingKey {
            case id
            case sequence
            case chapterType = "chapter_type"
            case title
            case introTitles = "intro_titles"
            case image
            case scenes
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(sequence >= 0, "Chapter.sequence")
            for item in scenes { try item.validateStructure() }
        }
    }

    nonisolated struct Scene: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum SceneType: String, Codable, Sendable, CaseIterable {
            case scene
            case chapterIntro = "chapter_intro"
            case readingMatter = "reading_matter"
        }

        var id: String
        var sequence: Int
        var sceneType: SceneType
        var title: String
        var image: ImageRef? 
        var replayHook: ReplayHook? 

        enum CodingKeys: String, CodingKey {
            case id
            case sequence
            case sceneType = "scene_type"
            case title
            case image
            case replayHook = "replay_hook"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(sequence >= 0, "Scene.sequence")
        }
    }

    nonisolated struct ReplayHook: Codable, Sendable, Equatable {
        var targetSceneID: String
        var targetTextUnitID: String? 
        var hints: [String: String]

        enum CodingKeys: String, CodingKey {
            case targetSceneID = "target_scene_id"
            case targetTextUnitID = "target_text_unit_id"
            case hints
        }
    }

    nonisolated struct StoryCharacter: Codable, Sendable, Equatable {
        var speakerID: String
        var name: String
        var portrait: ImageRef? 

        enum CodingKeys: String, CodingKey {
            case speakerID = "speaker_id"
            case name
            case portrait
        }
    }

    nonisolated struct Token: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var text: String
        var characterStart: Int
        var characterEnd: Int

        enum CodingKeys: String, CodingKey {
            case id
            case text
            case characterStart = "character_start"
            case characterEnd = "character_end"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(characterStart >= 0, "Token.character_start")
            try PublishedStoryCheck.require(characterEnd >= 0, "Token.character_end")
        }
    }

    nonisolated struct QuotedSpeech: Codable, Sendable, Equatable {
        var speakerID: String
        var characterStart: Int
        var characterEnd: Int

        enum CodingKeys: String, CodingKey {
            case speakerID = "speaker_id"
            case characterStart = "character_start"
            case characterEnd = "character_end"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(characterStart >= 0, "QuotedSpeech.character_start")
            try PublishedStoryCheck.require(characterEnd >= 0, "QuotedSpeech.character_end")
        }
    }

    nonisolated struct LocalizedTextEntry: Codable, Sendable, Equatable {
        var text: String
        var tokens: [Token]? 
        var quotedSpeech: [QuotedSpeech]? 

        enum CodingKeys: String, CodingKey {
            case text
            case tokens
            case quotedSpeech = "quoted_speech"
        }

        func validateStructure() throws {
            if let value = tokens { for item in value { try item.validateStructure() } }
            if let value = quotedSpeech { for item in value { try item.validateStructure() } }
        }
    }

    nonisolated struct Twist: Codable, Sendable, Equatable {
        var ahHa: Bool
        var ahHaHints: [String: String]

        enum CodingKeys: String, CodingKey {
            case ahHa = "ah_ha"
            case ahHaHints = "ah_ha_hints"
        }
    }

    nonisolated struct TextUnit: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var chapterID: String
        var sceneID: String
        var sequence: Int
        var kind: TextUnitKind
        var speakerID: String? 
        var byLanguage: [String: LocalizedTextEntry]
        var contentHash: String
        var paragraphStart: Bool
        var deliveryCue: String? 
        var tone: String? 
        var twist: Twist? 

        enum CodingKeys: String, CodingKey {
            case id
            case chapterID = "chapter_id"
            case sceneID = "scene_id"
            case sequence
            case kind
            case speakerID = "speaker_id"
            case byLanguage = "by_language"
            case contentHash = "content_hash"
            case paragraphStart = "paragraph_start"
            case deliveryCue = "delivery_cue"
            case tone
            case twist
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(id.hasPrefix("tu_"), "TextUnit.id")
            try PublishedStoryCheck.require(sequence >= 0, "TextUnit.sequence")
            for item in byLanguage.values { try item.validateStructure() }
        }
    }

    nonisolated struct Layout: Codable, Sendable, Equatable {
        var version: Int
        var reader: ReaderSettings
        var spine: [SpineEntry]
        var geometry: Geometry
        var readingMatterPages: [ReadingPage]

        enum CodingKeys: String, CodingKey {
            case version
            case reader
            case spine
            case geometry
            case readingMatterPages
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(version == 2, "Layout.version")
            try reader.validateStructure()
        }
    }

    nonisolated struct ReaderSettings: Codable, Sendable, Equatable {
        var storyType: StoryType
        var margin: Double? 
        var font: String? 
        var headingStyle: String? 
        var sceneBreaks: String? 
        var bodyFontSize: Double? 
        var lineHeight: Double? 
        var panelsPerPage: Int? 

        enum CodingKeys: String, CodingKey {
            case storyType
            case margin
            case font
            case headingStyle = "heading_style"
            case sceneBreaks = "scene_breaks"
            case bodyFontSize = "body_font_size"
            case lineHeight = "line_height"
            case panelsPerPage = "panels_per_page"
        }

        func validateStructure() throws {
            if let value = panelsPerPage { try PublishedStoryCheck.require(value >= 0, "ReaderSettings.panels_per_page") }
        }
    }

    nonisolated struct SpineEntry: Codable, Sendable, Equatable {
        nonisolated enum Kind: String, Codable, Sendable, CaseIterable {
            case cover
            case readingMatter = "reading_matter"
            case chapterIntro = "chapter_intro"
            case scene
            case vocabulary
            case quiz
        }

        var kind: Kind
        var chapterID: String? 
        var sceneID: String? 
        var readingPageID: String? 

        enum CodingKeys: String, CodingKey {
            case kind
            case chapterID = "chapter_id"
            case sceneID = "scene_id"
            case readingPageID = "reading_page_id"
        }
    }

    nonisolated struct Geometry: Codable, Sendable, Equatable {
        var pages: [LayoutPage]

        enum CodingKeys: String, CodingKey {
            case pages
        }
    }

    nonisolated struct LayoutPage: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var canvases: [Canvas]

        enum CodingKeys: String, CodingKey {
            case id
            case canvases
        }
    }

    nonisolated struct Canvas: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var panels: [Panel]

        enum CodingKeys: String, CodingKey {
            case id
            case panels
        }
    }

    nonisolated struct Panel: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum Crop: String, Codable, Sendable, CaseIterable {
            case full
            case topLeft
            case topRight
            case bottomLeft
            case bottomRight
            case topHalf
            case bottomHalf
        }

        var id: String
        var chapterID: String
        var sceneID: String
        var textUnitIDs: [String]
        var image: ImageRef? 
        var crop: Crop? 

        enum CodingKeys: String, CodingKey {
            case id
            case chapterID = "chapter_id"
            case sceneID = "scene_id"
            case textUnitIDs = "text_unit_ids"
            case image
            case crop
        }
    }

    nonisolated struct ReadingPage: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum Placement: String, Codable, Sendable, CaseIterable {
            case beforeChapters
            case afterChapters
        }

        nonisolated enum Kind: String, Codable, Sendable, CaseIterable {
            case prose
            case characters
            case glossary
        }

        var id: String
        var placement: Placement
        var kind: Kind
        var title: String
        var chapterID: String
        var sceneID: String
        var textUnitIDs: [String]
        var headings: [ReadingHeading]

        enum CodingKeys: String, CodingKey {
            case id
            case placement
            case kind
            case title
            case chapterID = "chapter_id"
            case sceneID = "scene_id"
            case textUnitIDs = "text_unit_ids"
            case headings
        }
    }

    nonisolated struct ReadingHeading: Codable, Sendable, Equatable {
        var textUnitID: String
        var heading: String

        enum CodingKeys: String, CodingKey {
            case textUnitID = "text_unit_id"
            case heading
        }
    }

    nonisolated struct WordTiming: Codable, Sendable, Equatable {
        var tokenID: String
        var textUnitID: String
        var text: String
        var characterStart: Int? 
        var characterEnd: Int? 
        var startMs: Int
        var endMs: Int

        enum CodingKeys: String, CodingKey {
            case tokenID = "token_id"
            case textUnitID = "text_unit_id"
            case text
            case characterStart = "character_start"
            case characterEnd = "character_end"
            case startMs = "start_ms"
            case endMs = "end_ms"
        }

        func validateStructure() throws {
            if let value = characterStart { try PublishedStoryCheck.require(value >= 0, "WordTiming.character_start") }
            if let value = characterEnd { try PublishedStoryCheck.require(value >= 0, "WordTiming.character_end") }
            try PublishedStoryCheck.require(startMs >= 0, "WordTiming.start_ms")
            try PublishedStoryCheck.require(endMs >= 0, "WordTiming.end_ms")
        }
    }

    nonisolated struct SpokenUnit: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var kind: SpokenUnitKind
        var textUnitIDs: [String]
        var languageCode: String
        var speakerID: String? 
        var voiceID: String? 
        var audioAssetID: String
        var durationMs: Int
        var wordTimings: [WordTiming]

        enum CodingKeys: String, CodingKey {
            case id
            case kind
            case textUnitIDs = "text_unit_ids"
            case languageCode = "language_code"
            case speakerID = "speaker_id"
            case voiceID = "voice_id"
            case audioAssetID = "audio_asset_id"
            case durationMs = "duration_ms"
            case wordTimings = "word_timings"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(id.hasPrefix("su_"), "SpokenUnit.id")
            try PublishedStoryCheck.require(textUnitIDs.count >= 1, "SpokenUnit.text_unit_ids")
            try PublishedStoryCheck.require(durationMs >= 0, "SpokenUnit.duration_ms")
            for item in wordTimings { try item.validateStructure() }
        }
    }

    nonisolated struct AudioAsset: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var storagePath: String
        var contentHash: String
        var durationMs: Int
        var mediaType: String? 
        var byteSize: Int? 
        var provider: String? 
        var model: String? 

        enum CodingKeys: String, CodingKey {
            case id
            case storagePath = "storage_path"
            case contentHash = "content_hash"
            case durationMs = "duration_ms"
            case mediaType = "media_type"
            case byteSize = "byte_size"
            case provider
            case model
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(id.hasPrefix("aud_"), "AudioAsset.id")
            try PublishedStoryCheck.require(durationMs >= 0, "AudioAsset.duration_ms")
            if let value = byteSize { try PublishedStoryCheck.require(value >= 0, "AudioAsset.byte_size") }
        }
    }

    nonisolated struct SoundCue: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum Placement: String, Codable, Sendable, CaseIterable {
            case before
            case after
        }

        var id: String
        var description: String
        var anchorTextUnitID: String
        var placement: Placement
        var audioAssetID: String
        var volume: Double

        enum CodingKeys: String, CodingKey {
            case id
            case description
            case anchorTextUnitID = "anchor_text_unit_id"
            case placement
            case audioAssetID = "audio_asset_id"
            case volume
        }
    }

    nonisolated struct AudioOffset: Codable, Sendable, Equatable {
        var spokenUnitID: String
        var startMs: Int
        var endMs: Int

        enum CodingKeys: String, CodingKey {
            case spokenUnitID = "spoken_unit_id"
            case startMs = "start_ms"
            case endMs = "end_ms"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(startMs >= 0, "AudioOffset.start_ms")
            try PublishedStoryCheck.require(endMs >= 0, "AudioOffset.end_ms")
        }
    }

    nonisolated struct AudioTrack: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var chapterID: String
        var sceneID: String? 
        var languageCode: String
        var audioAssetID: String
        var durationMs: Int
        var offsets: [AudioOffset]

        enum CodingKeys: String, CodingKey {
            case id
            case chapterID = "chapter_id"
            case sceneID = "scene_id"
            case languageCode = "language_code"
            case audioAssetID = "audio_asset_id"
            case durationMs = "duration_ms"
            case offsets
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(durationMs >= 0, "AudioTrack.duration_ms")
            for item in offsets { try item.validateStructure() }
        }
    }

    nonisolated struct AudioManifest: Codable, Sendable, Equatable {
        var spokenUnits: [SpokenUnit]
        var assets: [AudioAsset]
        var soundCues: [SoundCue]
        var sceneTracks: [AudioTrack]
        var introTracks: [AudioTrack]
        var chapterTracks: [AudioTrack]

        enum CodingKeys: String, CodingKey {
            case spokenUnits = "spoken_units"
            case assets
            case soundCues = "sound_cues"
            case sceneTracks = "scene_tracks"
            case introTracks = "intro_tracks"
            case chapterTracks = "chapter_tracks"
        }

        func validateStructure() throws {
            for item in spokenUnits { try item.validateStructure() }
            for item in assets { try item.validateStructure() }
            for item in sceneTracks { try item.validateStructure() }
            for item in introTracks { try item.validateStructure() }
            for item in chapterTracks { try item.validateStructure() }
        }
    }

    nonisolated struct Podcast: Codable, Sendable, Equatable {
        var title: String
        var description: String? 
        var languageCode: String
        var episodes: [PodcastEpisode]

        enum CodingKeys: String, CodingKey {
            case title
            case description
            case languageCode = "language_code"
            case episodes
        }

        func validateStructure() throws {
            for item in episodes { try item.validateStructure() }
        }
    }

    nonisolated struct PodcastEpisode: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum Kind: String, Codable, Sendable, CaseIterable {
            case chapterIntro = "chapter_intro"
            case chapter
            case prologue
            case epilogue
            case readingMatter = "reading_matter"
        }

        var id: String
        var title: String
        var chapterID: String
        var kind: Kind
        var textUnitIDs: [String]
        var audioAssetIDs: [String]
        var durationMs: Int

        enum CodingKeys: String, CodingKey {
            case id
            case title
            case chapterID = "chapter_id"
            case kind
            case textUnitIDs = "text_unit_ids"
            case audioAssetIDs = "audio_asset_ids"
            case durationMs = "duration_ms"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(durationMs >= 0, "PodcastEpisode.duration_ms")
        }
    }

    nonisolated struct VocabularyOccurrence: Codable, Sendable, Equatable {
        var textUnitID: String
        var tokenID: String
        var characterStart: Int? 
        var characterEnd: Int? 

        enum CodingKeys: String, CodingKey {
            case textUnitID = "text_unit_id"
            case tokenID = "token_id"
            case characterStart = "character_start"
            case characterEnd = "character_end"
        }

        func validateStructure() throws {
            if let value = characterStart { try PublishedStoryCheck.require(value >= 0, "VocabularyOccurrence.character_start") }
            if let value = characterEnd { try PublishedStoryCheck.require(value >= 0, "VocabularyOccurrence.character_end") }
        }
    }

    nonisolated struct VocabularyEntry: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var chapterID: String
        var languageCode: String
        var lemma: String
        var translation: String? 
        var translationLanguage: String? 
        var partOfSpeech: String? 
        var estimatedCefr: String? 
        var examples: [String]
        var occurrences: [VocabularyOccurrence]

        enum CodingKeys: String, CodingKey {
            case id
            case chapterID = "chapter_id"
            case languageCode = "language_code"
            case lemma
            case translation
            case translationLanguage = "translation_language"
            case partOfSpeech = "part_of_speech"
            case estimatedCefr = "estimated_cefr"
            case examples
            case occurrences
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(id.hasPrefix("voc_"), "VocabularyEntry.id")
            for item in occurrences { try item.validateStructure() }
        }
    }

    nonisolated struct VocabularyNote: Codable, Sendable, Equatable {
        var chapterID: String
        var languageCode: String
        var text: String

        enum CodingKeys: String, CodingKey {
            case chapterID = "chapter_id"
            case languageCode = "language_code"
            case text
        }
    }

    nonisolated struct QuestionText: Codable, Sendable, Equatable {
        var prompt: String
        var options: [String]
        var explanation: String? 

        enum CodingKeys: String, CodingKey {
            case prompt
            case options
            case explanation
        }
    }

    nonisolated struct ComprehensionQuestion: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var chapterID: String
        var prompt: String
        var options: [String]
        var correctIndex: Int
        var explanation: String? 
        var byLanguage: [String: QuestionText]

        enum CodingKeys: String, CodingKey {
            case id
            case chapterID = "chapter_id"
            case prompt
            case options
            case correctIndex = "correct_index"
            case explanation
            case byLanguage = "by_language"
        }

        func validateStructure() throws {
            try PublishedStoryCheck.require(options.count >= 2, "ComprehensionQuestion.options")
            try PublishedStoryCheck.require(correctIndex >= 0, "ComprehensionQuestion.correct_index")
        }
    }

    nonisolated struct GrammarOccurrence: Codable, Sendable, Equatable, Identifiable {
        nonisolated enum Kind: String, Codable, Sendable, CaseIterable {
            case tense
            case phrase
        }

        var id: String
        var kind: Kind
        var label: String
        var textUnitID: String
        var languageCode: String
        var tokenIDs: [String]

        enum CodingKeys: String, CodingKey {
            case id
            case kind
            case label
            case textUnitID = "text_unit_id"
            case languageCode = "language_code"
            case tokenIDs = "token_ids"
        }
    }

    nonisolated struct Cloze: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var textUnitID: String
        var languageCode: String
        var vocabularyID: String? 
        var tokenIDs: [String]
        var answer: String
        var distractors: [String]

        enum CodingKeys: String, CodingKey {
            case id
            case textUnitID = "text_unit_id"
            case languageCode = "language_code"
            case vocabularyID = "vocabulary_id"
            case tokenIDs = "token_ids"
            case answer
            case distractors
        }
    }

    nonisolated struct LanguageCapabilities: Codable, Sendable, Equatable {
        var story: [String]
        var textUnits: [String: [String]]

        enum CodingKeys: String, CodingKey {
            case story
            case textUnits = "text_units"
        }
    }

    nonisolated struct LearningCapabilities: Codable, Sendable, Equatable {
        var story: [String]
        var textUnits: [String: [String]]? 
        var byLanguage: [String: LanguageCapabilities]

        enum CodingKeys: String, CodingKey {
            case story
            case textUnits = "text_units"
            case byLanguage = "by_language"
        }
    }

    nonisolated struct LearningManifest: Codable, Sendable, Equatable {
        var vocabulary: [VocabularyEntry]
        var vocabularyNotes: [VocabularyNote]
        var questions: [ComprehensionQuestion]
        var grammar: [GrammarOccurrence]
        var cloze: [Cloze]
        var capabilities: LearningCapabilities

        enum CodingKeys: String, CodingKey {
            case vocabulary
            case vocabularyNotes = "vocabulary_notes"
            case questions
            case grammar
            case cloze
            case capabilities
        }

        func validateStructure() throws {
            for item in vocabulary { try item.validateStructure() }
            for item in questions { try item.validateStructure() }
        }
    }

    nonisolated struct StoryLineage: Codable, Sendable, Equatable {
        var origin: StoryLineageOrigin
        var rootStoryID: String
        var parentStoryID: String? 
        var parentRevision: Int? 
        var remixSpecID: String? 
        var inheritedArtifactIDs: [String]? 

        enum CodingKeys: String, CodingKey {
            case origin
            case rootStoryID = "root_story_id"
            case parentStoryID = "parent_story_id"
            case parentRevision = "parent_revision"
            case remixSpecID = "remix_spec_id"
            case inheritedArtifactIDs = "inherited_artifact_ids"
        }
    }
}
