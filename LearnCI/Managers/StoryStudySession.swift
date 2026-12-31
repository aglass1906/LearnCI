import Foundation
import Observation
import SwiftData

/// Drives one story study session: which scene and stage are current, time spent in each stage,
/// and the move from a finished stage to the next stage, scene, or wrap-up.
@Observable
@MainActor
final class StoryStudySession {
    enum Phase: Equatable {
        case stage(StoryStudyStage)
        /// The current scene's stages are finished.
        case sceneDone
        case storyDone
    }

    /// Reading target for the Read stage, in seconds.
    static let readTargetSeconds: Double = 300
    /// Passes through the scene audio in the Listen stage.
    static let listenLoops = 4

    let story: PublishedStoryAdapter
    let chunks: [StoryStudyChunk]
    private(set) var state: StoryStudyState
    private(set) var phase: Phase
    private(set) var readSeconds: Double = 0
    private(set) var listenSeconds: Double = 0

    @ObservationIgnored private let store: StoryStudyStore
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let language: Language

    /// Returns nil when the story has nothing to study, or when reconciling finished it.
    init?(story: PublishedStoryAdapter, updatedAtRaw: String?, coverPath: String?, userID: String?,
          store: StoryStudyStore, context: ModelContext) {
        guard let state = store.start(story: story, updatedAtRaw: updatedAtRaw, coverPath: coverPath,
                                      userID: userID, in: context) else { return nil }
        self.story = story
        self.chunks = StoryStudyChunk.chunks(for: story)
        self.state = state
        self.store = store
        self.context = context
        self.language = Language.fromStoredValue(story.targetLanguage)
        self.phase = .stage(.read)
        enter(sceneID: state.currentSceneID, preferredStage: state.currentStage)
    }

    // MARK: Position

    var sceneIndex: Int { chunks.firstIndex { $0.sceneID == state.currentSceneID } ?? 0 }
    var chunk: StoryStudyChunk { chunks[sceneIndex] }
    var isLastScene: Bool { sceneIndex == chunks.count - 1 }
    var sceneNumber: Int { sceneIndex + 1 }
    var stage: StoryStudyStage? {
        if case .stage(let stage) = phase { return stage }
        return nil
    }

    /// True when any unit of the current scene has a translation to show.
    var hasTranslations: Bool {
        chunk.unitIDs.contains { story.unit($0)?.translation != nil }
    }

    func isCompleted(_ sceneID: String) -> Bool {
        store.progress(for: state, in: context).first { $0.sceneID == sceneID }?.isCompleted == true
    }

    // MARK: Moving

    /// Opens a scene at Read, the saved stage, or the stage asked for.
    private func enter(sceneID: String?, preferredStage: StoryStudyStage = .read) {
        guard let sceneID, let index = chunks.firstIndex(where: { $0.sceneID == sceneID }) else { return }
        let target = chunks[index]
        state.currentSceneID = sceneID
        let stage = target.stages.contains(preferredStage) ? preferredStage : .read
        state.currentStage = stage
        let progress = store.sceneProgress(sceneID, state: state, in: context)
        readSeconds = progress.readSeconds
        listenSeconds = progress.listenSeconds
        phase = .stage(stage)
        store.save(state, in: context)
    }

    func jump(toScene sceneID: String) {
        enter(sceneID: sceneID)
    }

    /// Adds time to the current stage. Read counts toward its 5-minute target; Listen counts played time.
    func addSeconds(_ seconds: Double) {
        guard let stage else { return }
        let progress = store.sceneProgress(chunk.sceneID, state: state, in: context)
        switch stage {
        case .read:
            readSeconds += seconds
            progress.readSeconds = readSeconds
        case .listen:
            listenSeconds += seconds
            progress.listenSeconds = listenSeconds
        }
        progress.updatedAt = Date()
    }

    func persist() {
        store.save(state, in: context)
    }

    /// Finishes the current stage: logs activity, then moves to the next stage or the scene wrap-up.
    func completeStage() {
        guard let stage else { return }
        let progress = store.sceneProgress(chunk.sceneID, state: state, in: context)
        let seconds: Double
        switch stage {
        case .read:
            progress.readCompleted = true
            seconds = readSeconds
        case .listen:
            progress.listenCompleted = true
            seconds = listenSeconds
        }
        logActivity(stage: stage, seconds: seconds)
        let next = chunk.stages.drop { $0 != stage }.dropFirst().first
        if let next {
            state.currentStage = next
            phase = .stage(next)
        } else {
            progress.isCompleted = true
            phase = .sceneDone
        }
        store.save(state, in: context)
    }

    /// From the scene wrap-up: the next scene, or finish the story after the last one.
    func nextScene() {
        guard phase == .sceneDone else { return }
        if isLastScene {
            store.finish(state, in: context)
            phase = .storyDone
        } else {
            enter(sceneID: chunks[sceneIndex + 1].sceneID)
        }
    }

    /// Wrap up for the day: Study Mode stays active, resuming at the next scene.
    func wrapUp() {
        if phase == .sceneDone, !isLastScene {
            state.currentSceneID = chunks[sceneIndex + 1].sceneID
            state.currentStage = .read
        }
        store.save(state, in: context)
    }

    func remove() {
        store.remove(state, in: context)
    }

    // MARK: Activity

    static func activityMinutes(forSeconds seconds: Double) -> Int {
        max(1, Int((seconds / 60).rounded()))
    }

    private func logActivity(stage: StoryStudyStage, seconds: Double) {
        let activity = UserActivity(
            date: Date(),
            minutes: Self.activityMinutes(forSeconds: seconds),
            activityType: stage == .read ? .reading : .listening,
            language: language,
            userID: state.userID,
            comment: "Story study (\(stage.title)): \(story.metadata.title) · Scene \(sceneNumber), \(chunk.title) [ID:\(story.rowID.uuidString.lowercased())]"
        )
        context.insert(activity)
    }
}
