import Foundation
import SwiftData

/// Library columns of a `stories` row that carries a published package.
nonisolated struct PublishedStorySummaryDTO: Decodable, Equatable, Sendable {
    static let columns = "id,user_id,pipeline_id,title,language,native_language,level,remote_cover_path,is_public,created_at,updated_at,story_type:published_package_json->metadata->>story_type"

    let id: UUID
    let user_id: UUID
    let pipeline_id: UUID?
    let title: String
    let language: String
    let native_language: String?
    let level: Int
    let remote_cover_path: String?
    let is_public: Bool?
    let created_at: String?
    let updated_at: String?
    let story_type: String?
}

/// The `updated_at` of one row, used to decide whether a cached package is current.
nonisolated struct PublishedStoryRevisionDTO: Decodable, Equatable, Sendable {
    static let columns = "id,updated_at"
    let id: UUID
    let updated_at: String?
}

/// One row's package, kept as raw JSON so validation sees exactly what was stored.
nonisolated struct PublishedStoryPackageDTO: Equatable, Sendable {
    static let columns = "id,updated_at,published_package_json"
    let id: UUID
    let updatedAt: String?
    let package: Data?

    static func decodeFirst(from data: Data) throws -> PublishedStoryPackageDTO? {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw PublishedStoryError.invalidPackage("row")
        }
        guard let row = rows.first else { return nil }
        guard let rawID = row["id"] as? String, let id = UUID(uuidString: rawID) else {
            throw PublishedStoryError.invalidPackage("row id")
        }
        var package: Data?
        if let value = row["published_package_json"], !(value is NSNull) {
            package = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        }
        return PublishedStoryPackageDTO(id: id, updatedAt: row["updated_at"] as? String, package: package)
    }
}

/// Cached library entry for a published story.
@Model
final class PublishedStorySummary {
    @Attribute(.unique) var id: UUID
    var ownerID: UUID
    var pipelineID: UUID?
    var title: String
    var language: String
    var nativeLanguage: String?
    var level: Int
    var remoteCoverPath: String?
    var isPublic: Bool
    var createdAt: Date
    /// Raw server timestamp, compared exactly to detect a changed package.
    var updatedAtRaw: String?
    var updatedAt: Date
    var storyTypeRaw: String?

    init(dto: PublishedStorySummaryDTO) {
        id = dto.id
        ownerID = dto.user_id
        pipelineID = dto.pipeline_id
        title = dto.title
        language = dto.language
        nativeLanguage = dto.native_language
        level = dto.level
        remoteCoverPath = dto.remote_cover_path
        isPublic = dto.is_public ?? false
        createdAt = PublishedStoryFormat.date(dto.created_at) ?? .distantPast
        updatedAtRaw = dto.updated_at
        updatedAt = PublishedStoryFormat.date(dto.updated_at) ?? PublishedStoryFormat.date(dto.created_at) ?? .distantPast
        storyTypeRaw = dto.story_type
    }

    func apply(_ dto: PublishedStorySummaryDTO) {
        ownerID = dto.user_id
        pipelineID = dto.pipeline_id
        title = dto.title
        language = dto.language
        nativeLanguage = dto.native_language
        level = dto.level
        remoteCoverPath = dto.remote_cover_path
        isPublic = dto.is_public ?? false
        createdAt = PublishedStoryFormat.date(dto.created_at) ?? .distantPast
        updatedAtRaw = dto.updated_at
        updatedAt = PublishedStoryFormat.date(dto.updated_at) ?? createdAt
        storyTypeRaw = dto.story_type
    }

    var storyType: PublishedStoryV1.StoryType? { storyTypeRaw.flatMap(PublishedStoryV1.StoryType.init(rawValue:)) }
    var levelLabel: String { PublishedStoryFormat.level(level) }
    var languageName: String { PublishedStoryFormat.languageName(language) }

    func isOwned(by userID: String?) -> Bool {
        userID.flatMap(UUID.init(uuidString:)) == ownerID
    }

    func isVisible(to userID: String?) -> Bool { isPublic || isOwned(by: userID) }
}

nonisolated enum PublishedStoryFormat {
    static let levels = ["L0", "A1", "A2", "B1", "B2", "C1", "C2"]

    static func level(_ value: Int) -> String {
        levels.indices.contains(value) ? levels[value] : "Level \(value)"
    }

    static func languageName(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }
}

extension PublishedStoryV1.StoryType {
    nonisolated var displayName: String {
        switch self {
        case .storyBook: return "Story Book"
        case .audioStory: return "Audio Story"
        case .interactiveStory: return "Interactive Story"
        case .comicBook: return "Comic Book"
        case .pictureBook: return "Picture Book"
        case .dialogueStory: return "Dialog Story"
        }
    }

    nonisolated var icon: String {
        switch self {
        case .storyBook: return "book.fill"
        case .audioStory: return "headphones"
        case .interactiveStory: return "theatermasks.fill"
        case .comicBook: return "rectangle.grid.2x2.fill"
        case .pictureBook: return "photo.on.rectangle.angled"
        case .dialogueStory: return "text.bubble.fill"
        }
    }
}
