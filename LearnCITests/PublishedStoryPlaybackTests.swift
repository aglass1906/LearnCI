import XCTest
@testable import LearnCI

final class PublishedStoryPlaybackTests: XCTestCase {
    typealias V1 = PublishedStoryV1

    private func track(_ id: String, chapter: String, scene: String? = nil, clips: [V1.SpokenUnit]) -> V1.AudioTrack {
        var start = 500
        var offsets: [V1.AudioOffset] = []
        for clip in clips {
            offsets.append(V1.AudioOffset(spokenUnitID: clip.id, startMs: start, endMs: start + clip.durationMs))
            start += clip.durationMs
        }
        return V1.AudioTrack(id: id, chapterID: chapter, sceneID: scene, languageCode: "es", audioAssetID: "aud_1",
                             durationMs: start, offsets: offsets)
    }

    func testClipsPlayInReadingOrderWithCues() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        package.audioManifest.spokenUnits.reverse()
        let sections = PublishedStoryFixture.adapt(package).playback.sections
        XCTAssertEqual(sections.count, 6)
        XCTAssertEqual(sections.flatMap(\.items).map(\.id), (1...12).map { "su_\($0)" })
        XCTAssertEqual(sections[2].items.map(\.id), ["su_3", "su_4", "su_5", "su_6"])
        XCTAssertEqual(sections[0].items[0].cuesBefore.map(\.id), ["sfx_1"])
    }

    func testTracksTakePrecedenceAndDropCues() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        let clips = package.audioManifest.spokenUnits
        let chapter = package.chapters[1]
        package.audioManifest.chapterTracks = [
            track("prologue", chapter: "ch_prologue", clips: [clips[0]]),
            track("chapter", chapter: chapter.id, clips: Array(clips[2...5]))
        ]
        package.audioManifest.introTracks = [track("intro", chapter: chapter.id, scene: chapter.scenes[0].id, clips: [clips[1]])]
        package.audioManifest.sceneTracks = [
            track("ignored", chapter: chapter.id, scene: chapter.scenes[1].id, clips: [clips[2]]),
            track("scene", chapter: package.chapters[2].id, scene: package.chapters[2].scenes[1].id, clips: [clips[7], clips[8]])
        ]
        try PublishedStoryValidator.validate(package)

        let sections = PublishedStoryFixture.adapt(package).playback.sections
        XCTAssertEqual(sections[0].items.map(\.source), [.chapterTrack])
        XCTAssertTrue(sections[0].items[0].cuesBefore.isEmpty)
        XCTAssertEqual(sections[1].items.map(\.id), ["intro"])
        XCTAssertEqual(sections[1].items[0].source, .introTrack)
        XCTAssertEqual(sections[2].items.map(\.id), ["chapter"])
        XCTAssertEqual(sections[4].items.map(\.id), ["scene", "su_10", "su_11"])
    }

    func testHighlightUsesTrackOffsets() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        let clips = Array(package.audioManifest.spokenUnits[2...3])
        package.audioManifest.chapterTracks = [track("chapter", chapter: package.chapters[1].id, clips: clips)]
        let item = PublishedStoryFixture.adapt(package).playback.sections[2].items[0]

        // First clip starts at 500 ms, second at 2100 ms.
        XCTAssertEqual(item.highlight(atMs: 100), .init(textUnitID: clips[0].textUnitIDs[0], tokenID: nil))
        XCTAssertEqual(item.highlight(atMs: 750), .init(textUnitID: clips[0].textUnitIDs[0], tokenID: clips[0].wordTimings[1].tokenID))
        XCTAssertEqual(item.highlight(atMs: 2150), .init(textUnitID: clips[1].textUnitIDs[0], tokenID: clips[1].wordTimings[0].tokenID))
    }

    func testHighlightWithoutWordTimings() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        package.audioManifest.spokenUnits[0].wordTimings = []
        let clip = package.audioManifest.spokenUnits[0]
        let item = PublishedStoryFixture.adapt(package).playback.sections[0].items[0]
        XCTAssertEqual(item.highlight(atMs: 300), .init(textUnitID: clip.textUnitIDs[0], tokenID: nil))
    }

    // MARK: Player

    private func silentWAV(seconds: Int = 3) -> Data {
        let rate = 8000
        let size = rate * seconds * 2
        var data = Data()
        func put(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        func put32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        put("RIFF"); put32(36 + size); put("WAVEfmt "); put32(16); put16(1); put16(1)
        put32(rate); put32(rate * 2); put16(2); put16(16); put("data"); put32(size)
        data.append(Data(count: size))
        return data
    }

    private func playableStory(_ audio: Data) throws -> PublishedStoryAdapter {
        var package = try PublishedStoryFixture.package("audio_story")
        for index in package.audioManifest.assets.indices {
            package.audioManifest.assets[index].storagePath = "audio-stories/a\(index).wav"
            package.audioManifest.assets[index].contentHash = "sha256:" + PublishedStoryStorage.sha256(audio)
        }
        return PublishedStoryFixture.adapt(package)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertTrue(condition())
    }

    func testPlayerControlsAndExclusiveAudioFocus() async throws {
        let audio = silentWAV()
        let cache = PublishedStoryMediaCache(directory: PublishedStoryFixture.tempDirectory()) { _ in audio }
        defer { cache.clear() }
        let manager = AudioManager.shared
        let player = PublishedStoryPlayer(audioManager: manager, mediaCache: cache)
        let story = try playableStory(audio)

        player.attach(story)
        XCTAssertFalse(player.previous())
        player.play()
        try await waitUntil { !player.isLoading }
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(manager.externalController === player)
        XCTAssertEqual(player.highlight?.textUnitID, story.pages[0].units[0].id)

        player.pause()
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(player.next())
        XCTAssertEqual(player.sectionIndex, 1)
        XCTAssertTrue(player.previous())
        XCTAssertEqual(player.sectionIndex, 0)

        let unit = story.pages[3].units[0].id
        player.playUnit(unit)
        XCTAssertTrue(player.isPlayingSingleUnit)
        XCTAssertEqual(player.highlight?.textUnitID, unit)
        try await waitUntil { !player.isLoading }

        // Other audio taking over stops the story.
        let other = try XCTUnwrap(cache.cachedAudioURL(for: story.package.audioManifest.assets[0]))
        manager.streamAudio(url: other)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.story)
        XCTAssertNil(manager.externalController)

        // Starting the story stops the other audio.
        player.attach(story)
        player.play()
        XCTAssertNil(manager.streamPlayer)
        player.stop()
        XCTAssertNil(manager.externalController)
    }

    func testMissingAudioReportsErrorAndStops() async throws {
        let cache = PublishedStoryMediaCache(directory: PublishedStoryFixture.tempDirectory()) { _ in
            throw PublishedStoryMediaError.downloadFailed
        }
        let player = PublishedStoryPlayer(audioManager: .shared, mediaCache: cache)
        player.attach(try playableStory(Data("x".utf8)))
        player.play()
        try await waitUntil { !player.isPlaying }
        XCTAssertNotNil(player.errorMessage)
        player.stop()
    }
}
