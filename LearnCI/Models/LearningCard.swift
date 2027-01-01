import Foundation


enum Language: String, Codable, CaseIterable, Identifiable, Hashable {
    case spanish = "es"
    case japanese = "ja"
    case korean = "ko"
    case french = "fr"
    case vietnamese = "vi"
    case english = "en"
    
    var id: String { self.rawValue }
    
    var flag: String {
        switch self {
        case .spanish: return "🇪🇸"
        case .japanese: return "🇯🇵"
        case .korean: return "🇰🇷"
        case .french: return "🇫🇷"
        case .vietnamese: return "🇻🇳"
        case .english: return "🇺🇸"
        }
    }
    
    var code: String { self.rawValue }

    /// Resolves a value from Supabase or legacy rows — ISO code (`fr`) or display name (`French`).
    static func fromStoredValue(_ value: String) -> Language {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .spanish }
        let lower = trimmed.lowercased()
        if let match = Language.allCases.first(where: { $0.rawValue.lowercased() == lower }) {
            return match
        }
        if let match = Language.allCases.first(where: { $0.displayName.lowercased() == lower }) {
            return match
        }
        return .spanish
    }

    /// ISO 639-1 code for any stored language string (code or display name).
    static func code(fromStoredValue value: String) -> String {
        fromStoredValue(value).code
    }
    
    var displayName: String {
        switch self {
        case .spanish: return "Spanish"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .french: return "French"
        case .vietnamese: return "Vietnamese"
        case .english: return "English"
        }
    }
    
    var greetingPrefix: String {
        switch self {
        case .spanish: return "¡Hola"
        case .japanese: return "こんにちは" // Konnichiwa
        case .korean: return "안녕하세요" // Annyeonghaseyo
        case .french: return "Bonjour"
        case .vietnamese: return "Xin chào"
        case .english: return "Hello"
        }
    }
}

enum LearningLevel: String, Codable, CaseIterable, Identifiable {
    case superBeginner = "Super Beginner"
    case beginner = "Beginner"
    case intermediate = "Intermediate"
    case advanced = "Advanced"
    
    var id: String { self.rawValue }
    
    var cerCode: String {
        let levelInt = LevelManager.shared.normalize(self)
        return LevelManager.shared.cefrCode(for: levelInt)
    }
}

enum CardType: String, Codable {
    case standard
    case intro
    case story
    case outro
}

/// Points a card back at the published story unit it was built from.
struct LearningCardSourceReference: Codable, Hashable, Sendable {
    var publishedStoryID: String
    var storyID: String
    var contentRevision: Int
    var languageCode: String
    var chapterID: String
    var sceneID: String
    var textUnitID: String
    var contentHash: String
    var tokenID: String?
    var vocabularyID: String?
    var spokenUnitID: String?

    enum CodingKeys: String, CodingKey {
        case publishedStoryID = "published_story_id"
        case storyID = "story_id"
        case contentRevision = "content_revision"
        case languageCode = "language_code"
        case chapterID = "chapter_id"
        case sceneID = "scene_id"
        case textUnitID = "text_unit_id"
        case contentHash = "content_hash"
        case tokenID = "token_id"
        case vocabularyID = "vocabulary_id"
        case spokenUnitID = "spoken_unit_id"
    }
}

/// A fill-in-the-blank exercise prepared from a published story's cloze entry. It lives in memory with the
/// deck and is never part of a deck file.
struct PreparedCloze: Hashable, Sendable {
    /// The sentence with the answer's token range replaced by a blank.
    var sentenceWithBlank: String
    var answer: String
    /// The published wrong answers, in published order. Never padded.
    var wrongAnswers: [String]
    /// The tokens the blank covers, used to time the isolated word.
    var answerTokenIDs: [String]
}

/// A Word Order exercise prepared from a published story's text unit. It lives in memory with the deck and is
/// never part of a deck file.
struct PreparedWordOrder: Hashable, Sendable {
    /// The sentence's token texts in their correct order.
    var tokens: [String]
    /// The original sentence, shown after a correct answer.
    var sentence: String
}

/// One round of Scene Ordering: consecutive scenes of a chapter. It lives in memory with the deck and is never
/// part of a deck file.
struct PreparedSceneOrder: Hashable, Sendable {
    struct Scene: Hashable, Sendable, Identifiable {
        var id: String
        var title: String
        var firstLine: String
        /// A downloaded picture in the deck's media folder; nil when the scene has none or it failed to download.
        var imageFile: String?
        /// The text unit the first line comes from, and the recording of it in the deck's media folder when the
        /// story has one and it downloaded.
        var firstLineUnitID: String?
        var audioFile: String?
    }

    var chapterTitle: String
    /// The scenes in their correct order.
    var scenes: [Scene]
}

struct LearningCard: Identifiable, Codable, Hashable {
    var id: String
    var wordTarget: String
    var wordNative: String
    var sentenceTarget: String
    var sentenceNative: String
    var audioWordFile: String?
    var audioSentenceFile: String?
    var mediaFile: String?
    
    // New Fields
    var type: CardType = .standard
    var order: Int = 0
    var usage: Set<String>? // e.g. ["story_only"]
    var tags: [String]? // e.g. ["Food", "Breakfast"]
    
    var isMastered: Bool?
    var sourceReference: LearningCardSourceReference?
    /// Set on story deck cards and saved study word cards, which follow the spaced review schedule. It is
    /// built in memory with the deck and is never part of a deck file.
    var reviewKey: ReviewKey?
    /// Story cards only: used to pick look-alike wrong answers.
    var partOfSpeech: String?
    var cefrLevel: String?
    /// Listening Challenge cards built from a story's cloze entries.
    var cloze: PreparedCloze?
    /// Word Order cards built from a story's text units.
    var wordOrder: PreparedWordOrder?
    /// Scene Ordering cards built from a story chapter's scenes.
    var sceneOrder: PreparedSceneOrder?
    
    var masteredState: Bool {
        get { isMastered ?? false }
        set { isMastered = newValue }
    }

    var isStoryCard: Bool { sourceReference != nil }
    
    enum CodingKeys: String, CodingKey {
        case id, wordTarget, wordNative, sentenceTarget, sentenceNative
        case audioWordFile, audioSentenceFile, mediaFile, imageFile
        case type, order, usage, tags, isMastered, sourceReference, partOfSpeech, cefrLevel
        
        // Legacy keys
        case targetWord, nativeTranslation, domain
    }
    
    init(id: String, wordTarget: String, wordNative: String, sentenceTarget: String, sentenceNative: String, audioWordFile: String? = nil, audioSentenceFile: String? = nil, mediaFile: String? = nil, type: CardType = .standard, order: Int = 0, usage: Set<String>? = nil, tags: [String]? = nil, isMastered: Bool? = nil, sourceReference: LearningCardSourceReference? = nil, partOfSpeech: String? = nil, cefrLevel: String? = nil, reviewKey: ReviewKey? = nil) {
        self.id = id
        self.wordTarget = wordTarget
        self.wordNative = wordNative
        self.sentenceTarget = sentenceTarget
        self.sentenceNative = sentenceNative
        self.audioWordFile = audioWordFile
        self.audioSentenceFile = audioSentenceFile
        self.mediaFile = mediaFile
        self.type = type
        self.order = order
        self.usage = usage
        self.tags = tags
        self.isMastered = isMastered
        self.sourceReference = sourceReference
        self.partOfSpeech = partOfSpeech
        self.cefrLevel = cefrLevel
        self.reviewKey = reviewKey
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        
        // Smart Decoding for Word Target
        if let target = try container.decodeIfPresent(String.self, forKey: .wordTarget) {
            self.wordTarget = target
        } else {
            self.wordTarget = try container.decode(String.self, forKey: .targetWord)
        }
        
        // Smart Decoding for Native Word
        if let native = try container.decodeIfPresent(String.self, forKey: .wordNative) {
            self.wordNative = native
        } else {
            self.wordNative = try container.decode(String.self, forKey: .nativeTranslation)
        }
        
        // Optional Fields
        self.sentenceTarget = try container.decodeIfPresent(String.self, forKey: .sentenceTarget) ?? ""
        self.sentenceNative = try container.decodeIfPresent(String.self, forKey: .sentenceNative) ?? ""
        self.audioWordFile = try container.decodeIfPresent(String.self, forKey: .audioWordFile)
        self.audioSentenceFile = try container.decodeIfPresent(String.self, forKey: .audioSentenceFile)
        self.isMastered = try container.decodeIfPresent(Bool.self, forKey: .isMastered)
        self.type = try container.decodeIfPresent(CardType.self, forKey: .type) ?? .standard
        self.order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
        self.usage = try container.decodeIfPresent(Set<String>.self, forKey: .usage)
        self.sourceReference = try container.decodeIfPresent(LearningCardSourceReference.self, forKey: .sourceReference)
        self.partOfSpeech = try container.decodeIfPresent(String.self, forKey: .partOfSpeech)
        self.cefrLevel = try container.decodeIfPresent(String.self, forKey: .cefrLevel)
        
        // Tags Decoding (with 'domain' fallback)
        if let tagsList = try container.decodeIfPresent([String].self, forKey: .tags) {
            self.tags = tagsList
        } else if let legacyDomain = try container.decodeIfPresent(String.self, forKey: .domain) {
            self.tags = [legacyDomain]
        } else {
            self.tags = nil
        }
        
        // Media File Fallback
        if let media = try container.decodeIfPresent(String.self, forKey: .mediaFile) {
            self.mediaFile = media
        } else {
            self.mediaFile = try container.decodeIfPresent(String.self, forKey: .imageFile)
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(wordTarget, forKey: .wordTarget)
        try container.encode(wordNative, forKey: .wordNative)
        try container.encode(sentenceTarget, forKey: .sentenceTarget)
        try container.encode(sentenceNative, forKey: .sentenceNative)
        try container.encodeIfPresent(audioWordFile, forKey: .audioWordFile)
        try container.encodeIfPresent(audioSentenceFile, forKey: .audioSentenceFile)
        try container.encodeIfPresent(mediaFile, forKey: .mediaFile)
        try container.encodeIfPresent(isMastered, forKey: .isMastered)
        try container.encode(type, forKey: .type)
        try container.encode(order, forKey: .order)
        try container.encodeIfPresent(usage, forKey: .usage)
        try container.encodeIfPresent(tags, forKey: .tags)
        try container.encodeIfPresent(sourceReference, forKey: .sourceReference)
        try container.encodeIfPresent(partOfSpeech, forKey: .partOfSpeech)
        try container.encodeIfPresent(cefrLevel, forKey: .cefrLevel)
    }
}

struct DeckDefaults: Codable, Equatable {
    var audioAutoplay: Bool?
    var audioAutoplayBack: Bool?
    var replayCount: Int?
    var nativeHiddenByDefault: Bool?
    var randomize: Bool?
}

struct CardDeck: Codable, Identifiable, Equatable {
    var id: String
    var language: Language
    var level: LearningLevel?
    var title: String
    var description: String?
    var cards: [LearningCard]
    
    // New Fields
    var proficiencyLevel: Int? // 1-6 Scale
    var supportedModes: Set<GameConfiguration.GameType>?
    var gameConfiguration: [String: DeckDefaults]?
    var defaults: DeckDefaults?
    var coverImage: String?
    
    var baseFolderName: String?
    /// Native language of the translations. Bundled decks omit this and keep using English speech.
    var nativeLanguage: Language? = nil

    var isStoryDeck: Bool { cards.contains(where: \.isStoryCard) }
    
    static func == (lhs: CardDeck, rhs: CardDeck) -> Bool {
        return lhs.id == rhs.id &&
               lhs.language == rhs.language &&
               lhs.level == rhs.level &&
               lhs.title == rhs.title &&
               lhs.cards == rhs.cards &&
               lhs.baseFolderName == rhs.baseFolderName &&
               lhs.nativeLanguage == rhs.nativeLanguage
    }
}
