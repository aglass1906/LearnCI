import SwiftUI
import SwiftData
import Combine

struct PodcastSessionView: View {
    let initialEpisodes: [PodcastEpisode]
    let sessionMinutes: Int
    var resumingFromIndex: Int = 0

    @Environment(AudioManager.self) private var audioManager
    @Environment(AuthManager.self) private var authManager
    @Environment(PlaybackQueueManager.self) private var playbackQueue
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var episodes: [PodcastEpisode] = []
    @State private var currentIndex: Int = 0
    @State private var isPlaying = false
    @State private var sliderValue: Double = 0
    @State private var duration: Double = 0
    @State private var playbackRate: Float = 1.0
    @State private var sessionStartTime: Date?
    @State private var elapsedSessionMinutes: Int = 0
    @State private var sessionComplete = false
    @State private var manuallyPaused = false
    @State private var toastMessage: String?
    @State private var completedMinutes: Int? = nil  // non-nil triggers completion alert
    @State private var isPlayerMinimized = false
    @State private var queueSessionID = UUID()

    let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    private var currentEpisode: PodcastEpisode? {
        guard currentIndex >= 0 && currentIndex < episodes.count else { return nil }
        return episodes[currentIndex]
    }

    private var upNextEpisodes: [PodcastEpisode] {
        guard currentIndex + 1 < episodes.count else { return [] }
        return Array(episodes[(currentIndex + 1)...])
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 16) {
                            // Session Progress
                            sessionProgressView

                            // Current Episode Artwork
                            if let episode = currentEpisode {
                                currentEpisodeView(episode)
                            }

                            // Up Next
                            if !upNextEpisodes.isEmpty {
                                upNextView
                            }

                            // End Session
                            Button(action: endSession) {
                                Text("End Session")
                                    .font(.subheadline)
                                    .foregroundColor(.red)
                            }
                            .padding(.top, 8)

                            // Spacer for player bar
                            Color.clear.frame(height: 160)
                        }
                        .padding(.top, 12)
                    }

                    // Sticky Player Bar
                    AudioPlayerBar(
                        isPlaying: $isPlaying,
                        sliderValue: $sliderValue,
                        duration: duration,
                        playbackRate: $playbackRate,
                        ambientVolume: .constant(0),
                        isAmbientPlaying: false,
                        isBuffering: audioManager.streamIsBuffering,
                        bufferingLabel: "Loading episode…",
                        isMinimized: isPlayerMinimized,
                        onPlayPause: togglePlay,
                        onSkipForward: skipForward,
                        onSkipBackward: skipBackward,
                        onSeek: seekTo,
                        onChangeRate: setRate,
                        onExpand: expandPlayerController,
                        onMinimize: minimizePlayerController
                    )
                }

                // Toast
                if let message = toastMessage {
                    Text(message)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial)
                        .cornerRadius(20)
                        .shadow(radius: 4)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .onAppear {
                minimizePlayerForLandscapeIfNeeded(geometry.size)
            }
            .onChange(of: geometry.size) { _, newSize in
                minimizePlayerForLandscapeIfNeeded(newSize)
            }
        }
        .navigationTitle("Listening Session")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            episodes = initialEpisodes
            currentIndex = resumingFromIndex
            sessionStartTime = Date()
            configureSharedQueue()
            prepareCurrentEpisode()
        }
        .onDisappear {
            saveCurrentEpisodeProgress()
            saveSessionState()
            // Don't stop audio if the app is just going to the background (phone lock, etc.)
            // Only stop if the user actually navigated away from the session.
            if scenePhase == .active {
                playbackQueue.endControlledSession(id: queueSessionID)
                audioManager.stopStream()
                logSessionActivity()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                saveCurrentEpisodeProgress()
                saveSessionState()
            }
        }
        .alert("Session Complete 🎉", isPresented: Binding(
            get: { completedMinutes != nil },
            set: { if !$0 { completedMinutes = nil } }
        )) {
            Button("Done") {
                completedMinutes = nil
                dismiss()
            }
        } message: {
            if let mins = completedMinutes {
                Text("You listened for \(mins) minute\(mins == 1 ? "" : "s").\nActivity has been saved.")
            }
        }
        .onReceive(timer) { _ in
            guard audioManager.streamPlayer != nil else { return }
            sliderValue = audioManager.streamCurrentTime
            isPlaying = audioManager.isStreaming

            if duration == 0 && audioManager.streamDuration > 0 {
                duration = audioManager.streamDuration
            }

            // Update session elapsed time
            if let start = sessionStartTime {
                elapsedSessionMinutes = Int(Date().timeIntervalSince(start) / 60)
            }

            // Detect episode finished (auto-advance)
            if audioManager.streamFinished && !manuallyPaused {
                audioManager.streamFinished = false
                advanceToNextEpisode()
            }

            // Check if session time is up
            if !sessionComplete && elapsedSessionMinutes >= sessionMinutes {
                sessionComplete = true
                showToast("Session goal reached! Finishing current episode...")
            }
        }
    }

    // MARK: - Views

    private var sessionProgressView: some View {
        VStack(spacing: 6) {
            HStack {
                Image(systemName: "timer")
                    .foregroundColor(.blue)
                Text("\(elapsedSessionMinutes) of \(sessionMinutes) min")
                    .font(.subheadline.bold())
                if sessionComplete {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                }
            }

            ProgressView(value: min(Double(elapsedSessionMinutes), Double(sessionMinutes)), total: Double(sessionMinutes))
                .tint(sessionComplete ? .green : .blue)
                .padding(.horizontal, 40)

            Text("Episode \(currentIndex + 1) of \(episodes.count)")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 8)
    }

    private func currentEpisodeView(_ episode: PodcastEpisode) -> some View {
        VStack(spacing: 12) {
            ZStack {
                CachedAsyncImage(url: URL(string: episode.show?.artworkUrl ?? "")) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.secondary.opacity(0.2))
                        .overlay(Image(systemName: "headphones").font(.system(size: 50)).foregroundColor(.secondary))
                }
                .id(episode.id)
                .frame(width: 220, height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(radius: 6)

                if audioManager.streamIsBuffering {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.black.opacity(0.45))
                        .frame(width: 220, height: 220)
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(.white)
                        Text("Loading episode…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                }
            }

            VStack(spacing: 4) {
                Text(episode.title)
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                if let showTitle = episode.show?.title {
                    Text(showTitle)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal)

            // Next Episode Button
            if currentIndex + 1 < episodes.count {
                Button {
                    saveCurrentEpisodeProgress()
                    advanceToNextEpisode()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "forward.fill")
                        Text("Next Episode")
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.1))
                    .foregroundColor(.blue)
                    .clipShape(Capsule())
                }
            }
        }
    }

    private var upNextView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Up Next")
                .font(.headline)
                .padding(.horizontal)

            ForEach(Array(upNextEpisodes.enumerated()), id: \.element.id) { index, episode in
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                        .frame(width: 20)

                    CachedAsyncImage(url: URL(string: episode.show?.artworkUrl ?? "")) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.secondary.opacity(0.2))
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(episode.title)
                            .font(.subheadline)
                            .lineLimit(1)
                        if let showTitle = episode.show?.title {
                            Text(showTitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if episode.duration > 0 {
                        Text(formatDuration(episode.duration))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal)
            }
        }
        .padding(.top, 8)
    }

    // MARK: - Audio Logic

    private func prepareCurrentEpisode() {
        guard let episode = currentEpisode,
              let url = episode.playableAudioURL else { return }

        audioManager.streamAudio(url: url, startAt: episode.playbackPosition)
        duration = episode.duration
        isPlaying = false
        sliderValue = episode.playbackPosition

        audioManager.updateStreamNowPlayingInfo(
            title: episode.title,
            artist: episode.show?.title ?? "Podcast"
        )
        synchronizeSharedQueue()

        // Load artwork for lock screen / Dynamic Island
        if let artworkUrlStr = episode.show?.artworkUrl,
           let artworkUrl = URL(string: artworkUrlStr) {
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: artworkUrl),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        audioManager.updateStreamNowPlayingInfo(artworkImage: image)
                    }
                }
            }
        }
    }

    private func playCurrentEpisode() {
        if audioManager.streamPlayer == nil {
            prepareCurrentEpisode()
        }
        audioManager.playStream()
        isPlaying = true
        manuallyPaused = false
    }

    private func advanceToNextEpisode() {
        // Mark current as played
        if let episode = currentEpisode {
            episode.isPlayed = true
            episode.playbackPosition = 0
            episode.isSynced = false
        }

        if currentIndex + 1 < episodes.count && !(sessionComplete && audioManager.streamFinished) {
            currentIndex += 1
            sliderValue = 0
            duration = 0
            prepareCurrentEpisode()
            playCurrentEpisode()
        } else {
            // Session done - all episodes played through
            isPlaying = false
            playbackQueue.endControlledSession(id: queueSessionID)
            audioManager.stopStream()
            clearSessionState()
            logSessionActivity()
            let mins = sessionStartTime.map { Int(Date().timeIntervalSince($0) / 60) } ?? 0
            completedMinutes = mins
        }

        try? modelContext.save()
    }

    private func configureSharedQueue() {
        let queueItems = episodes.compactMap(makeQueueItem)
        guard let episode = currentEpisode,
              let currentItem = queueItems.first(where: { $0.id == queueID(for: episode) }) else { return }

        audioManager.onStreamFinished = nil
        playbackQueue.beginControlledSession(
            id: queueSessionID,
            items: queueItems,
            current: currentItem,
            onSelect: { itemID in selectEpisodeFromSharedQueue(itemID) },
            onNext: { selectAdjacentEpisode(offset: 1) },
            onPrevious: { selectAdjacentEpisode(offset: -1) }
        )
    }

    private func synchronizeSharedQueue() {
        guard let episode = currentEpisode else { return }
        playbackQueue.synchronizeControlledSession(
            id: queueSessionID,
            currentItemID: queueID(for: episode)
        )
    }

    private func selectEpisodeFromSharedQueue(_ itemID: String) -> Bool {
        guard let index = episodes.firstIndex(where: { queueID(for: $0) == itemID }) else { return false }
        return selectEpisode(at: index)
    }

    private func selectAdjacentEpisode(offset: Int) -> Bool {
        selectEpisode(at: currentIndex + offset)
    }

    private func selectEpisode(at index: Int) -> Bool {
        guard episodes.indices.contains(index), index != currentIndex else { return false }
        saveCurrentEpisodeProgress()
        audioManager.streamFinished = false
        currentIndex = index
        sliderValue = 0
        duration = 0
        manuallyPaused = false
        prepareCurrentEpisode()
        playCurrentEpisode()
        return true
    }

    private func makeQueueItem(_ episode: PodcastEpisode) -> CarPlayMediaItem? {
        guard let url = episode.playableAudioURL else { return nil }
        return CarPlayMediaItem(
            id: queueID(for: episode),
            kind: .podcast,
            title: episode.title,
            subtitle: episode.show?.title ?? "Podcast",
            url: url,
            duration: episode.duration,
            resumePosition: episode.playbackPosition,
            date: episode.publishedDate,
            artworkURL: episode.show?.artworkUrl.flatMap(URL.init(string:))
        )
    }

    private func queueID(for episode: PodcastEpisode) -> String {
        "podcast:\(episode.id.uuidString)"
    }

    private func saveCurrentEpisodeProgress() {
        guard let episode = currentEpisode else { return }
        let currentTime = audioManager.streamCurrentTime
        episode.playbackPosition = currentTime
        episode.isSynced = false

        // Mark as played if near end
        if duration > 0 && (currentTime >= duration - 30 || currentTime / duration > 0.95) {
            episode.isPlayed = true
        }

        try? modelContext.save()
    }

    private func endSession() {
        saveCurrentEpisodeProgress()
        clearSessionState()
        playbackQueue.endControlledSession(id: queueSessionID)
        audioManager.stopStream()
        logSessionActivity()
        let mins = sessionStartTime.map { Int(Date().timeIntervalSince($0) / 60) } ?? 0
        completedMinutes = mins
    }

    private func logSessionActivity() {
        guard let start = sessionStartTime else { return }
        let minutes = Int(Date().timeIntervalSince(start) / 60)
        guard minutes > 0 else { return }

        // Build comment with each episode listened to
        let episodeLines = episodes.prefix(currentIndex + 1).map { episode -> String in
            let show = episode.show?.title ?? "Unknown Show"
            return "\(show) · \(episode.title)"
        }
        let comment = episodeLines.joined(separator: "\n")

        let language = currentEpisode?.show?.language ?? .spanish

        let activity = UserActivity(
            date: start,
            minutes: minutes,
            activityType: .podcasts,
            language: language,
            userID: authManager.currentUser,
            comment: comment
        )
        modelContext.insert(activity)
        try? modelContext.save()
    }

    // MARK: - Playback Controls

    private func togglePlay() {
        if audioManager.isStreaming {
            audioManager.pauseStream()
            isPlaying = false
            manuallyPaused = true
        } else {
            if audioManager.streamPlayer == nil {
                playCurrentEpisode()
            } else {
                audioManager.playStream()
                isPlaying = true
                manuallyPaused = false
            }
        }
        audioManager.updateStreamNowPlayingInfo()
    }

    private func skipForward() {
        let newTime = min(duration, audioManager.streamCurrentTime + 10)
        audioManager.seekStream(to: newTime)
        sliderValue = newTime
        audioManager.updateStreamNowPlayingInfo()
    }

    private func skipBackward() {
        let newTime = max(0, audioManager.streamCurrentTime - 10)
        audioManager.seekStream(to: newTime)
        sliderValue = newTime
        audioManager.updateStreamNowPlayingInfo()
    }

    private func seekTo(_ value: Double) {
        audioManager.seekStream(to: value)
        sliderValue = value
        audioManager.updateStreamNowPlayingInfo()
    }

    private func setRate(_ rate: Float) {
        playbackRate = rate
        audioManager.setStreamRate(rate)
        audioManager.updateStreamNowPlayingInfo()
    }

    // MARK: - Helpers

    private func minimizePlayerController() {
        guard !isPlayerMinimized else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            isPlayerMinimized = true
        }
    }

    private func expandPlayerController() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            isPlayerMinimized = false
        }
    }

    private func minimizePlayerForLandscapeIfNeeded(_ size: CGSize) {
        guard size.width > size.height else { return }
        minimizePlayerController()
    }

    private func showToast(_ message: String) {
        withAnimation(.easeInOut(duration: 0.3)) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            withAnimation(.easeInOut(duration: 0.3)) {
                toastMessage = nil
            }
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        if h > 0 {
            return "\(h)h \(m)m"
        }
        return "\(m) min"
    }

    // MARK: - Session State Persistence

    private func saveSessionState() {
        guard !episodes.isEmpty else { return }
        let ids = episodes.map { $0.id.uuidString }
        BackendStorage.currentDefaults.set(ids, forKey: "podcastSession.episodeIDs")
        BackendStorage.currentDefaults.set(currentIndex, forKey: "podcastSession.currentIndex")
        BackendStorage.currentDefaults.set(sessionMinutes, forKey: "podcastSession.minutes")
        if let start = sessionStartTime {
            BackendStorage.currentDefaults.set(start, forKey: "podcastSession.startTime")
        }
    }

    private func clearSessionState() {
        ["podcastSession.episodeIDs", "podcastSession.currentIndex",
         "podcastSession.minutes", "podcastSession.startTime"].forEach {
            BackendStorage.currentDefaults.removeObject(forKey: $0)
        }
    }
}
