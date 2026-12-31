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
    @State private var dataManager = DataManager()
    @State private var youtubeManager = YouTubeManager()
    @State private var authManager: AuthManager
    @State private var syncManager: SyncManager
    @State private var locationManager = LocationManager()
    @State private var audioManager = AudioManager.shared
    @State private var playbackQueueManager = PlaybackQueueManager.shared
    @State private var mediaDownloadManager = MediaDownloadManager.shared
    @State private var savedStudyWordManager: SavedStudyWordManager
    @State private var storyLibrary: PublishedStoryLibrary
    @State private var storyPlayer: PublishedStoryPlayer
    @State private var mediaStudyStore = MediaStudyStore()
    @State private var mediaPlaybackStore = MediaPlaybackStore()

    init() {
        UITestMode.applyLaunchResets()
        let auth = AuthManager()
        _authManager = State(initialValue: auth)
        let library = PublishedStoryLibrary(authManager: auth)
        _storyLibrary = State(initialValue: library)
        _storyPlayer = State(initialValue: PublishedStoryPlayer(audioManager: .shared, mediaCache: library.mediaCache))
        _syncManager = State(initialValue: SyncManager(authManager: auth, storyLibrary: library))
        _savedStudyWordManager = State(initialValue: SavedStudyWordManager(authManager: auth))
        CarPlayEnvironment.shared.configure(modelContainer: Self.sharedModelContainer)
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
            MediaTranscriptCache.self,
            PublishedStorySummary.self,
            PodcastShow.self,
            PodcastEpisode.self,
            MediaStudyState.self,
            MediaPlaybackState.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: UITestMode.isActive)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var sharedModelContainer: ModelContainer { Self.sharedModelContainer }

    var body: some Scene {
        WindowGroup {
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
                .environment(storyLibrary)
                .environment(storyPlayer)
                .environment(mediaStudyStore)
                .environment(mediaPlaybackStore)
                .onOpenURL { url in
                    print("DEBUG: LearnCIApp received URL: \(url.absoluteString)")
                    Task {
                        try? await authManager.handleIncomingURL(url)
                    }
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
