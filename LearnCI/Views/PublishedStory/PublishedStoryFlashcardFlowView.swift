import SwiftUI

/// Chooses a story flashcard deck, downloads its media, then opens the existing study flow.
struct PublishedStoryFlashcardFlowView: View {
    let story: PublishedStoryAdapter

    @Environment(DataManager.self) private var dataManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(PublishedStoryPlayer.self) private var player

    @State private var choices: [PublishedStoryFlashcardDeckBuilder.Choice] = []
    @State private var preparingTitle: String?
    @State private var progress = PublishedStoryFlashcardPreparer.Progress(completed: 0, total: 0)
    @State private var prepareTask: Task<Void, Never>?
    @State private var studyDeck: DeckMetadata?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let studyDeck {
                GameView(
                    availableGameTypes: [.flashcards],
                    initialGameType: .flashcards,
                    initialDeck: studyDeck,
                    locksDeck: true
                )
            } else if preparingTitle != nil {
                preparation
            } else {
                chooser
            }
        }
        .navigationBarBackButtonHidden(studyDeck != nil || preparingTitle != nil)
        .onAppear {
            choices = PublishedStoryFlashcardDeckBuilder.choices(for: story)
        }
        .onDisappear {
            prepareTask?.cancel()
        }
    }

    private var chooser: some View {
        List(choices) { choice in
            Button {
                start(choice)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(choice.title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("\(choice.cardCount) card\(choice.cardCount == 1 ? "" : "s")")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityLabel("\(choice.title), \(choice.cardCount) cards")
        }
        .navigationTitle("Flashcards")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var preparation: some View {
        VStack(spacing: 20) {
            ProgressView(value: progress.fraction)
                .progressViewStyle(.linear)
                .padding(.horizontal, 32)
            Text(preparingTitle ?? "Preparing flashcards")
                .font(.headline)
            Text(progress.total == 0 ? "Opening study…" : "Downloading media \(progress.completed) of \(progress.total)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            Button("Cancel") {
                prepareTask?.cancel()
                preparingTitle = nil
                errorMessage = nil
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Flashcards")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .combine)
    }

    private func start(_ choice: PublishedStoryFlashcardDeckBuilder.Choice) {
        player.stop()
        preparingTitle = choice.title
        errorMessage = nil
        progress = .init(completed: 0, total: 0)
        let deck = PublishedStoryFlashcardDeckBuilder.build(story: story, scope: choice.scope)
        let preparer = PublishedStoryFlashcardPreparer(story: story, mediaCache: library.mediaCache)
        prepareTask = Task {
            do {
                let prepared = try await preparer.prepare(deck: deck) { update in
                    progress = update
                }
                try Task.checkCancellation()
                dataManager.registerVirtualDeck(prepared)
                studyDeck = PublishedStoryFlashcardDeckBuilder.metadata(for: prepared)
            } catch is CancellationError {
                preparingTitle = nil
            } catch {
                errorMessage = "Some media could not be downloaded. You can still study the cards."
                dataManager.registerVirtualDeck(deck)
                studyDeck = PublishedStoryFlashcardDeckBuilder.metadata(for: deck)
            }
        }
    }
}
