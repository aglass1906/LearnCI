import Foundation
import Observation
import SwiftData

/// Local Study Mode state for published stories. Owns `StoryStudyState` and
/// `StoryStudySceneProgress` rows only; saved words and activity are never touched here.
@Observable
@MainActor
final class StoryStudyStore {
    init() {}

    // MARK: Queries

    /// The active study row for a story, if any.
    func state(forStory rowID: UUID, userID: String?, in context: ModelContext) -> StoryStudyState? {
        let descriptor = FetchDescriptor<StoryStudyState>(
            predicate: #Predicate { $0.storyRowID == rowID && $0.userID == userID && $0.isActive == true },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor))?.first
    }

    /// Active story study rows for the learner, most recently studied first.
    func activeStates(for userID: String?, in context: ModelContext) -> [StoryStudyState] {
        let descriptor = FetchDescriptor<StoryStudyState>(
            predicate: #Predicate { $0.userID == userID && $0.isActive == true },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func progress(for state: StoryStudyState, in context: ModelContext) -> [StoryStudySceneProgress] {
        let stateID = state.id
        let descriptor = FetchDescriptor<StoryStudySceneProgress>(predicate: #Predicate { $0.stateID == stateID })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Progress for one scene, created on first use.
    func sceneProgress(_ sceneID: String, state: StoryStudyState, in context: ModelContext) -> StoryStudySceneProgress {
        if let existing = progress(for: state, in: context).first(where: { $0.sceneID == sceneID }) { return existing }
        let created = StoryStudySceneProgress(stateID: state.id, sceneID: sceneID, contentRevision: state.contentRevision)
        context.insert(created)
        return created
    }

    // MARK: Lifecycle

    /// Puts a story in Study Mode. Idempotent: an existing active row is returned after reconciling it
    /// with the story's current scenes.
    @discardableResult
    func start(story: PublishedStoryAdapter, updatedAtRaw: String?, coverPath: String?, userID: String?,
               in context: ModelContext) -> StoryStudyState? {
        let chunks = StoryStudyChunk.chunks(for: story)
        guard !chunks.isEmpty else { return nil }
        if let existing = state(forStory: story.rowID, userID: userID, in: context) {
            return reconcile(existing, story: story, chunks: chunks, updatedAtRaw: updatedAtRaw, in: context)
        }
        let state = StoryStudyState(
            userID: userID, storyRowID: story.rowID, title: story.metadata.title,
            coverPath: story.cover?.storagePath ?? coverPath,
            contentRevision: story.package.contentRevision, updatedAtRaw: updatedAtRaw,
            sceneOrder: chunks.map(\.sceneID)
        )
        context.insert(state)
        try? context.save()
        return state
    }

    /// Applies a changed `content_revision` or `updated_at`: progress for scene IDs that still exist is kept;
    /// if the current scene is gone, study resumes at the next remaining scene, or the story finishes.
    /// Returns nil when the story finished.
    func reconcile(_ state: StoryStudyState, story: PublishedStoryAdapter, chunks: [StoryStudyChunk],
                   updatedAtRaw: String?, in context: ModelContext) -> StoryStudyState? {
        let revision = story.package.contentRevision
        let newOrder = chunks.map(\.sceneID)
        let changed = state.contentRevision != revision || (updatedAtRaw != nil && state.updatedAtRaw != updatedAtRaw)
        guard changed || state.sceneOrder != newOrder else { return state }

        let remaining = Set(newOrder)
        for row in progress(for: state, in: context) {
            if remaining.contains(row.sceneID) { row.contentRevision = revision } else { context.delete(row) }
        }
        let oldOrder = state.sceneOrder
        if let current = state.currentSceneID, !remaining.contains(current) {
            let start = oldOrder.firstIndex(of: current).map { $0 + 1 } ?? 0
            let next = oldOrder.dropFirst(start).first { remaining.contains($0) }
            state.currentSceneID = next
            state.currentStage = .read
        }
        state.sceneOrder = newOrder
        state.contentRevision = revision
        state.updatedAtRaw = updatedAtRaw ?? state.updatedAtRaw
        state.title = story.metadata.title
        state.updatedAt = Date()
        if state.currentSceneID == nil {
            finish(state, in: context)
            return nil
        }
        try? context.save()
        return state
    }

    func save(_ state: StoryStudyState, in context: ModelContext) {
        state.updatedAt = Date()
        try? context.save()
    }

    /// Finishing the story leaves Study Mode and clears its scene progress.
    func finish(_ state: StoryStudyState, in context: ModelContext) {
        deleteProgress(of: state, in: context)
        state.isActive = false
        state.completedAt = Date()
        state.updatedAt = Date()
        try? context.save()
    }

    /// Remove from Study Mode: clears scene progress. Saved words are separate rows and stay.
    func remove(_ state: StoryStudyState, in context: ModelContext) {
        deleteProgress(of: state, in: context)
        context.delete(state)
        try? context.save()
    }

    /// The story was unpublished: drop every study row for it, for any learner.
    func discard(storyRowID: UUID, in context: ModelContext) {
        let descriptor = FetchDescriptor<StoryStudyState>(predicate: #Predicate { $0.storyRowID == storyRowID })
        for state in (try? context.fetch(descriptor)) ?? [] { remove(state, in: context) }
    }

    private func deleteProgress(of state: StoryStudyState, in context: ModelContext) {
        for row in progress(for: state, in: context) { context.delete(row) }
    }
}
