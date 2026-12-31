import Foundation

/// Builds saved study words from a published story and checks them against the story's current revision.
/// Story text is read only through `PublishedStoryAdapter`; no runtime AI is involved.
nonisolated enum PublishedStoryStudyItems {
    /// The `sourceId` of every item saved from one story row.
    static func sourceID(forRow rowID: UUID) -> String {
        rowID.uuidString.lowercased()
    }

    static func rowID(forSourceID sourceID: String) -> UUID? {
        UUID(uuidString: sourceID)
    }

    // MARK: - Captures

    static func wordCapture(
        story: PublishedStoryAdapter,
        match: PublishedStoryAdapter.WordMatch,
        userID: String
    ) -> SavedStudyWordCapture? {
        guard let unit = story.unit(match.occurrence.textUnitID) else { return nil }
        let entry = match.entry
        let passage = PublishedStoryFlashcardDeckBuilder.passage(for: match.occurrence, unit: unit, story: story)
        return SavedStudyWordCapture(
            userID: userID,
            word: entry.lemma,
            translation: entry.translation?.nonBlank,
            lemma: entry.lemma,
            sentenceTarget: passage.target.nonBlank,
            sentenceNative: passage.native.nonBlank,
            languageCode: story.targetLanguage,
            level: entry.estimatedCefr?.nonBlank,
            partOfSpeech: entry.partOfSpeech?.nonBlank,
            verbTense: nil,
            grammarNotes: nil,
            sourceType: .story,
            sourceId: sourceID(forRow: story.rowID),
            sourceTitle: story.metadata.title,
            sourceUrl: nil,
            blockIndex: nil,
            mediaStart: nil,
            mediaEnd: nil,
            audioWordFile: nil,
            audioSentenceFile: nil,
            deckFolderName: nil,
            sourceReference: reference(
                story: story, unit: unit,
                tokenID: match.occurrence.tokenID, vocabularyID: entry.id
            )
        )
    }

    /// Saves the whole text unit: its text is the item and its translation is the back of the card.
    static func sentenceCapture(
        story: PublishedStoryAdapter,
        unit: PublishedStoryAdapter.Unit,
        userID: String
    ) -> SavedStudyWordCapture {
        SavedStudyWordCapture(
            userID: userID,
            word: unit.text,
            translation: unit.translation?.nonBlank,
            lemma: nil,
            sentenceTarget: nil,
            sentenceNative: nil,
            languageCode: story.targetLanguage,
            level: story.metadata.level?.nonBlank,
            partOfSpeech: nil,
            verbTense: nil,
            grammarNotes: nil,
            sourceType: .story,
            sourceId: sourceID(forRow: story.rowID),
            sourceTitle: story.metadata.title,
            sourceUrl: nil,
            blockIndex: nil,
            mediaStart: nil,
            mediaEnd: nil,
            audioWordFile: nil,
            audioSentenceFile: nil,
            deckFolderName: nil,
            sourceReference: reference(story: story, unit: unit, tokenID: nil, vocabularyID: nil)
        )
    }

    /// The save control on a story flashcard uses the card's own source reference, so it saves exactly
    /// what the reader saves for the same word.
    static func capture(
        card: LearningCard,
        deck: CardDeck,
        sourceTitle: String,
        userID: String
    ) -> SavedStudyWordCapture? {
        guard let reference = card.sourceReference else { return nil }
        return SavedStudyWordCapture(
            userID: userID,
            word: card.wordTarget,
            translation: card.wordNative.nonBlank,
            lemma: card.wordTarget,
            sentenceTarget: card.sentenceTarget.nonBlank,
            sentenceNative: card.sentenceNative.nonBlank,
            languageCode: reference.languageCode,
            level: deck.level?.cerCode,
            partOfSpeech: nil,
            verbTense: nil,
            grammarNotes: nil,
            sourceType: .story,
            sourceId: reference.publishedStoryID.lowercased(),
            sourceTitle: sourceTitle,
            sourceUrl: nil,
            blockIndex: nil,
            mediaStart: nil,
            mediaEnd: nil,
            audioWordFile: nil,
            audioSentenceFile: nil,
            deckFolderName: nil,
            sourceReference: reference
        )
    }

    static func reference(
        story: PublishedStoryAdapter,
        unit: PublishedStoryAdapter.Unit,
        tokenID: String?,
        vocabularyID: String?
    ) -> LearningCardSourceReference {
        LearningCardSourceReference(
            publishedStoryID: sourceID(forRow: story.rowID),
            storyID: story.package.storyID,
            contentRevision: story.package.contentRevision,
            languageCode: story.targetLanguage,
            chapterID: unit.chapterID,
            sceneID: unit.sceneID,
            textUnitID: unit.id,
            contentHash: unit.contentHash,
            tokenID: tokenID,
            vocabularyID: vocabularyID,
            spokenUnitID: story.clip(forUnit: unit.id)?.id
        )
    }

    // MARK: - Revisions

    /// New text a learner can accept after the story's unit changed.
    struct Revision: Equatable, Sendable {
        let target: String
        let native: String?
        let contentHash: String
        let chapterID: String
        let sceneID: String
        let spokenUnitID: String?
        let contentRevision: Int
    }

    enum SourceStatus: Equatable, Sendable {
        /// The unit is unchanged or only moved.
        case current
        /// The unit's content hash changed. The snapshot is kept until the learner accepts.
        case updated(Revision)
        /// The unit or the story is gone. Only the snapshot remains.
        case unavailable
    }

    /// The unit a reference points at in the given story. Never resolves to a different unit.
    static func unit(for reference: LearningCardSourceReference, in story: PublishedStoryAdapter) -> PublishedStoryAdapter.Unit? {
        guard story.rowID == rowID(forSourceID: reference.publishedStoryID),
              story.package.storyID == reference.storyID,
              story.targetLanguage == reference.languageCode else { return nil }
        return story.unit(reference.textUnitID)
    }

    static func status(
        of reference: LearningCardSourceReference,
        isSentence: Bool,
        in story: PublishedStoryAdapter
    ) -> SourceStatus {
        guard let unit = unit(for: reference, in: story) else { return .unavailable }
        guard unit.contentHash != reference.contentHash else { return .current }

        var target = unit.text
        var native = unit.translation?.nonBlank
        if !isSentence,
           let tokenID = reference.tokenID,
           let match = story.word(forToken: tokenID, inUnit: unit.id),
           match.entry.id == reference.vocabularyID {
            let passage = PublishedStoryFlashcardDeckBuilder.passage(for: match.occurrence, unit: unit, story: story)
            target = passage.target
            native = passage.native.nonBlank
        }
        return .updated(Revision(
            target: target,
            native: native,
            contentHash: unit.contentHash,
            chapterID: unit.chapterID,
            sceneID: unit.sceneID,
            spokenUnitID: story.clip(forUnit: unit.id)?.id,
            contentRevision: story.package.contentRevision
        ))
    }

    // MARK: - Source audio

    struct ClipPlan: Equatable, Sendable {
        struct Range: Equatable, Sendable {
            let start: TimeInterval
            let end: TimeInterval
        }

        let clip: PublishedStoryV1.SpokenUnit
        let asset: PublishedStoryV1.AudioAsset
        let sentence: Range?
        let word: Range?
    }

    /// The clip for a saved item, resolved from the current package by spoken-unit ID.
    static func clipPlan(
        for reference: LearningCardSourceReference,
        isSentence: Bool,
        in story: PublishedStoryAdapter
    ) -> ClipPlan? {
        guard let unit = unit(for: reference, in: story) else { return nil }
        let clip = reference.spokenUnitID.flatMap(story.spokenUnit)
            .flatMap { $0.textUnitIDs.contains(unit.id) ? $0 : nil }
            ?? story.clip(forUnit: unit.id)
        guard let clip, let asset = story.asset(clip.audioAssetID) else { return nil }

        var sentence = unitRange(in: clip, unitID: unit.id)
        var word: ClipPlan.Range?
        if !isSentence, let tokenID = reference.tokenID {
            if let timing = PublishedStoryFlashcardDeckBuilder.wordTiming(for: tokenID, in: clip) {
                word = ClipPlan.Range(start: TimeInterval(timing.startMs) / 1000, end: TimeInterval(timing.endMs) / 1000)
            }
            if let match = story.word(forToken: tokenID, inUnit: unit.id) {
                let passage = PublishedStoryFlashcardDeckBuilder.passage(for: match.occurrence, unit: unit, story: story)
                if passage.usedSentence,
                   let range = PublishedStoryFlashcardDeckBuilder.sentenceRange(
                       in: clip, unitID: unit.id, start: passage.targetStart, end: passage.targetEnd
                   ) {
                    sentence = ClipPlan.Range(start: range.start, end: range.end)
                }
            }
        }
        return ClipPlan(clip: clip, asset: asset, sentence: sentence, word: word)
    }

    private static func unitRange(in clip: PublishedStoryV1.SpokenUnit, unitID: String) -> ClipPlan.Range? {
        guard clip.textUnitIDs.count > 1 else { return nil }
        let timings = clip.wordTimings.filter { $0.textUnitID == unitID }
        guard let first = timings.map(\.startMs).min(), let last = timings.map(\.endMs).max(), last > first else { return nil }
        return ClipPlan.Range(start: TimeInterval(first) / 1000, end: TimeInterval(last) / 1000)
    }
}

extension SavedStudyWord {
    /// Moves the reference to where the unit now lives. Used for unchanged and moved units.
    @discardableResult
    func relocate(to unit: PublishedStoryAdapter.Unit, in story: PublishedStoryAdapter) -> Bool {
        guard var reference = sourceReference else { return false }
        let spoken = story.clip(forUnit: unit.id)?.id
        guard reference.chapterID != unit.chapterID || reference.sceneID != unit.sceneID
                || reference.spokenUnitID != spoken || reference.contentRevision != story.package.contentRevision else { return false }
        reference.chapterID = unit.chapterID
        reference.sceneID = unit.sceneID
        reference.spokenUnitID = spoken
        reference.contentRevision = story.package.contentRevision
        sourceReference = reference
        updatedAt = Date()
        isSynced = false
        return true
    }

    /// Accepts the story's new text. The saved item keeps its identity and its place in the list.
    func accept(_ revision: PublishedStoryStudyItems.Revision) {
        guard var reference = sourceReference else { return }
        if isStorySentence {
            word = revision.target
            translation = revision.native
        } else {
            sentenceTarget = revision.target.nonBlank
            sentenceNative = revision.native
        }
        reference.contentHash = revision.contentHash
        reference.chapterID = revision.chapterID
        reference.sceneID = revision.sceneID
        reference.spokenUnitID = revision.spokenUnitID
        reference.contentRevision = revision.contentRevision
        sourceReference = reference
        updatedAt = Date()
        isSynced = false
    }
}

extension String {
    /// The trimmed text, or nil when nothing is left.
    nonisolated var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
