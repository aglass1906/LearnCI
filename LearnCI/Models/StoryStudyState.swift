import Foundation
import SwiftData

/// The stages a scene runs through in story study. Look Up and Shadow arrive with Story ab00bc-6.2.
enum StoryStudyStage: String, Codable, CaseIterable, Identifiable, Sendable {
    case read, listen

    var id: String { rawValue }
    var title: String {
        switch self {
        case .read: return "Read"
        case .listen: return "Listen"
        }
    }
    var icon: String {
        switch self {
        case .read: return "book"
        case .listen: return "headphones"
        }
    }
}

/// Study Mode row for one published story: one active row per (learner, published row ID).
/// Local only, and kept outside the package. Scene progress lives in `StoryStudySceneProgress`.
@Model
final class StoryStudyState {
    @Attribute(.unique) var id: UUID
    var userID: String?
    /// The published `stories` row ID.
    var storyRowID: UUID
    var title: String
    var coverPath: String?
    /// Package `content_revision` and the row's `updated_at` this progress was last reconciled with.
    var contentRevision: Int
    var updatedAtRaw: String?
    /// Opaque scene IDs of the study chunks, in order, as of the last reconcile.
    var sceneOrderJSON: String
    var currentSceneID: String?
    var currentStageRaw: String
    var isActive: Bool
    var startedAt: Date
    var updatedAt: Date
    var completedAt: Date?

    init(
        userID: String?,
        storyRowID: UUID,
        title: String,
        coverPath: String?,
        contentRevision: Int,
        updatedAtRaw: String?,
        sceneOrder: [String],
        now: Date = Date()
    ) {
        self.id = UUID()
        self.userID = userID
        self.storyRowID = storyRowID
        self.title = title
        self.coverPath = coverPath
        self.contentRevision = contentRevision
        self.updatedAtRaw = updatedAtRaw
        self.sceneOrderJSON = Self.encode(sceneOrder)
        self.currentSceneID = sceneOrder.first
        self.currentStageRaw = StoryStudyStage.read.rawValue
        self.isActive = true
        self.startedAt = now
        self.updatedAt = now
    }

    var currentStage: StoryStudyStage {
        get { StoryStudyStage(rawValue: currentStageRaw) ?? .read }
        set { currentStageRaw = newValue.rawValue }
    }

    var sceneOrder: [String] {
        get { Self.decode(sceneOrderJSON) }
        set { sceneOrderJSON = Self.encode(newValue) }
    }

    var sceneCount: Int { sceneOrder.count }

    /// 1-based position of the current scene, or nil when none is current.
    var currentSceneNumber: Int? {
        guard let currentSceneID, let index = sceneOrder.firstIndex(of: currentSceneID) else { return nil }
        return index + 1
    }

    /// "Studying · Scene N of M"
    var progressText: String {
        guard let number = currentSceneNumber else { return "Studying" }
        return "Studying · Scene \(number) of \(sceneCount)"
    }

    private static func encode(_ ids: [String]) -> String {
        (try? String(data: JSONEncoder().encode(ids), encoding: .utf8)) ?? "[]"
    }

    private static func decode(_ json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }
}

/// Per-scene stage progress for a `StoryStudyState`, keyed by the opaque scene ID.
@Model
final class StoryStudySceneProgress {
    @Attribute(.unique) var id: UUID
    var stateID: UUID
    var sceneID: String
    var contentRevision: Int
    var readSeconds: Double
    var readCompleted: Bool
    var listenSeconds: Double
    var listenCompleted: Bool
    var isCompleted: Bool
    var updatedAt: Date

    init(stateID: UUID, sceneID: String, contentRevision: Int, now: Date = Date()) {
        self.id = UUID()
        self.stateID = stateID
        self.sceneID = sceneID
        self.contentRevision = contentRevision
        self.readSeconds = 0
        self.readCompleted = false
        self.listenSeconds = 0
        self.listenCompleted = false
        self.isCompleted = false
        self.updatedAt = now
    }
}

/// One unit of story study: a prologue, scene, or epilogue page that has text.
struct StoryStudyChunk: Identifiable, Equatable, Sendable {
    let rowID: UUID
    let sceneID: String
    let pageID: String
    let title: String
    let chapterTitle: String
    let unitIDs: [String]
    let hasAudio: Bool

    var id: String { "\(rowID.uuidString.lowercased())/\(sceneID)" }

    /// Stages offered for this chunk, in order. Listen needs recorded audio.
    var stages: [StoryStudyStage] { hasAudio ? [.read, .listen] : [.read] }

    /// Prologue, scene, and epilogue pages with at least one text unit, in reading order.
    /// Front matter, chapter intros, and back matter are skipped.
    static func chunks(for story: PublishedStoryAdapter) -> [StoryStudyChunk] {
        var seen = Set<String>()
        return story.pages.compactMap { page in
            guard [.prologue, .scene, .epilogue].contains(page.kind), !page.units.isEmpty,
                  seen.insert(page.sceneID).inserted else { return nil }
            return StoryStudyChunk(
                rowID: story.rowID, sceneID: page.sceneID, pageID: page.id, title: page.title,
                chapterTitle: page.chapterTitle, unitIDs: page.units.map(\.id),
                hasAudio: !(story.playback.sceneItems[page.sceneID] ?? []).isEmpty
            )
        }
    }
}
