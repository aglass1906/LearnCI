import SwiftUI
import SwiftData

struct LearnHubView: View {
    let columns = [
        GridItem(.flexible(), spacing: 16)
    ]

    @Environment(AuthManager.self) private var authManager

    @Query(sort: \MediaStudyState.updatedAt, order: .reverse) private var allMediaStudyStates: [MediaStudyState]

    @Query(sort: \StoryStudyState.updatedAt, order: .reverse) private var allStoryStudyStates: [StoryStudyState]

    private var studyingCount: Int {
        allMediaStudyStates.filter { $0.isActive && $0.userID == authManager.currentUser }.count
            + allStoryStudyStates.filter { $0.isActive && $0.userID == authManager.currentUser }.count
    }

    private var studyingSubtitle: String {
        let count = studyingCount
        return count == 0
            ? "Stories, videos, and podcasts you're studying"
            : "\(count) in progress — resume where you left off"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: columns, spacing: 16) {
                        NavigationLink(destination: ContinueListeningView()) {
                            HubPanelHero(
                                title: "Continue Listening",
                                subtitle: "Resume podcasts, videos and stories where you left off",
                                icon: "play.circle.fill",
                                gradient: Gradient(colors: [.indigo, .purple])
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink(destination: PlaybackQueueView()) {
                            HubPanelHero(
                                title: "Media Queue",
                                subtitle: "Manage audio and resumable videos",
                                icon: "text.line.first.and.arrowtriangle.forward",
                                gradient: Gradient(colors: [.cyan, .blue])
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink(destination: AboutCIView()) {
                            HubPanelHero(
                                title: "Comprehensive Learning",
                                subtitle: "Study the method behind input-first language learning",
                                icon: "book.closed.fill",
                                gradient: Gradient(colors: [.blue, .teal])
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink(destination: StudyingView()) {
                            HubPanelHero(
                                title: "Studying",
                                subtitle: studyingSubtitle,
                                icon: "book.pages.fill",
                                gradient: Gradient(colors: [.purple, .indigo])
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink(destination: SavedStudyWordsView()) {
                            HubPanelHero(
                                title: "Saved Study Words",
                                subtitle: "Review words saved from flashcards, stories, YouTube, and podcasts",
                                icon: "star.text.square.fill",
                                gradient: Gradient(colors: [.yellow, .orange])
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle("Learn")
            .navigationBarTitleDisplayMode(.large)
        }
    }

}

/// One row of the Studying list: a media item or a published story.
enum StudyingEntry: Identifiable {
    case media(MediaStudyState)
    case story(StoryStudyState)

    var id: UUID {
        switch self {
        case .media(let state): return state.id
        case .story(let state): return state.id
        }
    }

    var updatedAt: Date {
        switch self {
        case .media(let state): return state.updatedAt
        case .story(let state): return state.updatedAt
        }
    }

    /// Active items for the learner, most recently studied first.
    static func merge(media: [MediaStudyState], stories: [StoryStudyState], userID: String?) -> [StudyingEntry] {
        let entries = media.filter { $0.isActive && $0.userID == userID }.map(StudyingEntry.media)
            + stories.filter { $0.isActive && $0.userID == userID }.map(StudyingEntry.story)
        return entries.sorted { $0.updatedAt > $1.updatedAt }
    }
}

/// Dedicated screen listing every input item currently in Study Mode —
/// stories, YouTube videos, and podcast episodes — merged and sorted by
/// most recently studied.
struct StudyingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthManager.self) private var authManager
    @Environment(MediaStudyStore.self) private var mediaStudyStore
    @Environment(StoryStudyStore.self) private var storyStudyStore
    @Environment(PublishedStoryLibrary.self) private var library
    @Query(sort: \StoryStudyState.updatedAt, order: .reverse) private var allStoryStudyStates: [StoryStudyState]

    @Query private var episodes: [PodcastEpisode]
    @Query private var allProfiles: [UserProfile]
    @Query(sort: \MediaStudyState.updatedAt, order: .reverse) private var allMediaStudyStates: [MediaStudyState]

    @State private var selectedVideo: YouTubeVideo?

    private var items: [StudyingEntry] {
        StudyingEntry.merge(media: allMediaStudyStates, stories: allStoryStudyStates, userID: authManager.currentUser)
    }

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Nothing in Study Mode", systemImage: "book.pages")
                } description: {
                    Text("Open a story and tap \u{201C}Study\u{201D}, or open a video or podcast and tap \u{201C}Study This\u{201D}, to begin a guided study session.")
                }
            } else {
                List {
                    ForEach(items) { item in
                        entryRow(item)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    remove(item)
                                } label: {
                                    Label("Remove", systemImage: "minus.circle")
                                }
                            }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Studying")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedVideo) { video in
            VideoDetailSheet(
                video: video,
                startInStudyMode: true,
                onWatch: {
                    if let url = URL(string: "https://www.youtube.com/watch?v=\(video.id)") {
                        UIApplication.shared.open(url)
                    }
                    selectedVideo = nil
                },
                onLogTime: { minutes in
                    logVideoWatchTime(minutes, video: video)
                    selectedVideo = nil
                }
            )
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: StudyingEntry) -> some View {
        switch entry {
        case .media(let state):
            mediaRowView(for: state)
        case .story(let state):
            NavigationLink {
                StoryStudyLauncherView(storyID: state.storyRowID)
            } label: {
                StoryStudyingRow(state: state, coverURL: library.mediaCache.resolver.url(forPackagePath: state.coverPath)
                                 ?? library.mediaCache.resolver.url(forObjectKey: state.coverPath))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func mediaRowView(for state: MediaStudyState) -> some View {
        switch state.resourceType {
        case .youtube:
            Button {
                selectedVideo = makeVideo(from: state)
            } label: {
                MediaStudyingRow(state: state, episode: nil)
            }
            .buttonStyle(.plain)
        case .podcast:
            if let episode = episode(withID: state.resourceId) {
                NavigationLink {
                    PodcastPlayerView(episode: episode)
                } label: {
                    MediaStudyingRow(state: state, episode: episode)
                }
                .buttonStyle(.plain)
            } else {
                MediaStudyingRow(state: state, episode: nil).opacity(0.6)
            }
        default:
            MediaStudyingRow(state: state, episode: nil).opacity(0.6)
        }
    }

    private func remove(_ entry: StudyingEntry) {
        switch entry {
        case .media(let state): mediaStudyStore.unstudy(state, in: modelContext)
        case .story(let state): storyStudyStore.remove(state, in: modelContext)
        }
    }

    private func episode(withID resourceId: String) -> PodcastEpisode? {
        guard let uuid = UUID(uuidString: resourceId) else { return nil }
        return episodes.first(where: { $0.id == uuid })
    }

    /// Videos aren't persisted anywhere, so the sheet is rebuilt from the
    /// study-state snapshot (same pattern as FavoritesView.openBuiltinVideo).
    private func makeVideo(from state: MediaStudyState) -> YouTubeVideo {
        YouTubeVideo(
            id: state.resourceId,
            title: state.title,
            description: "",
            thumbnailURL: state.artworkUrl ?? "https://img.youtube.com/vi/\(state.resourceId)/mqdefault.jpg",
            channelTitle: state.subtitle ?? "YouTube",
            duration: "PT0S",
            publishedAt: state.startedAt
        )
    }

    private func logVideoWatchTime(_ minutes: Int, video: YouTubeVideo) {
        guard minutes > 0 else { return }
        let language = allProfiles.first { $0.userID == authManager.currentUser }?.currentLanguage ?? .spanish
        let activity = UserActivity(
            date: Date(),
            minutes: minutes,
            activityType: .watchingVideos,
            language: language,
            userID: authManager.currentUser,
            comment: "\(video.title) [ID:\(video.id)]"
        )
        modelContext.insert(activity)
        try? modelContext.save()
    }
}

/// Row for a YouTube video or podcast episode in Study Mode. Prefers the
/// live episode's playback position over the snapshot when it resolves.
private struct MediaStudyingRow: View {
    let state: MediaStudyState
    var episode: PodcastEpisode?

    private var isPodcast: Bool { state.resourceType == .podcast }

    private var positionSeconds: Double {
        if let episode { return episode.playbackPosition }
        return state.lastPositionSeconds
    }

    private var durationSeconds: Double {
        if let episode, episode.duration > 0 { return episode.duration }
        return state.durationSeconds
    }

    private var progressFraction: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(1, max(0, positionSeconds / durationSeconds))
    }

    private var captionText: String {
        var parts: [String] = [isPodcast ? "Podcast" : "Video"]
        if let subtitle = state.subtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        if durationSeconds > 0 {
            parts.append("\(Int(positionSeconds / 60))m of \(max(1, Int(durationSeconds / 60)))m")
        }
        return parts.joined(separator: " · ")
    }

    private var lastTouchedText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: state.updatedAt, relativeTo: Date())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            artwork
                .overlay(alignment: .bottomTrailing) {
                    StudyMediaTypeBadge(systemImage: isPodcast ? "mic.fill" : "play.fill")
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(state.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(captionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if durationSeconds > 0 {
                    ProgressView(value: progressFraction)
                        .tint(.accentColor)
                }
                Text("Last studied \(lastTouchedText)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .layoutPriority(1)
            Spacer()
            Image(systemName: "arrow.right.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var artwork: some View {
        if let urlString = state.artworkUrl, let url = URL(string: urlString) {
            CachedAsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                fallbackArtwork
            }
            .frame(width: 52, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            fallbackArtwork
        }
    }

    private var fallbackArtwork: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(
                LinearGradient(
                    colors: isPodcast ? [.orange.opacity(0.75), .orange] : [.red.opacity(0.75), .red],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 52, height: 68)
            .overlay(
                Image(systemName: isPodcast ? "mic.fill" : "play.rectangle.fill")
                    .foregroundStyle(.white)
                    .font(.title2)
            )
    }
}

/// Row for a published story in Study Mode, in the same style as the media rows.
private struct StoryStudyingRow: View {
    let state: StoryStudyState
    let coverURL: URL?

    private var lastTouchedText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: state.updatedAt, relativeTo: Date())
    }

    private var progressFraction: Double {
        guard state.sceneCount > 0 else { return 0 }
        return Double(max(0, (state.currentSceneNumber ?? 1) - 1)) / Double(state.sceneCount)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            PublishedStoryImage(url: coverURL, placeholderIcon: "book.closed")
                .frame(width: 52, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) { StudyMediaTypeBadge(systemImage: "book.fill") }

            VStack(alignment: .leading, spacing: 6) {
                Text(state.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Story · \(state.progressText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: progressFraction)
                    .tint(.accentColor)
                Text("Last studied \(lastTouchedText)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .layoutPriority(1)
            Spacer()
            Image(systemName: "arrow.right.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// Tiny corner badge identifying the media type of a Studying row.
private struct StudyMediaTypeBadge: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(Color.black.opacity(0.65), in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
            .padding(2)
    }
}

#Preview {
    LearnHubView()
        .modelContainer(
            for: [
                MediaStudyState.self,
                StoryStudyState.self,
                StoryStudySceneProgress.self,
                PodcastShow.self,
                PodcastEpisode.self,
                UserProfile.self
            ],
            inMemory: true
        )
        .environment(AuthManager())
        .environment(MediaStudyStore())
        .environment(StoryStudyStore())
}
