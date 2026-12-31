import Foundation

/// Builds the Listening Challenge deck from a published story's `learning_manifest.cloze` entries.
///
/// One card is built per usable entry, using the entry ID as the card ID. Only the token range the entry
/// references is blanked, so a word repeated in the sentence is never blanked by mistake.
nonisolated enum PublishedStoryClozeDeckBuilder {
    typealias Scope = PublishedStoryFlashcardDeckBuilder.Scope

    static let folderPrefix = "story-cloze-"
    static let capability = "audio_cloze"
    static let blank = "_______"

    static func folderName(for rowID: UUID) -> String {
        folderPrefix + rowID.uuidString.lowercased()
    }

    static func deckID(rowID: UUID, scope: Scope) -> String {
        switch scope {
        case .wholeStory:
            return "story-cloze:\(rowID.uuidString.lowercased()):whole"
        case .chapter(let chapterID):
            return "story-cloze:\(rowID.uuidString.lowercased()):\(chapterID)"
        }
    }

    static func build(story: PublishedStoryAdapter, scope: Scope) -> CardDeck {
        let cards = story.package.learningManifest.cloze.compactMap { entry -> LearningCard? in
            makeCard(from: entry, story: story, scope: scope)
        }
        let title: String
        switch scope {
        case .wholeStory:
            title = story.metadata.title
        case .chapter(let chapterID):
            title = "\(story.metadata.title) · \(story.chapter(chapterID)?.title ?? chapterID)"
        }
        var deck = CardDeck(
            id: deckID(rowID: story.rowID, scope: scope),
            language: Language.fromStoredValue(story.targetLanguage),
            level: story.metadata.level.flatMap { PublishedStoryFlashcardDeckBuilder.learningLevel(from: $0) },
            title: title,
            description: "",
            cards: cards,
            proficiencyLevel: story.metadata.level.flatMap { PublishedStoryFlashcardDeckBuilder.proficiency(from: $0) },
            supportedModes: [],
            gameConfiguration: nil,
            defaults: nil,
            coverImage: nil,
            baseFolderName: folderName(for: story.rowID),
            nativeLanguage: Language.fromStoredValue(story.nativeLanguage)
        )
        deck = refreshingModes(of: deck, dropsCardsWithoutAudio: false)
        return deck
    }

    /// Recomputes what the deck supports. After media is prepared, a card whose sentence audio failed to
    /// download is dropped, because the game cannot be played without it.
    static func refreshingModes(of deck: CardDeck, dropsCardsWithoutAudio: Bool = true) -> CardDeck {
        var updated = deck
        if dropsCardsWithoutAudio {
            updated.cards = updated.cards.filter { $0.audioSentenceFile != nil }
            for index in updated.cards.indices { updated.cards[index].order = index }
        }
        updated.supportedModes = StoryGameProfile(cards: updated.cards).supportedModes
        updated.description = "\(updated.cards.count) listening exercises from this story"
        return updated
    }

    /// True when the deck is offered in the story's games.
    static func isPlayable(_ deck: CardDeck) -> Bool {
        deck.supportedModes?.contains(.audioCloze) == true
    }

    // MARK: - Cards

    private static func makeCard(
        from entry: PublishedStoryV1.Cloze,
        story: PublishedStoryAdapter,
        scope: Scope
    ) -> LearningCard? {
        guard entry.languageCode == story.targetLanguage,
              story.unitHasCapability(entry.textUnitID, capability),
              let unit = story.unit(entry.textUnitID),
              let clip = story.clip(forUnit: unit.id) else { return nil }
        if case .chapter(let chapterID) = scope, unit.chapterID != chapterID { return nil }

        let answer = entry.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty, let blanked = blankedSentence(unit: unit, tokenIDs: entry.tokenIDs) else { return nil }
        let wrong = wrongAnswers(entry.distractors, answer: answer)
        guard !wrong.isEmpty else { return nil }

        let hasWordAudio = wordRange(in: clip, unitID: unit.id, tokenIDs: entry.tokenIDs) != nil
        let translation = entry.vocabularyID.flatMap { id in story.vocabulary.first { $0.id == id }?.translation } ?? ""

        var card = LearningCard(
            id: entry.id,
            wordTarget: answer,
            wordNative: translation,
            sentenceTarget: unit.text,
            sentenceNative: unit.translation ?? "",
            audioWordFile: hasWordAudio ? "\(entry.id)-word.mp3" : nil,
            audioSentenceFile: "\(entry.id)-sentence.mp3",
            sourceReference: LearningCardSourceReference(
                publishedStoryID: story.rowID.uuidString.lowercased(),
                storyID: story.package.storyID,
                contentRevision: story.package.contentRevision,
                languageCode: story.targetLanguage,
                chapterID: unit.chapterID,
                sceneID: unit.sceneID,
                textUnitID: unit.id,
                contentHash: unit.contentHash,
                tokenID: entry.tokenIDs.first,
                vocabularyID: entry.vocabularyID,
                spokenUnitID: clip.id
            )
        )
        card.cloze = PreparedCloze(
            sentenceWithBlank: blanked,
            answer: answer,
            wrongAnswers: wrong,
            answerTokenIDs: entry.tokenIDs
        )
        return card
    }

    /// Replaces exactly the referenced token range with a blank. Offsets are Unicode code points.
    static func blankedSentence(unit: PublishedStoryAdapter.Unit, tokenIDs: [String]) -> String? {
        let tokens = tokenIDs.compactMap { id in unit.tokens.first { $0.id == id } }
        guard !tokenIDs.isEmpty, tokens.count == tokenIDs.count,
              let start = tokens.map(\.characterStart).min(),
              let end = tokens.map(\.characterEnd).max(),
              let range = CodePointRange.range(in: unit.text, start: start, end: end) else { return nil }
        var text = unit.text
        text.replaceSubrange(range, with: blank)
        return text
    }

    /// The published wrong answers without blanks, repeats of each other, or the answer itself.
    static func wrongAnswers(_ published: [String], answer: String) -> [String] {
        var seen: Set<String> = [normalized(answer)]
        var result: [String] = []
        for item in published {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(normalized(trimmed)).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Start and end in seconds of the answer inside its clip, when every answer token is timed.
    static func wordRange(
        in clip: PublishedStoryV1.SpokenUnit,
        unitID: String,
        tokenIDs: [String]
    ) -> (start: TimeInterval, end: TimeInterval)? {
        guard !tokenIDs.isEmpty else { return nil }
        let timings = tokenIDs.compactMap { id in
            clip.wordTimings.first { $0.tokenID == id && $0.textUnitID == unitID }
        }
        guard timings.count == tokenIDs.count,
              let first = timings.map(\.startMs).min(), let last = timings.map(\.endMs).max(), last > first
        else { return nil }
        return (TimeInterval(first) / 1000, TimeInterval(last) / 1000)
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
