import SwiftUI

/// Episodes of one published story, in reading order.
struct PublishedStoryEpisodeListView: View {
    let story: PublishedStoryAdapter

    @Environment(PublishedStoryPlayer.self) private var player
    @State private var showPlayer = false

    var body: some View {
        List(Array(story.episodes.episodes.enumerated()), id: \.element.id) { index, episode in
            Button {
                player.attach(story, mode: .episodes)
                player.jump(toSection: index)
                showPlayer = true
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(episode.title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Text(episode.kindLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(PlayerTimeFormat.clock(Double(episode.durationMs) / 1000))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if player.isCurrent(story, mode: .episodes), player.sectionIndex == index, player.isPlaying {
                        Image(systemName: "speaker.wave.2.fill").foregroundStyle(PlayerTheme.accent)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(episode.title), \(episode.kindLabel), \(PlayerTimeFormat.clock(Double(episode.durationMs) / 1000))")
            .accessibilityHint("Plays this episode")
        }
        .navigationTitle("Episodes")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showPlayer) {
            PublishedStoryEpisodePlayerView(story: story)
        }
    }
}

/// Full-screen episode player hosted in `UnifiedPlayerView`. All episodes form one continuous timeline.
struct PublishedStoryEpisodePlayerView: View {
    let story: PublishedStoryAdapter
    var isSheet = false

    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(DataManager.self) private var dataManager
    @State private var state = PlaybackState()
    @State private var showTranscript = false

    private var plan: PublishedStoryEpisodePlan { story.episodes }
    private var isCurrent: Bool { player.isCurrent(story, mode: .episodes) }

    /// Start of each episode on the combined timeline, in seconds.
    private var starts: [Double] {
        var total = 0.0
        return plan.episodes.map { episode in
            defer { total += Double(episode.durationMs) / 1000 }
            return total
        }
    }

    private struct Snapshot: Equatable {
        var index: Int
        var elapsed: Double
        var isPlaying: Bool
        var isLoading: Bool
        var current: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(index: player.sectionIndex, elapsed: player.sectionElapsed, isPlaying: player.isPlaying,
                 isLoading: player.isLoading, current: isCurrent)
    }

    var body: some View {
        UnifiedPlayerView(state: state, actions: actions) {
            PublishedStoryImage(url: library.mediaCache.resolver.url(forPackagePath: story.cover?.storagePath),
                                placeholderIcon: "headphones",
                                accessibilityText: "Cover of \(story.metadata.title)")
        }
        .overlay(alignment: .top) {
            if isCurrent, let message = player.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.yellow)
                    .padding(8)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(.top, 8)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(false)
        .sheet(isPresented: $showTranscript) {
            PublishedStoryEpisodeTranscriptView(story: story)
        }
        .onAppear {
            if !isSheet { dataManager.isFullScreen = true }
            player.attach(story, mode: .episodes)
            player.isInBackground = false
            state.rate = player.rate
            sync()
        }
        .onDisappear {
            if !isSheet { dataManager.isFullScreen = false }
            guard isCurrent, !showTranscript else { return }
            if player.isPlaying { player.isInBackground = true } else { player.stop() }
        }
        .onChange(of: snapshot) { _, _ in sync() }
        .onChange(of: state.rate) { _, rate in player.setRate(rate) }
    }

    private var actions: UnifiedPlayerActions {
        UnifiedPlayerActions(
            onPlayPause: {
                player.attach(story, mode: .episodes)
                player.togglePlay()
            },
            onSkip: { player.skip(by: $0) },
            onPreviousChapter: { previousEpisode() },
            onNextChapter: { player.next() },
            onSeek: { seek(toTimeline: $0) },
            onSelectChapter: { chapter in seek(toTimeline: chapter.startTime) },
            onTranscript: { showTranscript = true }
        )
    }

    /// Restarts the episode when more than 3 seconds in, else goes to the previous one.
    private func previousEpisode() {
        if player.sectionElapsed > 3 {
            player.seek(to: 0)
        } else if !player.previous() {
            player.seek(to: 0)
        }
    }

    private func seek(toTimeline time: Double) {
        let starts = starts
        guard let index = starts.lastIndex(where: { $0 <= time }) else { return }
        player.attach(story, mode: .episodes)
        let local = max(0, time - starts[index])
        if index == player.sectionIndex, player.isActive {
            player.seek(to: local)
        } else {
            player.jump(toSection: index, at: local)
        }
    }

    private func sync() {
        let starts = starts
        let episodes = plan.episodes
        guard episodes.indices.contains(player.sectionIndex) else { return }
        let index = isCurrent ? player.sectionIndex : 0
        let episode = episodes[index]
        state.itemNoun = "Episode"
        state.title = episode.title
        state.subtitle = story.metadata.title
        state.chapters = episodes.enumerated().map { offset, item in
            PlaybackChapter(id: item.id, title: item.title, startTime: starts[offset],
                            endTime: starts[offset] + Double(item.durationMs) / 1000)
        }
        state.duration = Double(plan.totalDurationMs) / 1000
        state.position = starts[index] + (isCurrent ? player.sectionElapsed : 0)
        state.isPlaying = isCurrent && player.isPlaying
        state.isBuffering = isCurrent && player.isLoading && player.isPlaying
        state.canGoPrevious = true
        state.canGoNext = index + 1 < episodes.count
    }
}

/// The current episode's text with the active line highlighted and optional translations.
struct PublishedStoryEpisodeTranscriptView: View {
    let story: PublishedStoryAdapter

    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var showTranslations = false

    private var isCurrent: Bool { player.isCurrent(story, mode: .episodes) }
    private var episode: PublishedStoryEpisodePlan.Episode? {
        let episodes = story.episodes.episodes
        return episodes.indices.contains(player.sectionIndex) ? episodes[player.sectionIndex] : episodes.first
    }
    private var units: [PublishedStoryAdapter.Unit] {
        episode?.textUnitIDs.compactMap { story.unit($0) } ?? []
    }
    private var activeUnitID: String? { isCurrent ? player.highlight?.textUnitID : nil }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(units) { unit in
                            line(unit).id(unit.id)
                        }
                        if units.isEmpty {
                            ContentUnavailableView("No Transcript", systemImage: "text.quote")
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: activeUnitID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            .navigationTitle(episode?.title ?? "Transcript")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                if story.hasTranslations {
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $showTranslations) {
                            Label("Show Translations", systemImage: "translate")
                        }
                        .toggleStyle(.button)
                        .accessibilityLabel("Show Translations")
                        .accessibilityValue(showTranslations ? "On" : "Off")
                    }
                }
            }
        }
    }

    private func line(_ unit: PublishedStoryAdapter.Unit) -> some View {
        let isActive = unit.id == activeUnitID
        return VStack(alignment: .leading, spacing: 4) {
            if let speaker = unit.speaker {
                Text(speaker.name).font(.caption.bold()).foregroundStyle(.secondary)
            }
            Text(unit.text).font(.body)
            if showTranslations, let translation = unit.translation {
                Text(translation).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isActive ? PlayerTheme.accent.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
