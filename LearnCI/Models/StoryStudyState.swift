import Foundation
import SwiftData

/// The stages a scene runs through in story study. Look Up and Shadow follow Read and Listen.
enum StoryStudyStage: String, Codable, CaseIterable, Identifiable, Sendable {
    case read, listen, lookUp, shadow

    var id: String { rawValue }
    var title: String {
        switch self {
        case .read: return "Read"
        case .listen: return "Listen"
        case .lookUp: return "Look Up"
        case .shadow: return "Shadow"
        }
    }
    var icon: String {
        switch self {
        case .read: return "book"
        case .listen: return "headphones"
        case .lookUp: return "magnifyingglass"
        case .shadow: return "mic"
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
    var lookUpSeconds: Double = 0
    var lookUpCompleted: Bool = false
    /// Normalized lemmas the learner saved during Look Up, as JSON.
    var markedWordsJSON: String = "[]"
    var shadowSeconds: Double = 0
    var shadowCompleted: Bool = false
    /// Text unit IDs the learner shadowed (recorded a take for), as JSON.
    var shadowedUnitIDsJSON: String = "[]"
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

    var markedWords: [String] {
        get { Self.decode(markedWordsJSON) }
        set { markedWordsJSON = Self.encode(newValue) }
    }

    var shadowedUnitIDs: [String] {
        get { Self.decode(shadowedUnitIDsJSON) }
        set { shadowedUnitIDsJSON = Self.encode(newValue) }
    }

    private static func encode(_ values: [String]) -> String {
        (try? String(data: JSONEncoder().encode(values), encoding: .utf8)) ?? "[]"
    }

    private static func decode(_ json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }
}

/// One card in the Shadow stage: the text units of a paragraph that can be shadowed.
struct ShadowCard: Identifiable, Equatable, Sendable {
    let unitIDs: [String]
    var id: String { unitIDs[0] }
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
    /// One card per paragraph (or per unit when a paragraph has one), limited to units that have a clip
    /// and the `shadowing` capability.
    let shadowCards: [ShadowCard]

    var id: String { "\(rowID.uuidString.lowercased())/\(sceneID)" }

    /// Stages offered for this chunk, in order. Listen needs recorded audio; Shadow needs audio and a unit to shadow.
    var stages: [StoryStudyStage] {
        var stages: [StoryStudyStage] = hasAudio ? [.read, .listen, .lookUp] : [.read, .lookUp]
        if hasAudio && !shadowCards.isEmpty { stages.append(.shadow) }
        return stages
    }

    /// Prologue, scene, and epilogue pages with at least one text unit, in reading order.
    /// Front matter, chapter intros, and back matter are skipped.
    static func chunks(for story: PublishedStoryAdapter) -> [StoryStudyChunk] {
        var seen = Set<String>()
        return story.pages.compactMap { page in
            guard [.prologue, .scene, .epilogue].contains(page.kind), !page.units.isEmpty,
                  seen.insert(page.sceneID).inserted else { return nil }
            let hasAudio = !(story.playback.sceneItems[page.sceneID] ?? []).isEmpty
            let cards: [ShadowCard] = hasAudio ? page.paragraphs.compactMap { paragraph in
                let ids = paragraph.units.map(\.id).filter {
                    story.clip(forUnit: $0) != nil && story.unitHasCapability($0, "shadowing")
                }
                return ids.isEmpty ? nil : ShadowCard(unitIDs: ids)
            } : []
            return StoryStudyChunk(
                rowID: story.rowID, sceneID: page.sceneID, pageID: page.id, title: page.title,
                chapterTitle: page.chapterTitle, unitIDs: page.units.map(\.id),
                hasAudio: hasAudio, shadowCards: cards
            )
        }
    }
}
