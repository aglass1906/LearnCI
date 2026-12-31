import Foundation

/// Downloads a story deck's images and audio into the published-story media cache.
struct PublishedStoryFlashcardPreparer {
    struct Progress: Equatable {
        var completed: Int
        var total: Int

        var fraction: Double {
            guard total > 0 else { return 1 }
            return Double(completed) / Double(total)
        }
    }

    let story: PublishedStoryAdapter
    let mediaCache: PublishedStoryMediaCache
    let catalog: StoryCardMediaCatalog

    init(
        story: PublishedStoryAdapter,
        mediaCache: PublishedStoryMediaCache,
        catalog: StoryCardMediaCatalog = .shared
    ) {
        self.story = story
        self.mediaCache = mediaCache
        self.catalog = catalog
    }

    func prepare(
        deck: CardDeck,
        progress: @escaping @MainActor (Progress) -> Void
    ) async throws -> CardDeck {
        let folder = deck.baseFolderName ?? PublishedStoryFlashcardDeckBuilder.folderName(for: story.rowID)
        catalog.remove(folderName: folder)

        var jobs: [Job] = []
        for card in deck.cards {
            guard let source = card.sourceReference else { continue }
            if let unit = story.unit(source.textUnitID),
               let image = story.image(forScene: unit.sceneID),
               let remote = mediaCache.resolver.url(forPackagePath: image.storagePath) {
                jobs.append(.image(cardID: card.id, remote: remote, filename: card.mediaFile ?? "\(card.id)-image"))
            }
            if let spokenID = source.spokenUnitID,
               let clip = story.spokenUnit(spokenID),
               let asset = story.asset(clip.audioAssetID) {
                if card.audioSentenceFile != nil {
                    jobs.append(.sentence(cardID: card.id, asset: asset, clip: clip, filename: card.audioSentenceFile!))
                }
                if card.audioWordFile != nil {
                    jobs.append(.word(cardID: card.id, asset: asset, clip: clip, tokenID: source.tokenID, filename: card.audioWordFile!))
                }
            }
        }

        await progress(Progress(completed: 0, total: jobs.count))
        var prepared = deck
        var completed = 0
        for job in jobs {
            try Task.checkCancellation()
            let succeeded = await run(job, folder: folder, deck: &prepared)
            if !succeeded {
                strip(job, from: &prepared)
            }
            completed += 1
            await progress(Progress(completed: completed, total: jobs.count))
        }
        return prepared
    }

    private enum Job {
        case image(cardID: String, remote: URL, filename: String)
        case sentence(cardID: String, asset: PublishedStoryV1.AudioAsset, clip: PublishedStoryV1.SpokenUnit, filename: String)
        case word(cardID: String, asset: PublishedStoryV1.AudioAsset, clip: PublishedStoryV1.SpokenUnit, tokenID: String?, filename: String)

        var cardID: String {
            switch self {
            case .image(let cardID, _, _), .sentence(let cardID, _, _, _), .word(let cardID, _, _, _, _):
                return cardID
            }
        }
    }

    private func run(_ job: Job, folder: String, deck: inout CardDeck) async -> Bool {
        switch job {
        case .image(_, let remote, let filename):
            guard let file = await mediaCache.imageFileURL(for: remote) else { return false }
            catalog.register(folderName: folder, filename: filename, url: file)
            return true
        case .sentence(let cardID, let asset, let clip, let filename):
            do {
                let file = try await mediaCache.audioURL(for: asset)
                let range = sentencePlaybackRange(cardID: cardID, clip: clip, deck: deck)
                catalog.register(folderName: folder, filename: filename, url: file, start: range?.start, end: range?.end)
                return true
            } catch {
                return false
            }
        case .word(_, let asset, let clip, let tokenID, let filename):
            guard let tokenID, let timing = PublishedStoryFlashcardDeckBuilder.wordTiming(for: tokenID, in: clip) else {
                return false
            }
            do {
                let file = try await mediaCache.audioURL(for: asset)
                catalog.register(
                    folderName: folder,
                    filename: filename,
                    url: file,
                    start: TimeInterval(timing.startMs) / 1000,
                    end: TimeInterval(timing.endMs) / 1000
                )
                return true
            } catch {
                return false
            }
        }
    }

    private func sentencePlaybackRange(
        cardID: String,
        clip: PublishedStoryV1.SpokenUnit,
        deck: CardDeck
    ) -> (start: TimeInterval, end: TimeInterval)? {
        guard let card = deck.cards.first(where: { $0.id == cardID }),
              let source = card.sourceReference,
              let unit = story.unit(source.textUnitID),
              let occurrence = story.vocabulary.first(where: { $0.id == cardID }).flatMap({
                  PublishedStoryFlashcardDeckBuilder.firstOccurrence(of: $0, in: story)
              })
        else { return nil }
        let passage = PublishedStoryFlashcardDeckBuilder.passage(for: occurrence, unit: unit, story: story)
        guard passage.usedSentence else { return nil }
        return PublishedStoryFlashcardDeckBuilder.sentenceRange(
            in: clip, unitID: unit.id, start: passage.targetStart, end: passage.targetEnd
        )
    }

    private func strip(_ job: Job, from deck: inout CardDeck) {
        guard let index = deck.cards.firstIndex(where: { $0.id == job.cardID }) else { return }
        switch job {
        case .image:
            deck.cards[index].mediaFile = nil
        case .sentence:
            deck.cards[index].audioSentenceFile = nil
        case .word:
            deck.cards[index].audioWordFile = nil
        }
    }
}
