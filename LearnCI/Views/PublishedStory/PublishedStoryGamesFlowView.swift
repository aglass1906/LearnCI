import SwiftUI

/// Chooses the whole story or a chapter, downloads its media, then opens the vocabulary games on that story deck.
struct PublishedStoryGamesFlowView: View {
    let story: PublishedStoryAdapter

    @Environment(DataManager.self) private var dataManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(PublishedStoryPlayer.self) private var player

    @State private var choices: [PublishedStoryGameDeckBuilder.Choice] = []
    @State private var preparingTitle: String?
    @State private var progress = PublishedStoryFlashcardPreparer.Progress(completed: 0, total: 0)
    @State private var prepareTask: Task<Void, Never>?
    @State private var gameDeck: PreparedGameDeck?
    @State private var errorMessage: String?

    private struct PreparedGameDeck {
        let metadata: DeckMetadata
        let gameTypes: [GameConfiguration.GameType]
    }

    var body: some View {
        Group {
            if let gameDeck {
                GameView(
                    availableGameTypes: gameDeck.gameTypes,
                    initialDeck: gameDeck.metadata,
                    locksDeck: true,
                    startsAtGameSelection: true
                )
            } else if preparingTitle != nil {
                preparation
            } else {
                chooser
            }
        }
        .navigationBarBackButtonHidden(gameDeck != nil || preparingTitle != nil)
        .onAppear {
            choices = PublishedStoryGameDeckBuilder.choices(for: story)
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
                        Text("\(choice.cardCount) word\(choice.cardCount == 1 ? "" : "s")")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityLabel("\(choice.title), \(choice.cardCount) words")
        }
        .navigationTitle("Games")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var preparation: some View {
        VStack(spacing: 20) {
            ProgressView(value: progress.fraction)
                .progressViewStyle(.linear)
                .padding(.horizontal, 32)
            Text(preparingTitle ?? "Preparing games")
                .font(.headline)
            Text(progress.total == 0 ? "Opening games…" : "Downloading media \(progress.completed) of \(progress.total)")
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
        .navigationTitle("Games")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .combine)
    }

    private func start(_ choice: PublishedStoryGameDeckBuilder.Choice) {
        player.stop()
        preparingTitle = choice.title
        errorMessage = nil
        progress = .init(completed: 0, total: 0)
        let deck = PublishedStoryGameDeckBuilder.build(story: story, scope: choice.scope)
        let preparer = PublishedStoryFlashcardPreparer(story: story, mediaCache: library.mediaCache)
        prepareTask = Task {
            do {
                let prepared = try await preparer.prepare(deck: deck) { update in
                    progress = update
                }
                try Task.checkCancellation()
                open(PublishedStoryGameDeckBuilder.refreshingModes(of: prepared))
            } catch is CancellationError {
                preparingTitle = nil
            } catch {
                // Offer only what works without the media that could not be downloaded.
                open(PublishedStoryGameDeckBuilder.refreshingModes(of: withoutMedia(deck)))
            }
        }
    }

    private func open(_ deck: CardDeck) {
        let types = PublishedStoryGameDeckBuilder.gameTypes(for: deck)
        guard !types.isEmpty else {
            errorMessage = "This story doesn't have enough words for a game yet."
            preparingTitle = nil
            return
        }
        dataManager.registerVirtualDeck(deck)
        gameDeck = PreparedGameDeck(metadata: PublishedStoryGameDeckBuilder.metadata(for: deck), gameTypes: types)
    }

    private func withoutMedia(_ deck: CardDeck) -> CardDeck {
        var stripped = deck
        for index in stripped.cards.indices {
            stripped.cards[index].mediaFile = nil
            stripped.cards[index].audioWordFile = nil
            stripped.cards[index].audioSentenceFile = nil
        }
        return stripped
    }
}
