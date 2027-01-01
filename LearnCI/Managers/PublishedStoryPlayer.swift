import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit

/// Plays a published story continuously or one text unit at a time.
/// Holds audio focus through `AudioManager`, which forwards lock-screen commands.
@Observable
final class PublishedStoryPlayer: NSObject, ExternalAudioController {
    typealias Plan = PublishedStoryPlaybackPlan

    /// What the sections are: the story's reading sections or its podcast episodes.
    enum Mode: Equatable {
        case story, episodes
        /// One scene's audio, looped `loopTarget` times, for guided study.
        case study(sceneID: String)
    }

    private(set) var story: PublishedStoryAdapter?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var sectionIndex = 0
    private(set) var highlight: Plan.Highlight?
    private(set) var errorMessage: String?
    private(set) var mode: Mode = .story
    /// Playback speed. Applies to every item and survives track changes.
    private(set) var rate: Float = 1.0
    /// True while a single text unit is playing outside continuous playback.
    private(set) var isPlayingSingleUnit = false
    /// Seconds elapsed in the current section.
    private(set) var sectionElapsed: Double = 0
    /// True after the reader was left with audio still playing.
    var isInBackground = false
    /// Study mode: passes through the scene audio finished so far, and passes to play.
    private(set) var completedLoops = 0
    private(set) var loopTarget = 1

    @ObservationIgnored private let audioManager: AudioManager
    @ObservationIgnored private let mediaCache: PublishedStoryMediaCache
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var effects: [AVAudioPlayer] = []
    @ObservationIgnored private var itemIndex = 0
    @ObservationIgnored private var currentItem: Plan.Item?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var effectTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var artwork: MPMediaItemArtwork?
    @ObservationIgnored private var resumePoint: (section: Int, item: Int, time: Double)?
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var studySections: [Plan.Section] = []

    /// Where listening stood, across the whole story. Reported for reading sections only.
    struct ListeningProgress {
        let story: PublishedStoryAdapter
        let sectionIndex: Int
        let sectionTitle: String
        /// Seconds from the start of the story.
        let position: Double
        let duration: Double
        let isComplete: Bool
    }

    /// Called when listening pauses, stops, changes section, finishes, and every few seconds while playing.
    @ObservationIgnored var progressSink: ((ListeningProgress) -> Void)?
    /// Asked on first play of a story: the section and seconds within it to pick up from.
    @ObservationIgnored var resumeProvider: ((PublishedStoryAdapter) -> (section: Int, seconds: Double)?)?
    @ObservationIgnored private var lastProgressReport = Date.distantPast

    init(audioManager: AudioManager, mediaCache: PublishedStoryMediaCache) {
        self.audioManager = audioManager
        self.mediaCache = mediaCache
        super.init()
    }

    var sections: [Plan.Section] {
        guard let story else { return [] }
        switch mode {
        case .story: return story.playback.sections
        case .episodes: return story.episodes.sections
        case .study: return studySections
        }
    }
    var currentSection: Plan.Section? { sections.indices.contains(sectionIndex) ? sections[sectionIndex] : nil }
    var sectionDuration: Double { Double(currentSection?.durationMs ?? 0) / 1000 }
    var hasPrevious: Bool { sectionIndex > 0 }
    var hasNext: Bool { sectionIndex + 1 < sections.count }
    var isActive: Bool { hasStarted || isPlayingSingleUnit }

    func isCurrent(_ story: PublishedStoryAdapter, mode: Mode = .story) -> Bool {
        self.story?.rowID == story.rowID && self.story?.package.contentHash == story.package.contentHash && self.mode == mode
    }

    /// Makes `story` current in `mode`. Keeps playback when the same story and mode are already loaded;
    /// otherwise whatever was playing stops first, so reading sections and episodes never overlap.
    func attach(_ story: PublishedStoryAdapter, mode: Mode = .story) {
        guard !isCurrent(story, mode: mode) else { return }
        stop()
        self.story = story
        self.mode = mode
    }

    /// Makes one scene's audio current for study and loops it `loops` times. Whatever was playing stops first.
    func attachStudy(_ story: PublishedStoryAdapter, sceneID: String, loops: Int) {
        stop()
        self.story = story
        mode = .study(sceneID: sceneID)
        loopTarget = max(1, loops)
        let items = story.playback.sceneItems[sceneID] ?? []
        let chapterID = story.pages.first { $0.sceneID == sceneID }?.chapterID ?? ""
        studySections = items.isEmpty ? [] : [Plan.Section(id: sceneID, chapterID: chapterID,
                                                          title: story.scene(sceneID)?.title ?? story.metadata.title, items: items)]
    }

    func setRate(_ value: Float) {
        rate = value
        player?.rate = value
        updateNowPlaying()
    }

    // MARK: Controls

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard let story, story.hasAudio else { return }
        audioManager.claimExternalControl(self)
        loadArtworkIfNeeded()
        errorMessage = nil
        consecutiveFailures = 0
        isPlaying = true
        if let player {
            player.play()
            effects.forEach { $0.play() }
            startTicking()
            updateNowPlaying()
        } else if loadTask == nil {
            hasStarted = true
            if mode == .story, sectionIndex == 0, itemIndex == 0,
               let point = resumeProvider?(story), sections.indices.contains(point.section) {
                start(section: point.section, item: 0, at: 0)
                if point.seconds > 0 { seek(to: point.seconds) }
            } else {
                start(section: sectionIndex, item: itemIndex, at: 0)
            }
        }
    }

    func pause() {
        reportProgress()
        isPlaying = false
        player?.pause()
        effects.forEach { $0.pause() }
        stopTicking()
        updateNowPlaying()
    }

    func stop() {
        reportProgress()
        teardown()
        audioManager.releaseExternalControl(self)
        artworkTask?.cancel()
        artworkTask = nil
        artwork = nil
        story = nil
        sectionIndex = 0
        itemIndex = 0
        sectionElapsed = 0
        highlight = nil
        errorMessage = nil
        resumePoint = nil
        isPlayingSingleUnit = false
        isInBackground = false
        hasStarted = false
        mode = .story
        studySections = []
        completedLoops = 0
        loopTarget = 1
    }

    @discardableResult
    func next() -> Bool {
        guard hasNext else { return false }
        jump(toSection: sectionIndex + 1)
        return true
    }

    @discardableResult
    func previous() -> Bool {
        guard hasPrevious else { return false }
        jump(toSection: sectionIndex - 1)
        return true
    }

    func jump(toSection index: Int, at seconds: Double = 0) {
        guard sections.indices.contains(index) else { return }
        audioManager.claimExternalControl(self)
        loadArtworkIfNeeded()
        leaveSingleUnit()
        errorMessage = nil
        consecutiveFailures = 0
        hasStarted = true
        isPlaying = true
        start(section: index, item: 0, at: 0)
        if seconds > 0 { seek(to: seconds) }
    }

    func skip(by seconds: Double) {
        seek(to: sectionElapsed + seconds)
    }

    /// Seeks within the current section.
    func seek(to seconds: Double) {
        if isPlayingSingleUnit {
            guard let player else { return }
            player.currentTime = min(max(0, seconds), player.duration)
            tick()
            updateNowPlaying()
            return
        }
        guard let section = currentSection, hasStarted else { return }
        var remaining = min(max(0, seconds), max(0, sectionDuration - 0.1))
        var target = section.items.count - 1
        for (index, item) in section.items.enumerated() {
            let duration = Double(item.durationMs) / 1000
            if remaining < duration { target = index; break }
            if index < target { remaining -= duration }
        }
        if target == itemIndex, let player {
            player.currentTime = min(remaining, player.duration)
            tick()
            updateNowPlaying()
        } else {
            start(section: sectionIndex, item: target, at: remaining)
        }
    }

    /// Plays one text unit from its own clip, then returns to the continuous position.
    func playUnit(_ unitID: String) {
        guard let story, let clip = story.clip(forUnit: unitID), let asset = story.asset(clip.audioAssetID),
              let item = Plan.clipItem(clip, assets: [asset.id: asset]) else { return }
        audioManager.claimExternalControl(self)
        loadArtworkIfNeeded()
        if !isPlayingSingleUnit, hasStarted {
            resumePoint = (sectionIndex, itemIndex, player?.currentTime ?? 0)
        }
        isPlayingSingleUnit = true
        errorMessage = nil
        consecutiveFailures = 0
        isPlaying = true
        highlight = Plan.Highlight(textUnitID: unitID, tokenID: nil)
        load(item, at: 0)
    }

    // MARK: Loading

    private func start(section: Int, item: Int, at time: Double) {
        guard sections.indices.contains(section), sections[section].items.indices.contains(item) else { return }
        let changedSection = section != sectionIndex
        sectionIndex = section
        itemIndex = item
        let next = sections[section].items[item]
        sectionElapsed = offset(ofItem: item) + time
        highlight = next.highlight(atMs: Int(time * 1000))
        load(next, at: time)
        prefetchFollowing()
        if changedSection { reportProgress(force: true) }
    }

    private func load(_ item: Plan.Item, at time: Double) {
        teardown(keepPlaying: true)
        currentItem = item
        isLoading = true
        updateNowPlaying()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let url = try await mediaCache.audioURL(for: item.asset)
                guard !Task.isCancelled else { return }
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = self
                player.enableRate = true
                player.rate = rate
                player.prepareToPlay()
                if time > 0 { player.currentTime = min(time, player.duration) }
                self.player = player
                loadTask = nil
                isLoading = false
                consecutiveFailures = 0
                if isPlaying {
                    guard player.play() else { throw PublishedStoryMediaError.downloadFailed }
                    if time == 0 { playCues(item.cuesBefore) }
                    startTicking()
                }
                tick()
                updateNowPlaying()
            } catch {
                guard !Task.isCancelled else { return }
                loadTask = nil
                isLoading = false
                handleFailure()
            }
        }
    }

    private func handleFailure() {
        player = nil
        currentItem = nil
        consecutiveFailures += 1
        errorMessage = "Some audio for this story isn't available. You can keep reading."
        if isPlayingSingleUnit {
            finishSingleUnit()
            return
        }
        // Skip a missing clip, but give up after repeated failures such as being offline.
        if isPlaying, consecutiveFailures < 3, advance() { return }
        isPlaying = false
        updateNowPlaying()
    }

    private func prefetchFollowing() {
        guard let (section, item) = followingPosition() else { return }
        let asset = sections[section].items[item].asset
        guard mediaCache.cachedAudioURL(for: asset) == nil else { return }
        Task { [mediaCache] in _ = try? await mediaCache.audioURL(for: asset) }
    }

    private func followingPosition() -> (Int, Int)? {
        guard let section = currentSection else { return nil }
        if itemIndex + 1 < section.items.count { return (sectionIndex, itemIndex + 1) }
        return hasNext ? (sectionIndex + 1, 0) : nil
    }

    private func advance() -> Bool {
        guard let (section, item) = followingPosition() else { return false }
        start(section: section, item: item, at: 0)
        return true
    }

    private func offset(ofItem index: Int) -> Double {
        Double(currentSection?.items.prefix(index).reduce(0) { $0 + $1.durationMs } ?? 0) / 1000
    }

    // MARK: Completion

    fileprivate func itemFinished(_ finished: ObjectIdentifier) {
        guard let player, ObjectIdentifier(player) == finished else { return }
        if isPlayingSingleUnit {
            finishSingleUnit()
            return
        }
        if let item = currentItem { playCues(item.cuesAfter) }
        if !advance() {
            completedLoops += 1
            if case .study = mode, completedLoops < loopTarget {
                start(section: 0, item: 0, at: 0)
                return
            }
            reportProgress(complete: true)
            teardown(keepEffects: true)
            audioManager.releaseExternalControl(self)
            sectionIndex = 0
            itemIndex = 0
            sectionElapsed = 0
            highlight = nil
            hasStarted = false
            isInBackground = false
        }
    }

    private func leaveSingleUnit() {
        isPlayingSingleUnit = false
        resumePoint = nil
    }

    private func finishSingleUnit() {
        let point = resumePoint
        teardown()
        leaveSingleUnit()
        highlight = nil
        if let point {
            start(section: point.section, item: point.item, at: point.time)
        } else {
            audioManager.releaseExternalControl(self)
            isInBackground = false
        }
    }

    // MARK: Sound cues

    private func playCues(_ cues: [Plan.Cue]) {
        for cue in cues {
            let id = UUID()
            effectTasks[id] = Task { [weak self] in
                guard let self else { return }
                defer { effectTasks[id] = nil }
                guard let url = try? await mediaCache.audioURL(for: cue.asset), !Task.isCancelled,
                      let effect = try? AVAudioPlayer(contentsOf: url) else { return }
                effect.volume = Float(min(max(cue.volume, 0), 1))
                effects.removeAll { !$0.isPlaying }
                effects.append(effect)
                effect.play()
            }
        }
    }

    // MARK: Progress

    private func startTicking() {
        stopTicking()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                guard let self, !Task.isCancelled else { return }
                tick()
            }
        }
    }

    private func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
    }

    private func tick() {
        guard let player, let currentItem else { return }
        let time = player.currentTime
        let next = currentItem.highlight(atMs: Int(time * 1000))
        if next != highlight { highlight = next }
        let elapsed = isPlayingSingleUnit ? time : offset(ofItem: itemIndex) + time
        if abs(elapsed - sectionElapsed) >= 0.25 || !isPlaying { sectionElapsed = elapsed }
        if isPlaying, Date().timeIntervalSince(lastProgressReport) >= 10 { reportProgress() }
    }

    /// Reports how far into the whole story listening has reached.
    private func reportProgress(complete: Bool = false, force: Bool = false) {
        guard mode == .story, hasStarted, !isPlayingSingleUnit, let story, let section = currentSection,
              let sink = progressSink else { return }
        lastProgressReport = Date()
        let elapsed = player.map { offset(ofItem: itemIndex) + $0.currentTime } ?? sectionElapsed
        let before = sections.prefix(sectionIndex).reduce(0) { $0 + $1.durationMs }
        let total = sections.reduce(0) { $0 + $1.durationMs }
        sink(ListeningProgress(
            story: story,
            sectionIndex: sectionIndex,
            sectionTitle: section.title,
            position: Double(before) / 1000 + elapsed,
            duration: Double(total) / 1000,
            isComplete: complete
        ))
    }

    private func teardown(keepPlaying: Bool = false, keepEffects: Bool = false) {
        loadTask?.cancel()
        loadTask = nil
        stopTicking()
        player?.delegate = nil
        player?.stop()
        player = nil
        currentItem = nil
        isLoading = false
        if !keepPlaying { isPlaying = false }
        if !keepPlaying && !keepEffects {
            effectTasks.values.forEach { $0.cancel() }
            effectTasks.removeAll()
            effects.forEach { $0.stop() }
            effects.removeAll()
        }
    }

    // MARK: Now playing

    private func loadArtworkIfNeeded() {
        guard artwork == nil, artworkTask == nil,
              let url = mediaCache.resolver.url(forPackagePath: story?.cover?.storagePath) else { return }
        artworkTask = Task { [weak self] in
            guard let self, let image = await mediaCache.image(for: url), !Task.isCancelled else { return }
            artwork = Self.makeArtwork(image)
            updateNowPlaying()
        }
    }

    /// MediaPlayer calls the handler off the main thread.
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func updateNowPlaying() {
        guard let story, audioManager.externalController === self else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentSection?.title ?? story.metadata.title,
            MPMediaItemPropertyArtist: story.metadata.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: sectionElapsed,
            MPMediaItemPropertyPlaybackDuration: isPlayingSingleUnit ? (player?.duration ?? 0) : sectionDuration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying && !isLoading ? Double(rate) : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        audioManager.setExternalTrackCommandAvailability(hasPrevious: hasPrevious, hasNext: hasNext)
    }
}

extension PublishedStoryPlayer: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.itemFinished(id) }
    }
}
