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
        /// Games that play their own deck, such as Listening Challenge.
        let gameDecks: [GameConfiguration.GameType: DeckMetadata]
        let gameTypes: [GameConfiguration.GameType]
    }

    var body: some View {
        Group {
            if let gameDeck {
                GameView(
                    availableGameTypes: gameDeck.gameTypes,
                    initialDeck: gameDeck.metadata,
                    locksDeck: true,
                    startsAtGameSelection: true,
                    gameDecks: gameDeck.gameDecks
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
                        Text("\(choice.cardCount) \(choice.noun)\(choice.cardCount == 1 ? "" : "s")")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityLabel("\(choice.title), \(choice.cardCount) \(choice.noun)\(choice.cardCount == 1 ? "" : "s")")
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
        let vocabulary = PublishedStoryGameDeckBuilder.vocabularyDeck(for: story, scope: choice.scope)
        let ownDecks = PublishedStoryGameDeckBuilder.ownDecks(story: story, scope: choice.scope)
        let preparer = PublishedStoryFlashcardPreparer(story: story, mediaCache: library.mediaCache)
        prepareTask = Task {
            do {
                var vocabularyResult: CardDeck?
                var offset = 0
                if !vocabulary.cards.isEmpty {
                    var finished = progress
                    do {
                        let prepared = try await preparer.prepare(deck: vocabulary) { update in
                            finished = update
                            progress = update
                        }
                        vocabularyResult = PublishedStoryGameDeckBuilder.refreshingModes(of: prepared)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // Offer only what works without the media that could not be downloaded.
                        vocabularyResult = PublishedStoryGameDeckBuilder.refreshingModes(of: withoutMedia(vocabulary))
                    }
                    offset = finished.total
                }
                var ownResults: [GameConfiguration.GameType: CardDeck] = [:]
                for type in GameConfiguration.GameType.allCases {
                    guard let deck = ownDecks[type] else { continue }
                    var finished = PublishedStoryFlashcardPreparer.Progress(completed: offset, total: offset)
                    do {
                        let prepared = try await preparer.prepare(deck: deck) { update in
                            finished = .init(completed: offset + update.completed, total: offset + update.total)
                            progress = finished
                        }
                        ownResults[type] = PublishedStoryGameDeckBuilder.refreshingOwnDeck(prepared, for: type)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // Without its media a round may be unplayable, so the game is checked again.
                        ownResults[type] = PublishedStoryGameDeckBuilder.refreshingOwnDeck(withoutMedia(deck), for: type)
                    }
                    offset = finished.total
                }
                try Task.checkCancellation()
                open(vocabulary: vocabularyResult, ownDecks: ownResults)
            } catch {
                preparingTitle = nil
            }
        }
    }

    private func open(vocabulary: CardDeck?, ownDecks: [GameConfiguration.GameType: CardDeck]) {
        let playableVocabulary = vocabulary.flatMap { $0.supportedModes?.isEmpty == false ? $0 : nil }
        let playableOwn = ownDecks.filter { type, deck in
            type == .audioCloze ? PublishedStoryClozeDeckBuilder.isPlayable(deck) : PublishedStoryOrderingDeckBuilder.isPlayable(deck)
        }
        let decks = [playableVocabulary].compactMap { $0 } + GameConfiguration.GameType.allCases.compactMap { playableOwn[$0] }
        let types = PublishedStoryGameDeckBuilder.gameTypes(forDecks: decks)
        guard let primary = decks.first, !types.isEmpty else {
            errorMessage = "This story doesn't have enough content for a game yet."
            preparingTitle = nil
            return
        }
        for deck in decks { dataManager.registerVirtualDeck(deck) }
        let gameDecks = playableOwn.mapValues { PublishedStoryGameDeckBuilder.metadata(for: $0) }
        gameDeck = PreparedGameDeck(
            metadata: PublishedStoryGameDeckBuilder.metadata(for: primary),
            gameDecks: gameDecks,
            gameTypes: types
        )
    }

    private func withoutMedia(_ deck: CardDeck) -> CardDeck {
        var stripped = deck
        for index in stripped.cards.indices {
            stripped.cards[index].mediaFile = nil
            stripped.cards[index].audioWordFile = nil
            stripped.cards[index].audioSentenceFile = nil
            for scene in stripped.cards[index].sceneOrder?.scenes.indices ?? 0..<0 {
                stripped.cards[index].sceneOrder?.scenes[scene].imageFile = nil
                stripped.cards[index].sceneOrder?.scenes[scene].audioFile = nil
            }
        }
        return stripped
    }
}
