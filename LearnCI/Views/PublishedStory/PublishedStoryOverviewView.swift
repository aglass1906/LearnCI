import SwiftData
import SwiftUI

/// Loads and validates one published story, then shows its overview.
struct PublishedStoryOverviewView: View {
    let storyID: UUID
    private let fallbackCoverPath: String?
    private let fallbackLevel: String?
    private let isPrivate: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthManager.self) private var authManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(StoryStudyStore.self) private var studyStore
    @Query private var studyStates: [StoryStudyState]

    @State private var story: PublishedStoryAdapter?
    @State private var failure: PublishedStoryError?
    @State private var attempt = 0
    @State private var readerMode: PublishedStoryReaderView.Mode?
    @State private var showFlashcards = false
    @State private var showGames = false
    @State private var showEpisodes = false
    @State private var showStudy = false
    @State private var confirmRemoveStudy = false

    init(storyID: UUID, summary: PublishedStorySummary?, userID: String?) {
        self.storyID = storyID
        fallbackCoverPath = summary?.remoteCoverPath
        fallbackLevel = summary?.levelLabel
        isPrivate = summary.map { !$0.isPublic && $0.isOwned(by: userID) } ?? false
    }

    var body: some View {
        Group {
            if let story {
                overview(story)
            } else if let failure {
                errorView(failure)
            } else {
                ProgressView("Opening story…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $readerMode) { mode in
            if let story { PublishedStoryReaderView(story: story, mode: mode) }
        }
        .navigationDestination(isPresented: $showEpisodes) {
            if let story { PublishedStoryEpisodeListView(story: story) }
        }
        .navigationDestination(isPresented: $showStudy) {
            StoryStudyLauncherView(storyID: storyID)
        }
        .navigationDestination(isPresented: $showFlashcards) {
            if let story { PublishedStoryFlashcardFlowView(story: story) }
        }
        .navigationDestination(isPresented: $showGames) {
            if let story { PublishedStoryGamesFlowView(story: story) }
        }
        .task(id: attempt) {
            guard story == nil else { return }
            await load()
        }
    }

    private func load() async {
        failure = nil
        do {
            let loaded = try await library.open(id: storyID, userID: authManager.currentUser, context: modelContext)
            story = loaded
            if loaded.metadata.storyType == .audioStory && loaded.hasAudio {
                readerMode = .listen(autoplay: false)
            }
        } catch let error as PublishedStoryError {
            if error == .unavailable, player.story?.rowID == storyID { player.stop() }
            failure = error
        } catch {}
    }

    private func overview(_ story: PublishedStoryAdapter) -> some View {
        let resolver = library.mediaCache.resolver
        let coverURL = resolver.url(forPackagePath: story.cover?.storagePath) ?? resolver.url(forObjectKey: fallbackCoverPath)
        let metadata = story.metadata
        return ScrollView {
            VStack(spacing: 16) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        PublishedStoryImage(url: coverURL, placeholderIcon: metadata.storyType.icon,
                                            accessibilityText: "Cover of \(metadata.title)")
                    }
                    .frame(maxWidth: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                Text(metadata.title)
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                PublishedStoryBadges(language: metadata.targetLanguage, level: metadata.level ?? fallbackLevel,
                                     type: metadata.storyType, isPrivate: isPrivate)

                studyProgress

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { actions(story) }
                    VStack(spacing: 12) { actions(story) }
                }

                if let description = metadata.description, !description.isEmpty {
                    Text(description)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func actions(_ story: PublishedStoryAdapter) -> some View {
        Button {
            readerMode = .read
        } label: {
            Label("Read", systemImage: "book")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)

        if !StoryStudyChunk.chunks(for: story).isEmpty {
            Button {
                showStudy = true
            } label: {
                Label(activeStudy == nil ? "Study" : "Resume", systemImage: "graduationcap")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }

        if story.hasAudio {
            Button {
                readerMode = .listen(autoplay: true)
            } label: {
                Label("Listen", systemImage: "headphones")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }

        if story.hasPlayableEpisodes {
            Button {
                showEpisodes = true
            } label: {
                Label("Episodes", systemImage: "waveform")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }

        if PublishedStoryFlashcardDeckBuilder.canStudy(story) {
            Button {
                showFlashcards = true
            } label: {
                Label("Flashcards", systemImage: "rectangle.stack")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityLabel("Flashcards")
        }

        if PublishedStoryGameDeckBuilder.canPlay(story) {
            Button {
                showGames = true
            } label: {
                Label("Games", systemImage: "gamecontroller")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityLabel("Games")
        }
    }

    private var activeStudy: StoryStudyState? {
        studyStates.first { $0.storyRowID == storyID && $0.isActive && $0.userID == authManager.currentUser }
    }

    @ViewBuilder
    private var studyProgress: some View {
        if let state = activeStudy {
            HStack {
                Label(state.progressText, systemImage: "graduationcap")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Remove", role: .destructive) { confirmRemoveStudy = true }
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .confirmationDialog("Remove from Studying?", isPresented: $confirmRemoveStudy, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { studyStore.remove(state, in: modelContext) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your scene progress is cleared. Saved words stay.")
            }
        }
    }

    private func errorView(_ error: PublishedStoryError) -> some View {
        ContentUnavailableView {
            Label("This Story Can't Be Opened", systemImage: "exclamationmark.triangle")
        } description: {
            Text(Self.message(for: error))
        } actions: {
            if error == .network {
                Button("Try Again") { attempt += 1 }
                    .buttonStyle(.bordered)
            }
            Button("Back to Library") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
    }

    static func message(for error: PublishedStoryError) -> String {
        switch error {
        case .unavailable: return "This story is no longer available."
        case .unsupportedVersion: return "This story uses a newer format. Update LearnCI to open it."
        case .missingPackage, .invalidPackage: return "This story's content is incomplete or damaged."
        case .network: return "Check your connection and try again."
        }
    }
}
