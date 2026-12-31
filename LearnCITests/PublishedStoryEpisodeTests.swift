import XCTest
@testable import LearnCI

final class PublishedStoryEpisodeTests: XCTestCase {
    typealias V1 = PublishedStoryV1

    private func episodes(_ package: V1.Package) -> [PublishedStoryEpisodePlan.Episode] {
        PublishedStoryFixture.adapt(package).episodes.episodes
    }

    func testEpisodesFollowReadingOrderNotStudioOrder() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        XCTAssertEqual(episodes(package).map(\.id), package.podcast.episodes.map(\.id))
        // Studio writes back-matter episodes before the chapters.
        package.podcast.episodes = [package.podcast.episodes[5]] + package.podcast.episodes[0..<5].reversed()
        let ordered = episodes(package)
        XCTAssertEqual(ordered.map(\.title), ["Prologue", "Introduction", "Chapter 1", "Introduction", "Chapter 2", "Epilogue"])
        XCTAssertEqual(ordered.map(\.kind), [.prologue, .chapterIntro, .chapter, .chapterIntro, .chapter, .epilogue])
    }

    func testEpisodeOfSeveralFilesIsOneSectionWithSummedDuration() throws {
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("audio_story"))
        let chapter = try XCTUnwrap(story.episodes.episodes.first { $0.title == "Chapter 1" })
        XCTAssertEqual(chapter.section.items.count, 4)
        XCTAssertEqual(chapter.durationMs, chapter.section.items.reduce(0) { $0 + $1.durationMs })
        XCTAssertEqual(story.episodes.totalDurationMs, story.episodes.episodes.reduce(0) { $0 + $1.durationMs })
        XCTAssertTrue(story.hasPlayableEpisodes)
        // Clips keep their word timings for highlighting.
        XCTAssertFalse(chapter.section.items[0].spans[0].wordTimings.isEmpty)
        XCTAssertEqual(chapter.section.items[0].highlight(atMs: 0)?.textUnitID, chapter.textUnitIDs[0])
    }

    func testSharedAssetPrefersTrackInTheEpisodesChapter() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        let first = package.chapters[1], second = package.chapters[2]
        let clip = try XCTUnwrap(package.audioManifest.spokenUnits.first { $0.audioAssetID == "aud_3" })
        func track(_ id: String, _ chapter: String) -> V1.AudioTrack {
            V1.AudioTrack(id: id, chapterID: chapter, sceneID: nil, languageCode: "es", audioAssetID: "aud_3", durationMs: 900,
                          offsets: [V1.AudioOffset(spokenUnitID: clip.id, startMs: 0, endMs: 900)])
        }
        package.audioManifest.chapterTracks = [track("t_first", first.id), track("t_second", second.id)]
        package.podcast.episodes[2].audioAssetIDs = ["aud_3"]
        package.podcast.episodes[4].audioAssetIDs = ["aud_3"]
        let result = episodes(package)
        XCTAssertEqual(result.first { $0.chapterID == first.id && $0.kind == .chapter }?.section.items.map(\.id), ["t_first"])
        XCTAssertEqual(result.first { $0.chapterID == second.id && $0.kind == .chapter }?.section.items.map(\.id), ["t_second"])
        XCTAssertEqual(result.first { $0.chapterID == first.id && $0.kind == .chapter }?.section.items[0].source, .chapterTrack)
    }

    func testAssetWithoutTrackFallsBackToSpokenUnitClip() throws {
        let package = try PublishedStoryFixture.package("audio_story")
        let items = episodes(package).flatMap(\.section.items)
        XCTAssertTrue(items.allSatisfy { $0.source == .clip })
    }

    func testEpisodesWithoutAudioAreDroppedAndHideTheAction() throws {
        var package = try PublishedStoryFixture.package("audio_story")
        package.podcast.episodes[2].audioAssetIDs = []
        package.podcast.episodes[3].audioAssetIDs = ["aud_missing"]
        XCTAssertEqual(episodes(package).count, 4)

        var silent = try PublishedStoryFixture.package("audio_story")
        silent.audioManifest.assets = []
        silent.audioManifest.spokenUnits = []
        let story = PublishedStoryFixture.adapt(silent)
        XCTAssertTrue(story.episodes.episodes.isEmpty)
        XCTAssertFalse(story.hasPlayableEpisodes)

        var noCapability = try PublishedStoryFixture.package("audio_story")
        noCapability.learningManifest.capabilities.story.removeAll { $0 == "podcast" }
        noCapability.learningManifest.capabilities.byLanguage = [:]
        XCTAssertFalse(PublishedStoryFixture.adapt(noCapability).hasPlayableEpisodes)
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

    func testSeekingAcrossFilesAndSwitchingModes() async throws {
        let audio = silentWAV()
        let cache = PublishedStoryMediaCache(directory: PublishedStoryFixture.tempDirectory()) { _ in audio }
        defer { cache.clear() }
        let manager = AudioManager.shared
        let player = PublishedStoryPlayer(audioManager: manager, mediaCache: cache)
        let story = try playableStory(audio)

        player.attach(story, mode: .episodes)
        XCTAssertEqual(player.sections.count, 6)
        XCTAssertTrue(player.isCurrent(story, mode: .episodes))
        XCTAssertFalse(player.isCurrent(story))

        // "Chapter 1": clips of 1600, 1200, 1200, 800 ms (4800 ms total).
        player.jump(toSection: 2)
        try await waitUntil { !player.isLoading }
        let chapter = story.episodes.episodes[2]
        player.seek(to: 3.0)
        try await waitUntil { !player.isLoading && player.highlight != nil }
        let spans = chapter.section.items.map { $0.spans[0].textUnitIDs[0] }
        let offsets = chapter.section.items.map { Double($0.durationMs) / 1000 }
        var elapsed = 0.0, expected = 0
        for (index, duration) in offsets.enumerated() where 3.0 >= elapsed { expected = index; elapsed += duration }
        XCTAssertEqual(player.highlight?.textUnitID, spans[expected])
        XCTAssertEqual(player.sectionElapsed, 3.0, accuracy: 0.5)

        player.setRate(1.5)
        XCTAssertEqual(player.rate, 1.5)
        XCTAssertTrue(player.next())
        XCTAssertEqual(player.sectionIndex, 3)

        // Starting the story's own listening replaces episode playback.
        player.attach(story)
        XCTAssertFalse(player.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.mode, .story)
        player.stop()
        XCTAssertNil(manager.externalController)
    }

    func testLastEpisodeEndsAndReleasesAudioFocus() async throws {
        let audio = silentWAV(seconds: 1)
        let cache = PublishedStoryMediaCache(directory: PublishedStoryFixture.tempDirectory()) { _ in audio }
        defer { cache.clear() }
        let manager = AudioManager.shared
        let player = PublishedStoryPlayer(audioManager: manager, mediaCache: cache)
        let story = try playableStory(audio)
        player.attach(story, mode: .episodes)
        player.jump(toSection: 5)
        XCTAssertFalse(player.hasNext)
        XCTAssertFalse(player.next())
        try await waitUntil { !player.isPlaying }
        XCTAssertNil(manager.externalController)
        player.stop()
    }

    func testFailedAudioReportsErrorInEpisodeMode() async throws {
        let cache = PublishedStoryMediaCache(directory: PublishedStoryFixture.tempDirectory()) { _ in
            throw PublishedStoryMediaError.downloadFailed
        }
        let player = PublishedStoryPlayer(audioManager: .shared, mediaCache: cache)
        player.attach(try playableStory(Data("x".utf8)), mode: .episodes)
        player.jump(toSection: 2)
        try await waitUntil { !player.isPlaying }
        XCTAssertNotNil(player.errorMessage)
        player.stop()
    }
}
