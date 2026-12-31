import SwiftData
import XCTest
@testable import LearnCI

@MainActor
final class StoryStudyTests: XCTestCase {
    typealias V1 = PublishedStoryV1

    private func makeContext() throws -> ModelContext {
        let schema = Schema([StoryStudyState.self, StoryStudySceneProgress.self, UserActivity.self, MediaStudyState.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }

    private func session(_ story: PublishedStoryAdapter, store: StoryStudyStore, context: ModelContext,
                         updatedAt: String? = "2026-01-01T00:00:00Z") -> StoryStudySession? {
        StoryStudySession(story: story, updatedAtRaw: updatedAt, coverPath: nil, userID: "u1", store: store, context: context)
    }

    private func audioStory() throws -> PublishedStoryAdapter {
        PublishedStoryFixture.adapt(try PublishedStoryFixture.package("audio_story"))
    }

    // MARK: Chunks

    func testChunksAreOnlyPrologueSceneAndEpiloguePagesWithText() throws {
        let story = try audioStory()
        let chunks = StoryStudyChunk.chunks(for: story)
        let expected = story.pages.filter { [.prologue, .scene, .epilogue].contains($0.kind) && !$0.units.isEmpty }
        XCTAssertFalse(chunks.isEmpty)
        XCTAssertEqual(chunks.map(\.pageID), expected.map(\.id))
        XCTAssertEqual(chunks.map(\.sceneID), expected.map(\.sceneID))
        XCTAssertTrue(chunks.allSatisfy { $0.rowID == story.rowID })
        let skipped = story.pages.filter { [.frontMatter, .chapterIntro, .backMatter].contains($0.kind) }
        for page in skipped { XCTAssertFalse(chunks.contains { $0.pageID == page.id }) }
    }

    func testStoryBookWithoutAudioOffersReadOnly() throws {
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let chunks = StoryStudyChunk.chunks(for: story)
        XCTAssertFalse(chunks.isEmpty)
        XCTAssertTrue(chunks.allSatisfy { !$0.hasAudio && $0.stages == [.read, .lookUp] })
    }

    func testAudioSceneOffersListen() throws {
        let chunks = StoryStudyChunk.chunks(for: try audioStory())
        let audio = try XCTUnwrap(chunks.first { $0.hasAudio })
        XCTAssertEqual(audio.stages, [.read, .listen, .lookUp, .shadow])
    }

    // MARK: Stages

    func testSceneWithoutAudioSkipsListen() throws {
        let context = try makeContext()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let session = try XCTUnwrap(self.session(story, store: StoryStudyStore(), context: context))
        XCTAssertEqual(session.phase, .stage(.read))
        session.completeStage()
        XCTAssertEqual(session.phase, .stage(.lookUp))
        session.completeStage()
        XCTAssertEqual(session.phase, .sceneDone)
    }

    func testReadThenListenThenSceneDoneLogsActivity() throws {
        let context = try makeContext()
        let story = try audioStory()
        let session = try XCTUnwrap(self.session(story, store: StoryStudyStore(), context: context))
        let index = try XCTUnwrap(session.chunks.firstIndex { $0.hasAudio })
        session.jump(toScene: session.chunks[index].sceneID)
        session.addSeconds(200)
        session.completeStage()
        XCTAssertEqual(session.phase, .stage(.listen))
        session.addSeconds(10)
        session.completeStage()
        XCTAssertEqual(session.phase, .stage(.lookUp))
        session.addSeconds(30)
        session.completeStage()
        XCTAssertEqual(session.phase, .stage(.shadow))
        session.addSeconds(30)
        session.completeStage()
        XCTAssertEqual(session.phase, .sceneDone)

        let activities = try context.fetch(FetchDescriptor<UserActivity>())
        XCTAssertEqual(Set(activities.map(\.activityType)), [.reading, .listening, .flashcards, .shadowing])
        XCTAssertTrue(activities.allSatisfy { $0.minutes >= 1 && ($0.comment ?? "").contains(story.metadata.title) })
        XCTAssertEqual(activities.first { $0.activityType == .reading }?.minutes, 3)
        XCTAssertEqual(StoryStudySession.activityMinutes(forSeconds: 0), 1)
    }

    func testNextSceneAdvancesAndLastSceneFinishesStory() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let session = try XCTUnwrap(self.session(story, store: store, context: context))
        let total = session.chunks.count
        for number in 1...total {
            XCTAssertEqual(session.sceneNumber, number)
            session.completeStage()
            session.completeStage()
            session.nextScene()
        }
        XCTAssertEqual(session.phase, .storyDone)
        XCTAssertNil(store.state(forStory: story.rowID, userID: "u1", in: context))
        XCTAssertTrue(store.activeStates(for: "u1", in: context).isEmpty)
    }

    // MARK: Resume and removal

    func testResumeReturnsToSavedSceneAndStage() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = try audioStory()
        let first = try XCTUnwrap(self.session(story, store: store, context: context))
        let target = try XCTUnwrap(first.chunks.first { $0.hasAudio })
        first.jump(toScene: target.sceneID)
        first.completeStage()
        first.persist()

        let resumed = try XCTUnwrap(self.session(story, store: store, context: context))
        XCTAssertEqual(resumed.chunk.sceneID, target.sceneID)
        XCTAssertEqual(resumed.phase, .stage(.listen))
        XCTAssertEqual(store.activeStates(for: "u1", in: context).count, 1)
    }

    func testWrapUpKeepsStudyActiveAtNextScene() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let session = try XCTUnwrap(self.session(story, store: store, context: context))
        session.completeStage()
        session.wrapUp()
        session.completeStage()
        session.wrapUp()
        let state = try XCTUnwrap(store.state(forStory: story.rowID, userID: "u1", in: context))
        XCTAssertEqual(state.currentSceneID, session.chunks[1].sceneID)
        XCTAssertEqual(state.currentStage, .read)
        XCTAssertEqual(state.progressText, "Studying · Scene 2 of \(session.chunks.count)")
    }

    func testRemoveClearsSceneProgress() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let session = try XCTUnwrap(self.session(story, store: store, context: context))
        session.addSeconds(30)
        session.completeStage()
        XCTAssertFalse(try context.fetch(FetchDescriptor<StoryStudySceneProgress>()).isEmpty)
        session.remove()
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoryStudySceneProgress>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoryStudyState>()).isEmpty)
    }

    // MARK: Look Up and Shadow

    private func audioStoryWithoutShadowing() throws -> PublishedStoryAdapter {
        var package = try PublishedStoryFixture.package("audio_story")
        package.learningManifest.capabilities.textUnits = nil
        for key in package.learningManifest.capabilities.byLanguage.keys {
            package.learningManifest.capabilities.byLanguage[key]?.textUnits = [:]
        }
        return PublishedStoryFixture.adapt(package)
    }

    func testShadowIsSkippedWithoutShadowingCapability() throws {
        let chunks = StoryStudyChunk.chunks(for: try audioStoryWithoutShadowing())
        let audio = try XCTUnwrap(chunks.first { $0.hasAudio })
        XCTAssertTrue(audio.shadowCards.isEmpty)
        XCTAssertEqual(audio.stages, [.read, .listen, .lookUp])
    }

    func testShadowCardsOnlyCoverUnitsWithClipsAndCapability() throws {
        let story = try audioStory()
        let audio = try XCTUnwrap(StoryStudyChunk.chunks(for: story).first { !$0.shadowCards.isEmpty })
        for id in audio.shadowCards.flatMap(\.unitIDs) {
            XCTAssertNotNil(story.clip(forUnit: id))
            XCTAssertTrue(story.unitHasCapability(id, "shadowing"))
        }
    }

    func testSceneWithAudioFinishesAfterShadowAndWithoutAudioAfterLookUp() throws {
        let context = try makeContext()
        let story = try audioStoryWithoutShadowing()
        let session = try XCTUnwrap(self.session(story, store: StoryStudyStore(), context: context))
        session.jump(toScene: try XCTUnwrap(session.chunks.first { $0.hasAudio }).sceneID)
        for expected in [StoryStudyStage.listen, .lookUp] {
            session.completeStage()
            XCTAssertEqual(session.phase, .stage(expected))
        }
        session.completeStage()
        XCTAssertEqual(session.phase, .sceneDone)
    }

    func testPublishedVocabularyResolvesWithoutAIAndUnknownTokensDoNot() throws {
        let story = try audioStory()
        let unit = try XCTUnwrap(story.pages.flatMap(\.units).first { !story.words(inUnit: $0.id).isEmpty })
        let tokenID = try XCTUnwrap(story.words(inUnit: unit.id).keys.first)
        let match = try XCTUnwrap(story.word(forToken: tokenID, inUnit: unit.id))
        XCTAssertFalse(match.entry.lemma.isEmpty)
        XCTAssertNil(story.word(forToken: "tok_missing", inUnit: unit.id))
        let untappable = story.pages.flatMap(\.units).flatMap { unit in
            unit.tokens.filter { story.word(forToken: $0.id, inUnit: unit.id) == nil }
        }
        XCTAssertFalse(untappable.isEmpty)
    }

    func testMarkedWordsAndShadowedLinesResume() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = try audioStory()
        let first = try XCTUnwrap(self.session(story, store: store, context: context))
        let scene = try XCTUnwrap(first.chunks.first { !$0.shadowCards.isEmpty })
        first.jump(toScene: scene.sceneID)
        first.completeStage()
        first.completeStage()
        XCTAssertEqual(first.phase, .stage(.lookUp))
        first.setWordMarked("hola", marked: true)
        first.setWordMarked("adios", marked: true)
        first.setWordMarked("adios", marked: false)
        first.completeStage()
        first.markShadowed(scene.shadowCards[0].unitIDs)
        first.persist()

        let resumed = try XCTUnwrap(self.session(story, store: store, context: context))
        XCTAssertEqual(resumed.chunk.sceneID, scene.sceneID)
        XCTAssertEqual(resumed.phase, .stage(.shadow))
        XCTAssertEqual(resumed.markedWords, ["hola"])
        XCTAssertEqual(resumed.shadowedUnitIDs, scene.shadowCards[0].unitIDs)
    }

    func testMicrophoneDenialDoesNotRecord() async throws {
        var asked = 0
        let recorder = ShadowRecorder(requestPermission: { asked += 1; return false })
        let started = await recorder.startRecording(card: "c1")
        XCTAssertFalse(started)
        XCTAssertEqual(recorder.access, .denied)
        XCTAssertNil(recorder.recordingCardID)
        XCTAssertNotNil(recorder.errorMessage)
        // The system does not re-prompt after a denial, so asking again only picks up a Settings change.
        _ = await recorder.startRecording(card: "c1")
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(recorder.access, .denied)
        XCTAssertTrue(recorder.takenCardIDs.isEmpty)
        recorder.teardown()
    }

    func testLeavingShadowWithNothingRecordingIsSafe() {
        let recorder = ShadowRecorder(requestPermission: { true })
        XCTAssertNil(recorder.stopRecording())
        recorder.teardown()
        XCTAssertFalse(recorder.isRecording)
    }

    // MARK: Revisions

    private func revised(_ story: PublishedStoryAdapter, removingScene sceneID: String?) -> PublishedStoryAdapter {
        var package = story.package
        package.contentRevision += 1
        if let sceneID { package.textUnits.removeAll { $0.sceneID == sceneID } }
        return PublishedStoryAdapter(rowID: story.rowID, package: package)
    }

    func testRevisionKeepsProgressForScenesThatRemain() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let first = try XCTUnwrap(self.session(story, store: store, context: context))
        first.completeStage()
        let finishedScene = first.chunk.sceneID
        let removed = first.chunks.last!.sceneID

        let updated = revised(story, removingScene: removed)
        let session = try XCTUnwrap(self.session(updated, store: store, context: context, updatedAt: "2026-02-02T00:00:00Z"))
        let state = try XCTUnwrap(store.state(forStory: story.rowID, userID: "u1", in: context))
        XCTAssertEqual(state.contentRevision, updated.package.contentRevision)
        XCTAssertFalse(session.chunks.contains { $0.sceneID == removed })
        XCTAssertTrue(store.progress(for: state, in: context).contains { $0.sceneID == finishedScene && $0.readCompleted })
    }

    func testRevisionResumesAtNextRemainingSceneWhenCurrentIsGone() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let first = try XCTUnwrap(self.session(story, store: store, context: context))
        let current = first.chunks[0].sceneID
        let next = first.chunks[1].sceneID

        let session = try XCTUnwrap(self.session(revised(story, removingScene: current), store: store, context: context))
        XCTAssertEqual(session.chunk.sceneID, next)
        XCTAssertEqual(session.phase, .stage(.read))
        let state = try XCTUnwrap(store.state(forStory: story.rowID, userID: "u1", in: context))
        XCTAssertFalse(store.progress(for: state, in: context).contains { $0.sceneID == current })
    }

    func testRevisionFinishesStoryWhenNoRemainingSceneFollows() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let first = try XCTUnwrap(self.session(story, store: store, context: context))
        first.jump(toScene: first.chunks.last!.sceneID)
        first.persist()

        let gone = revised(story, removingScene: first.chunks.last!.sceneID)
        XCTAssertNil(self.session(gone, store: store, context: context))
        XCTAssertNil(store.state(forStory: story.rowID, userID: "u1", in: context))
    }

    // MARK: Unpublished

    func testUnpublishedStoryDiscardsStudyProgress() throws {
        let context = try makeContext()
        let store = StoryStudyStore()
        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let session = try XCTUnwrap(self.session(story, store: store, context: context))
        session.addSeconds(5)
        session.completeStage()
        store.discard(storyRowID: story.rowID, in: context)
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoryStudyState>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoryStudySceneProgress>()).isEmpty)
    }

    // MARK: Studying list

    func testStudyingListKeepsMediaRowsAndMixesStoriesByRecency() throws {
        let context = try makeContext()
        let now = Date()
        let video = MediaStudyState(userID: "u1", resourceType: .youtube, resourceId: "v1", consumptionUrl: "y", title: "Video",
                                    startedAt: now, updatedAt: now.addingTimeInterval(-300))
        let podcast = MediaStudyState(userID: "u1", resourceType: .podcast, resourceId: "p1", consumptionUrl: "p", title: "Podcast",
                                      startedAt: now, updatedAt: now.addingTimeInterval(-100))
        let other = MediaStudyState(userID: "u2", resourceType: .podcast, resourceId: "p2", consumptionUrl: "p", title: "Other",
                                    startedAt: now, updatedAt: now)
        [video, podcast, other].forEach(context.insert)

        let mediaOnly = StudyingEntry.merge(media: [video, podcast, other], stories: [], userID: "u1")
        XCTAssertEqual(mediaOnly.map(\.id), [podcast.id, video.id])

        let story = PublishedStoryFixture.adapt(try PublishedStoryFixture.package("story_book"))
        let state = try XCTUnwrap(StoryStudyStore().start(story: story, updatedAtRaw: nil, coverPath: nil, userID: "u1", in: context))
        state.updatedAt = now.addingTimeInterval(-200)
        let mixed = StudyingEntry.merge(media: [video, podcast, other], stories: [state], userID: "u1")
        XCTAssertEqual(mixed.map(\.id), [podcast.id, state.id, video.id])
    }
}
