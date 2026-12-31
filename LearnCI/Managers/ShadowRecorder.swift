import AVFoundation
import Foundation
import Observation

/// Records and plays back the learner's shadowing takes. Takes live in the temporary directory of this
/// device only, are never uploaded, and are removed when the Shadow stage is left.
@Observable
@MainActor
final class ShadowRecorder: NSObject, AVAudioPlayerDelegate {
    enum Access: Equatable { case unknown, granted, denied }

    private(set) var access: Access = .unknown
    /// The card currently being recorded, if any.
    private(set) var recordingCardID: String?
    /// The card whose take is currently playing, if any.
    private(set) var playingCardID: String?
    /// Cards that have a take.
    private(set) var takenCardIDs: Set<String> = []
    private(set) var errorMessage: String?

    @ObservationIgnored private let requestPermission: () async -> Bool
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var player: AVAudioPlayer?

    init(requestPermission: @escaping () async -> Bool = ShadowRecorder.systemPermission,
         directory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("ShadowTakes-\(UUID().uuidString)", isDirectory: true)) {
        self.requestPermission = requestPermission
        self.directory = directory
    }

    nonisolated static func systemPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    var isRecording: Bool { recordingCardID != nil }

    func url(forCard cardID: String) -> URL {
        directory.appendingPathComponent("\(cardID).m4a")
    }

    /// Asks for microphone access once, then records a take for the card. Returns false when access is denied
    /// or recording could not start.
    @discardableResult
    func startRecording(card cardID: String) async -> Bool {
        stopAll()
        errorMessage = nil
        if access != .granted { access = await requestPermission() ? .granted : .denied }
        guard access == .granted else {
            errorMessage = "Microphone access is off. You can skip Shadow, or allow the microphone in Settings."
            return false
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1
            ]
            let recorder = try AVAudioRecorder(url: url(forCard: cardID), settings: settings)
            guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
            self.recorder = recorder
            recordingCardID = cardID
            return true
        } catch {
            errorMessage = "Recording could not start."
            return false
        }
    }

    /// Ends the recording. Returns the card ID when a take was kept.
    @discardableResult
    func stopRecording() -> String? {
        guard let cardID = recordingCardID else { return nil }
        recorder?.stop()
        recorder = nil
        recordingCardID = nil
        restorePlaybackSession()
        takenCardIDs.insert(cardID)
        return cardID
    }

    func playTake(card cardID: String) {
        stopAll()
        guard takenCardIDs.contains(cardID) else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url(forCard: cardID))
            player.delegate = self
            guard player.play() else { return }
            self.player = player
            playingCardID = cardID
        } catch {
            errorMessage = "The recording could not be played."
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playingCardID = nil
    }

    func stopAll() {
        stopRecording()
        stopPlayback()
    }

    /// Stops everything and deletes the takes.
    func teardown() {
        stopAll()
        takenCardIDs = []
        try? FileManager.default.removeItem(at: directory)
    }

    private func restorePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.player = nil
            self.playingCardID = nil
        }
    }
}
