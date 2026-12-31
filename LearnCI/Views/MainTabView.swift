import SwiftUI

enum AppTab: String, CaseIterable {
    case dashboard
    case learn
    case discovery
    case history
}

struct MainTabView: View {
    @Environment(AuthManager.self) private var authManager
    @Environment(DataManager.self) private var dataManager
    @Environment(AudioManager.self) private var audioManager
    @Environment(PublishedStoryPlayer.self) private var storyPlayer
    @State private var selectedTab: AppTab = .dashboard
    @State private var showProfile = false
    @State private var dashboardResetID = UUID()
    @State private var learnResetID = UUID()
    @State private var discoveryResetID = UUID()
    @State private var historyResetID = UUID()
    @State private var miniPlayerRoute: MiniPlayerRoute?
    private let podcastMiniPlayer = BackgroundPlaybackSession.shared
    
    var body: some View {
        VStack(spacing: 0) {
            if !dataManager.isFullScreen {
                UserHeader(
                    showProfile: $showProfile,
                    currentTab: $selectedTab,
                    onSelectTab: selectTab
                )
            }
            
            TabView(selection: $selectedTab) {
                DashboardView()
                    .id(dashboardResetID)
                    .tabItem {
                        Label("Dashboard", systemImage: "chart.bar.fill")
                    }
                    .tag(AppTab.dashboard)
                
                InputDiscoveryView()
                    .id(discoveryResetID)
                    .tabItem {
                        Label("Input", systemImage: "brain.head.profile.fill")
                    }
                    .tag(AppTab.discovery)

                LearnHubView()
                    .id(learnResetID)
                    .tabItem {
                        Label("Learn", systemImage: "book.closed.fill")
                    }
                    .tag(AppTab.learn)
                
                InsightsView()
                    .id(historyResetID)
                    .tabItem {
                        Label("Insights", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .tag(AppTab.history)
            }
            .tabViewBottomAccessory(isEnabled: showsStoryMiniPlayer || podcastMiniPlayer.isShowing(for: audioManager)) {
                if showsStoryMiniPlayer {
                    PublishedStoryMiniBar { route in
                        miniPlayerRoute = route
                    }
                } else {
                    MiniNowPlayingBar { route in
                        miniPlayerRoute = route
                    }
                }
            }
        }
        .sheet(isPresented: $showProfile) {
            ProfileView()
        }
        .sheet(item: $miniPlayerRoute) { route in
            switch route.target.kind {
            case .podcast:
                PodcastMiniPlayerSheet(episodeID: route.target.id)
            case .story:
                StoryMiniPlayerSheet()
            }
        }
    }

    private var showsStoryMiniPlayer: Bool {
        storyPlayer.isInBackground && storyPlayer.story != nil
    }

    private func selectTab(_ tab: AppTab) {
        // Let a podcast or story keep playing (mini player) when switching tabs.
        if !showsStoryMiniPlayer && !podcastMiniPlayer.isShowing(for: audioManager) {
            audioManager.stopAudio()
        }
        dataManager.isFullScreen = false

        switch tab {
        case .dashboard:
            dashboardResetID = UUID()
        case .learn:
            learnResetID = UUID()
        case .discovery:
            discoveryResetID = UUID()
        case .history:
            historyResetID = UUID()
        }

        selectedTab = tab
    }
}
