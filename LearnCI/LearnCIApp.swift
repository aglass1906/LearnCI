//
//  LearnCIApp.swift
//  LearnCI
//
//  Created by Alan Glass on 1/2/26.
//

import SwiftUI
import SwiftData
import UIKit

@main
struct LearnCIApp: App {
    @UIApplicationDelegateAdaptor(LearnCIAppDelegate.self) private var appDelegate
    @State private var services: AppServices?
    #if DEBUG
    @State private var backendEnvironment: BackendEnvironmentManager
    #endif

    init() {
        UITestMode.applyLaunchResets()
        #if DEBUG
        // The Backend is resolved before any manager or store exists.
        let environment = BackendEnvironmentManager(launch: .current)
        _backendEnvironment = State(initialValue: environment)
        let services = environment.active == nil ? nil : AppServices()
        if let services {
            environment.stopAudio = { [unowned services] in services.stopAudio() }
        }
        #else
        let services: AppServices? = AppServices()
        #endif
        _services = State(initialValue: services)
        print("Documents Directory: \(URL.documentsDirectory.path)")
    }

    static let sharedModelContainer: ModelContainer = {
        let schema = Schema([
            UserActivity.self,
            UserProfile.self,
            DailyFeedback.self,
            CoachingCheckIn.self,
            Favorite.self,
            YouTubeCaptionCache.self,
            YouTubeCaptionTranslationCache.self,
            YouTubeWordLookupCache.self,
            StudySessionRecord.self,
            StudyNote.self,
            MarkedStudyWord.self,
            SavedStudyWord.self,
            ReviewSchedule.self,
            StudiedStoryDeck.self,
            MediaTranscriptCache.self,
            PublishedStorySummary.self,
            PodcastShow.self,
            PodcastEpisode.self,
            MediaStudyState.self,
            StoryStudyState.self,
            StoryStudySceneProgress.self,
            MediaPlaybackState.self
        ])
        let modelConfiguration = BackendStorage.current.modelConfiguration(schema: schema, inMemory: UITestMode.isActive)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let services {
                services.rootView
                    .backendReopenCover(backendEnvironment)
                    .environment(backendEnvironment)
                    .modelContainer(Self.sharedModelContainer)
            } else {
                BackendLaunchProblemView()
                    .environment(backendEnvironment)
            }
            #else
            services?.rootView
                .modelContainer(Self.sharedModelContainer)
            #endif
        }
    }
}

/// The managers shared by the whole app for the life of the process.
@MainActor
private final class AppServices {
    let dataManager = DataManager()
    let youtubeManager = YouTubeManager()
    let authManager: AuthManager
    let syncManager: SyncManager
    let locationManager = LocationManager()
    let audioManager = AudioManager.shared
    let playbackQueueManager = PlaybackQueueManager.shared
    let mediaDownloadManager = MediaDownloadManager.shared
    let savedStudyWordManager: SavedStudyWordManager
    let reviewScheduleManager = ReviewScheduleManager()
    let storyLibrary: PublishedStoryLibrary
    let storyPlayer: PublishedStoryPlayer
    let mediaStudyStore = MediaStudyStore()
    let storyStudyStore = StoryStudyStore()
    let mediaPlaybackStore = MediaPlaybackStore()

    init() {
        let auth = AuthManager()
        authManager = auth
        let library = PublishedStoryLibrary(authManager: auth)
        storyLibrary = library
        storyPlayer = PublishedStoryPlayer(audioManager: .shared, mediaCache: library.mediaCache)
        let playbackStore = mediaPlaybackStore
        storyPlayer.progressSink = { [auth] progress in
            let context = LearnCIApp.sharedModelContainer.mainContext
            playbackStore.saveStoryProgress(progress, userID: auth.currentUser, in: context)
        }
        storyPlayer.resumeProvider = { [auth] story in
            let context = LearnCIApp.sharedModelContainer.mainContext
            return playbackStore.storyResumePoint(for: story, userID: auth.currentUser, in: context)
        }
        syncManager = SyncManager(authManager: auth, storyLibrary: library)
        savedStudyWordManager = SavedStudyWordManager(authManager: auth)
        CarPlayEnvironment.shared.configure(modelContainer: LearnCIApp.sharedModelContainer)
    }

    #if DEBUG
    func stopAudio() {
        storyPlayer.stop()
        audioManager.stopAudio()
        audioManager.stopAmbient()
        BackgroundPlaybackSession.shared.clear()
    }
    #endif

    var rootView: some View {
        ContentView()
            .environment(dataManager)
            .environment(youtubeManager)
            .environment(authManager)
            .environment(syncManager)
            .environment(locationManager)
            .environment(audioManager)
            .environment(playbackQueueManager)
            .environment(mediaDownloadManager)
            .environment(savedStudyWordManager)
            .environment(reviewScheduleManager)
            .environment(storyLibrary)
            .environment(storyPlayer)
            .environment(mediaStudyStore)
            .environment(storyStudyStore)
            .environment(mediaPlaybackStore)
            .onOpenURL { [authManager] url in
                print("DEBUG: LearnCIApp received URL: \(url.absoluteString)")
                Task {
                    try? await authManager.handleIncomingURL(url)
                }
            }
    }
}
