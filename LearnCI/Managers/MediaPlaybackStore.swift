import Foundation
import SwiftData

@Observable
@MainActor
final class MediaPlaybackStore {
    static let minimumResumePosition: Double = 10
    static let completionFraction: Double = 0.95
    static let completionWindow: Double = 30

    func state(
        resourceType: StudyResourceType,
        resourceId: String,
        userID: String?,
        in context: ModelContext
    ) -> MediaPlaybackState? {
        let typeRaw = resourceType.rawValue
        let descriptor = FetchDescriptor<MediaPlaybackState>(
            predicate: #Predicate {
                $0.resourceTypeRaw == typeRaw &&
                $0.resourceId == resourceId &&
                $0.userID == userID
            },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor))?.first
    }

    func resumePosition(
        for video: YouTubeVideo,
        userID: String?,
        in context: ModelContext
    ) -> Double {
        state(resourceType: .youtube, resourceId: video.id, userID: userID, in: context)?.lastPositionSeconds ?? 0
    }

    func saveVideoProgress(
        video: YouTubeVideo,
        userID: String?,
        positionSeconds: Double,
        durationSeconds: Double,
        in context: ModelContext
    ) {
        let position = max(0, positionSeconds)
        let duration = max(Double(video.durationInSeconds), durationSeconds)

        if Self.isComplete(position: position, duration: duration) {
            if let existing = state(resourceType: .youtube, resourceId: video.id, userID: userID, in: context) {
                context.delete(existing)
                try? context.save()
            }
            return
        }

        guard position >= Self.minimumResumePosition else { return }

        if let existing = state(resourceType: .youtube, resourceId: video.id, userID: userID, in: context) {
            existing.title = video.title
            existing.subtitle = video.channelTitle
            existing.artworkUrl = video.thumbnailURL
            existing.lastPositionSeconds = position
            if duration > 0 { existing.durationSeconds = duration }
            existing.updatedAt = Date()
        } else {
            context.insert(MediaPlaybackState(
                userID: userID,
                resourceType: .youtube,
                resourceId: video.id,
                title: video.title,
                subtitle: video.channelTitle,
                artworkUrl: video.thumbnailURL,
                durationSeconds: duration,
                lastPositionSeconds: position
            ))
        }
        try? context.save()
    }

    // MARK: Published stories

    func saveStoryProgress(
        _ progress: PublishedStoryPlayer.ListeningProgress,
        userID: String?,
        in context: ModelContext
    ) {
        let id = progress.story.rowID.uuidString
        let existing = state(resourceType: .story, resourceId: id, userID: userID, in: context)
        if progress.isComplete || Self.isComplete(position: progress.position, duration: progress.duration) {
            if let existing { context.delete(existing); try? context.save() }
            return
        }
        guard progress.position >= Self.minimumResumePosition else { return }
        let title = progress.story.metadata.title
        if let existing {
            existing.title = title
            existing.subtitle = progress.sectionTitle
            existing.sectionIndex = progress.sectionIndex
            existing.lastPositionSeconds = progress.position
            existing.durationSeconds = progress.duration
            existing.updatedAt = Date()
        } else {
            context.insert(MediaPlaybackState(
                userID: userID,
                resourceType: .story,
                resourceId: id,
                title: title,
                subtitle: progress.sectionTitle,
                durationSeconds: progress.duration,
                lastPositionSeconds: progress.position,
                sectionIndex: progress.sectionIndex
            ))
        }
        try? context.save()
    }

    /// The section and seconds within it where listening to `story` last stopped.
    func storyResumePoint(
        for story: PublishedStoryAdapter,
        userID: String?,
        in context: ModelContext
    ) -> (section: Int, seconds: Double)? {
        guard let saved = state(resourceType: .story, resourceId: story.rowID.uuidString, userID: userID, in: context),
              Self.canResume(saved), let section = saved.sectionIndex,
              story.playback.sections.indices.contains(section) else { return nil }
        let before = story.playback.sections.prefix(section).reduce(0) { $0 + $1.durationMs }
        return (section, max(0, saved.lastPositionSeconds - Double(before) / 1000))
    }

    static func canResume(_ state: MediaPlaybackState) -> Bool {
        state.lastPositionSeconds >= minimumResumePosition &&
        !isComplete(position: state.lastPositionSeconds, duration: state.durationSeconds)
    }

    private static func isComplete(position: Double, duration: Double) -> Bool {
        guard duration > 0 else { return false }
        return position / duration >= completionFraction || duration - position <= completionWindow
    }
}
