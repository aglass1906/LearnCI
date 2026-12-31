import SwiftUI
import SwiftData

struct SavedStudyWordsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthManager.self) private var authManager
    @Environment(DataManager.self) private var dataManager
    @Environment(AudioManager.self) private var audioManager
    @Environment(SavedStudyWordManager.self) private var savedStudyWordManager
    @Environment(SyncManager.self) private var syncManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Query(sort: \SavedStudyWord.createdAt, order: .reverse) private var savedWords: [SavedStudyWord]
    @Query(sort: \MarkedStudyWord.createdAt, order: .reverse) private var legacyMarkedWords: [MarkedStudyWord]

    @State private var sourceFilter: SavedStudyWordSourceType?
    @State private var searchText = ""
    @State private var reviewDeck: DeckMetadata?
    @State private var isPreparingReview = false
    @State private var reviewTask: Task<Void, Never>?

    private var currentUserID: String? {
        authManager.currentUser
    }

    private var userSavedWords: [SavedStudyWord] {
        guard let currentUserID else { return [] }
        return savedWords.filter { $0.userID == currentUserID }
    }

    private var filteredWords: [SavedStudyWord] {
        userSavedWords.filter { word in
            if let sourceFilter, word.sourceType != sourceFilter { return false }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return true }
            return word.word.localizedCaseInsensitiveContains(query) ||
                (word.translation?.localizedCaseInsensitiveContains(query) == true) ||
                (word.sentenceTarget?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    var body: some View {
        List {
            if userSavedWords.isEmpty {
                ContentUnavailableView(
                    "No Saved Study Words",
                    systemImage: "star",
                    description: Text("Save words from flashcards, stories, YouTube Study mode, and podcast Study mode.")
                )
                .listRowBackground(Color.clear)
            } else {
                reviewSection
                filtersSection
                wordsSection
            }
        }
        .navigationTitle("Saved Study Words")
        .searchable(text: $searchText, prompt: "Search words")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task {
                        await syncManager.syncNow(modelContext: modelContext)
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .symbolEffect(.bounce, value: syncManager.isSyncing)
                }
                .disabled(syncManager.isSyncing)
            }
        }
        .onAppear(perform: migrateLegacyMarkedWordsIfNeeded)
        .onDisappear { reviewTask?.cancel() }
        .overlay {
            if isPreparingReview {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing review…").font(.headline)
                    Button("Cancel") {
                        reviewTask?.cancel()
                        isPreparingReview = false
                    }
                    .buttonStyle(.bordered)
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityElement(children: .contain)
            }
        }
        .navigationDestination(item: $reviewDeck) { deck in
            GameView(
                availableGameTypes: [.flashcards],
                initialGameType: .flashcards,
                initialDeck: deck
            )
        }
    }

    private var reviewSection: some View {
        Section {
            Button {
                startReview(with: filteredWords)
            } label: {
                Label("Review \(filteredWords.count) Word\(filteredWords.count == 1 ? "" : "s")", systemImage: "play.fill")
                    .font(.headline)
            }
            .disabled(filteredWords.isEmpty)
        }
    }

    private var filtersSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "All", isSelected: sourceFilter == nil) {
                        sourceFilter = nil
                    }
                    ForEach(SavedStudyWordSourceType.allCases.filter { $0 != .other }) { type in
                        filterChip(title: type.label, isSelected: sourceFilter == type) {
                            sourceFilter = type
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var wordsSection: some View {
        Section {
            ForEach(filteredWords) { word in
                NavigationLink {
                    SavedStudyWordDetailView(word: word)
                } label: {
                    SavedStudyWordRow(word: word)
                }
            }
            .onDelete(perform: deleteSavedWords)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? Color.blue : Color.secondary.opacity(0.14))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func startReview(with words: [SavedStudyWord]) {
        let reviewWords = Array(words.prefix(100))
        guard !reviewWords.isEmpty else { return }
        let storyWords = reviewWords.filter { $0.sourceType == .story && $0.sourceReference != nil }
        guard !storyWords.isEmpty else {
            openReview(reviewWords, files: [:])
            return
        }

        isPreparingReview = true
        let items = PublishedStorySavedItems(library: library, userID: currentUserID, context: modelContext)
        reviewTask = Task {
            var files: [UUID: PublishedStorySavedItems.Files] = [:]
            for (sourceID, group) in Dictionary(grouping: storyWords, by: \.sourceId) {
                guard case .story(let story) = await items.load(sourceID: sourceID) else { continue }
                files.merge(await items.prepare(group, in: story)) { _, new in new }
            }
            guard !Task.isCancelled else { return }
            isPreparingReview = false
            openReview(reviewWords, files: files)
        }
    }

    /// Story items play the clip and show the image resolved from the current package. A sentence card has
    /// the sentence on the front and its translation on the back.
    private func openReview(_ words: [SavedStudyWord], files: [UUID: PublishedStorySavedItems.Files]) {
        let hasStoryItems = words.contains { $0.sourceType == .story && $0.sourceReference != nil }
        let cards = words.map { word -> LearningCard in
            let isStoryItem = word.sourceType == .story && word.sourceReference != nil
            let prepared = files[word.id]
            return LearningCard(
                id: word.id.uuidString,
                wordTarget: word.word,
                wordNative: word.translation ?? "",
                sentenceTarget: word.isStorySentence ? "" : (word.sentenceTarget ?? ""),
                sentenceNative: word.isStorySentence ? "" : (word.sentenceNative ?? ""),
                audioWordFile: isStoryItem ? (word.isStorySentence ? prepared?.sentenceAudio : prepared?.wordAudio) : word.audioWordFile,
                audioSentenceFile: isStoryItem ? (word.isStorySentence ? nil : prepared?.sentenceAudio) : word.audioSentenceFile,
                mediaFile: prepared?.image,
                type: .standard,
                order: 0,
                usage: nil,
                tags: [word.sourceType.label, word.partOfSpeech, word.level].compactMap { $0 },
                isMastered: nil,
                // The save control reads the reference, so a saved story item shows as saved here.
                sourceReference: isStoryItem ? word.sourceReference : nil
            )
        }
        guard !cards.isEmpty else { return }

        let language = Language(rawValue: words.first?.languageCode ?? "") ?? .spanish
        let deck = CardDeck(
            id: "saved_study_words_\(UUID().uuidString)",
            language: language,
            level: .beginner,
            title: "Saved Study Words",
            description: "\(cards.count) saved words",
            cards: cards,
            supportedModes: [.flashcards],
            baseFolderName: hasStoryItems ? PublishedStorySavedItems.folderName : nil
        )
        dataManager.registerVirtualDeck(deck)
        reviewDeck = DeckMetadata(
            id: deck.id,
            title: deck.title,
            description: deck.description,
            language: deck.language,
            level: deck.level,
            proficiencyLevel: nil,
            folderName: "Virtual",
            filename: "\(deck.id).json",
            supportedModes: [.flashcards],
            gameConfiguration: nil,
            coverImage: nil
        )
    }

    private func deleteSavedWords(at offsets: IndexSet) {
        let wordsToDelete = offsets.compactMap { filteredWords[safeStudyWords: $0] }
        for word in wordsToDelete {
            deleteSavedWord(word)
        }
    }

    private func deleteSavedWord(_ word: SavedStudyWord) {
        savedStudyWordManager.delete(word, in: modelContext)
    }

    private func migrateLegacyMarkedWordsIfNeeded() {
        guard let currentUserID else { return }
        let existingKeys = Set(userSavedWords.map {
            "\($0.normalizedWord)|\($0.languageCode)|\($0.sourceTypeRaw)|\($0.sourceId)"
        })
        for legacy in legacyMarkedWords where legacy.userID == currentUserID {
            let sourceType = SavedStudyWordSourceType(rawValue: legacy.resourceType) ?? .other
            let languageCode = Language(rawValue: legacy.resourceType)?.rawValue ?? "es"
            let key = "\(SavedStudyWord.normalize(legacy.word))|\(languageCode)|\(sourceType.rawValue)|\(legacy.resourceId)"
            guard !existingKeys.contains(key) else { continue }

            let capture = SavedStudyWordCapture(
                userID: legacy.userID,
                word: legacy.word,
                translation: legacy.translation,
                lemma: legacy.lemma,
                sentenceTarget: legacy.contextSnippet,
                sentenceNative: nil,
                languageCode: languageCode,
                level: nil,
                partOfSpeech: nil,
                verbTense: nil,
                grammarNotes: nil,
                sourceType: sourceType,
                sourceId: legacy.resourceId,
                sourceTitle: legacy.resourceId,
                sourceUrl: legacy.consumptionUrl,
                blockIndex: legacy.blockIndex,
                mediaStart: legacy.mediaTime,
                mediaEnd: nil,
                audioWordFile: nil,
                audioSentenceFile: nil,
                deckFolderName: nil
            )
            modelContext.insert(SavedStudyWord(capture: capture, createdAt: legacy.createdAt))
        }
        try? modelContext.save()
    }
}

private struct SavedStudyWordRow: View {
    let word: SavedStudyWord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(word.word)
                    .font(.headline)
                Spacer()
                Label(word.sourceType.label, systemImage: word.sourceType.icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if let translation = word.translation, !translation.isEmpty {
                Text(translation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let sentence = word.sentenceTarget, !sentence.isEmpty {
                Text(sentence)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SavedStudyWordDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthManager.self) private var authManager
    @Environment(AudioManager.self) private var audioManager
    @Environment(SavedStudyWordManager.self) private var savedStudyWordManager
    @Environment(PublishedStoryLibrary.self) private var library
    let word: SavedStudyWord

    @State private var storyLoad: PublishedStorySavedItems.Load?
    @State private var storyFiles = PublishedStorySavedItems.Files()
    @State private var readerTarget: StoryReaderTarget?
    @State private var activeClipEnd: Double?
    @State private var youtubeClip: SavedStudyWordYouTubeClip?
    @State private var showDeleteConfirmation = false

    private var language: Language {
        Language(rawValue: word.languageCode) ?? .spanish
    }

    /// A word or sentence saved with a story source reference. Older story words have none.
    private var isStoryItem: Bool {
        word.sourceType == .story && word.sourceReference != nil
    }

    private var storyStatus: PublishedStoryStudyItems.SourceStatus? {
        PublishedStorySavedItems.status(of: word, in: storyLoad)
    }

    private struct StoryReaderTarget: Identifiable {
        let story: PublishedStoryAdapter
        let unitID: String
        var id: String { unitID }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(word.word)
                            .font(word.isStorySentence ? .title3.weight(.semibold) : .system(size: 30, weight: .bold, design: .serif))

                        Button(action: playWordAudio) {
                            Image(systemName: "speaker.wave.2.fill")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(word.isStorySentence ? "Play sentence audio" : "Play word audio")
                    }

                    if let translation = word.translation, !translation.isEmpty {
                        Text(translation)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Context") {
                if let sentence = word.sentenceTarget, !sentence.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        Text(sentence)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Button(action: { playContextAudio(sentence) }) {
                            Image(systemName: "speaker.wave.2.fill")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(sourceClipBounds == nil || (word.sourceType == .story && storySourceURL == nil) ? "Play sentence audio" : "Play source clip")
                    }
                }
                if let native = word.sentenceNative, !native.isEmpty {
                    Text(native)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Learning Metrics") {
                metricRow("Level", word.level)
                metricRow("Part of speech", word.partOfSpeech)
                metricRow("Lemma", word.lemma)
                metricRow("Verb tense", word.verbTense)
                metricRow("Notes", word.grammarNotes)
            }

            Section("Source") {
                Label(word.sourceTitle, systemImage: word.sourceType.icon)
                if isStoryItem { storySourceControls }
                if word.sourceType != .story, let sourceUrl = word.sourceUrl, let url = URL(string: sourceUrl) {
                    Link("Open Source", destination: url)
                }
                if let mediaStart = word.mediaStart {
                    Text(sourceClipLabel(start: mediaStart, end: word.mediaEnd))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Study Word")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete saved word")
            }
        }
        .confirmationDialog(
            "Delete Saved Word?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteSavedWord()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This removes the word from Saved Study Words on this device and from sync.")
        }
        .sheet(item: $readerTarget) { target in
            NavigationStack {
                PublishedStoryReaderView(story: target.story, mode: .read, isSheet: true, focusUnitID: target.unitID)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Done") { readerTarget = nil }
                        }
                    }
            }
        }
        .sheet(item: $youtubeClip) { clip in
            SavedStudyWordYouTubeClipPlayer(clip: clip)
                .presentationDetents([.medium, .large])
        }
        .onChange(of: audioManager.streamCurrentTime) { _, currentTime in
            guard let activeClipEnd, currentTime >= activeClipEnd else { return }
            audioManager.pauseStream()
            self.activeClipEnd = nil
        }
        .task(id: word.id) { await loadStorySource() }
        .onDisappear {
            activeClipEnd = nil
            if isStoryItem { audioManager.stopAudio() }
        }
    }

    // MARK: Story source

    @ViewBuilder
    private var storySourceControls: some View {
        switch storyStatus {
        case .unavailable:
            Label("Source unavailable", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        case .updated(let revision):
            VStack(alignment: .leading, spacing: 8) {
                Label("Updated in story", systemImage: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text(revision.target)
                if let native = revision.native { Text(native).foregroundStyle(.secondary) }
                Button("Accept New Text") { accept(revision) }
                    .buttonStyle(.bordered)
            }
            openInStoryButton
        case .current:
            openInStoryButton
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var openInStoryButton: some View {
        if case .story(let story) = storyLoad, let reference = word.sourceReference {
            Button {
                readerTarget = StoryReaderTarget(story: story, unitID: reference.textUnitID)
            } label: {
                Label("Open in Story", systemImage: "book")
            }
        }
    }

    /// Reads the current package. An unchanged or moved unit keeps the item, a changed one waits for the
    /// learner, and a missing one leaves the snapshot alone.
    private func loadStorySource() async {
        guard isStoryItem, let reference = word.sourceReference else { return }
        let items = PublishedStorySavedItems(library: library, userID: authManager.currentUser, context: modelContext)
        let load = await items.load(sourceID: word.sourceId)
        guard !Task.isCancelled else { return }
        storyLoad = load
        guard case .story(let story) = load,
              case .current = PublishedStoryStudyItems.status(of: reference, isSentence: word.isStorySentence, in: story),
              let unit = PublishedStoryStudyItems.unit(for: reference, in: story) else { return }
        if word.relocate(to: unit, in: story) { try? modelContext.save() }
        storyFiles = await items.prepare([word], in: story)[word.id] ?? .init()
    }

    private func accept(_ revision: PublishedStoryStudyItems.Revision) {
        word.accept(revision)
        try? modelContext.save()
        Task { await loadStorySource() }
    }

    private func playStoryClip(named file: String?, text: String) -> Bool {
        guard isStoryItem, storyStatus != .unavailable, let file,
              audioManager.audioExists(named: file, folderName: PublishedStorySavedItems.folderName) else { return false }
        audioManager.playAudio(
            named: file,
            folderName: PublishedStorySavedItems.folderName,
            text: text,
            language: language,
            useFallback: true
        )
        return true
    }

    private func playWordAudio() {
        if playStoryClip(named: word.isStorySentence ? storyFiles.sentenceAudio : storyFiles.wordAudio, text: word.word) {
            return
        }
        if let audioWordFile = word.audioWordFile,
           audioManager.audioExists(named: audioWordFile, folderName: word.deckFolderName) {
            audioManager.playAudio(
                named: audioWordFile,
                folderName: word.deckFolderName,
                text: word.word,
                language: language,
                useFallback: true
            )
        } else {
            audioManager.speak(text: word.word, language: language, gender: nil, rate: 0.5)
        }
    }

    private func playContextAudio(_ sentence: String) {
        if playStoryClip(named: storyFiles.sentenceAudio, text: sentence) {
            return
        }
        if playSourceClipIfAvailable() {
            return
        }

        if let audioSentenceFile = word.audioSentenceFile,
           audioManager.audioExists(named: audioSentenceFile, folderName: word.deckFolderName) {
            audioManager.playAudio(
                named: audioSentenceFile,
                folderName: word.deckFolderName,
                text: sentence,
                language: language,
                useFallback: true
            )
        } else {
            audioManager.speak(text: sentence, language: language, gender: nil, rate: 0.5)
        }
    }

    private func playSourceClipIfAvailable() -> Bool {
        switch word.sourceType {
        case .podcast:
            guard let bounds = sourceClipBounds else { return false }
            guard let sourceUrl = word.sourceUrl,
                  let url = URL(string: sourceUrl) else { return false }
            playStreamClip(url: url, bounds: bounds)
            return true
        case .story:
            guard word.sourceReference == nil, let bounds = sourceClipBounds, let url = storySourceURL else { return false }
            playStreamClip(url: url, bounds: bounds)
            return true
        case .youtube:
            guard let bounds = sourceClipBounds else { return false }
            guard let videoID = youtubeVideoID() else { return false }
            youtubeClip = SavedStudyWordYouTubeClip(
                videoID: videoID,
                videoURL: nil,
                title: word.sourceTitle,
                start: bounds.start,
                end: bounds.end
            )
            return true
        case .flashcard, .other:
            return false
        }
    }

    private func playStreamClip(url: URL, bounds: (start: Double, end: Double)) {
        activeClipEnd = bounds.end
        audioManager.streamAudio(url: url, startAt: bounds.start)
        audioManager.playStream()
        audioManager.updateStreamNowPlayingInfo(title: word.sourceTitle, artist: word.sourceType.label)
    }

    private var sourceClipBounds: (start: Double, end: Double)? {
        guard let mediaStart = word.mediaStart else { return nil }
        let rawEnd: Double
        if let mediaEnd = word.mediaEnd, mediaEnd > mediaStart {
            rawEnd = mediaEnd
        } else {
            rawEnd = mediaStart + 6
        }

        let start = max(0, mediaStart - 0.35)
        let end = max(start + 1, rawEnd + 0.6)
        return (start, end)
    }

    /// Words saved from stories keep their source clip only when the saved reference
    /// still resolves inside the configured media bucket.
    private var storySourceURL: URL? {
        guard let source = word.sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !source.isEmpty else { return nil }
        return PublishedStoryMediaResolver.configured.url(forSavedSource: source)
    }

    private func youtubeVideoID() -> String? {
        let sourceId = word.sourceId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sourceId.isEmpty {
            return sourceId
        }

        guard let sourceUrl = word.sourceUrl,
              let url = URL(string: sourceUrl) else { return nil }

        if url.host?.contains("youtu.be") == true {
            return url.pathComponents.dropFirst().first
        }

        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let id = components.queryItems?.first(where: { $0.name == "v" })?.value,
           !id.isEmpty {
            return id
        }

        return nil
    }

    private func sourceClipLabel(start: Double, end: Double?) -> String {
        if let end, end > start {
            return "Clip \(formatTime(start))-\(formatTime(end))"
        }
        return "Saved at \(formatTime(start))"
    }

    private func deleteSavedWord() {
        activeClipEnd = nil
        audioManager.pauseStream()
        savedStudyWordManager.delete(word, in: modelContext)
        dismiss()
    }

    @ViewBuilder
    private func metricRow(_ title: String, _ value: String?) -> some View {
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LabeledContent(title, value: value)
        }
    }

    private func formatTime(_ time: Double) -> String {
        let total = Int(time.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

private extension Array {
    subscript(safeStudyWords index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private struct SavedStudyWordYouTubeClip: Identifiable {
    let id = UUID()
    let videoID: String
    let videoURL: String?
    let title: String
    let start: Double
    let end: Double
}

private struct SavedStudyWordYouTubeClipPlayer: View {
    let clip: SavedStudyWordYouTubeClip

    @Environment(\.dismiss) private var dismiss
    @State private var watchDuration: TimeInterval = 0
    @State private var seekAndPlayRequest: Double?
    @State private var pauseRequest: Bool?
    @State private var didStartPlayback = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                YouTubePlayerView(
                    videoID: clip.videoID,
                    videoURL: clip.videoURL,
                    watchDuration: $watchDuration,
                    pauseRequest: $pauseRequest,
                    seekAndPlayRequest: $seekAndPlayRequest,
                    initialPlaybackTime: clip.start,
                    shouldResumePlayback: true,
                    onPlaybackSnapshot: handleSnapshot
                )
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 6) {
                    Text(clip.title)
                        .font(.headline)
                    Text("\(formatTime(clip.start))-\(formatTime(clip.end))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer()
            }
            .padding()
            .navigationTitle("Source Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        pauseRequest = true
                        dismiss()
                    }
                }
            }
            .onAppear {
                seekAndPlayRequest = clip.start
            }
            .onDisappear {
                pauseRequest = true
            }
        }
    }

    private func handleSnapshot(_ snapshot: YouTubePlayerPlaybackSnapshot) {
        if !didStartPlayback, snapshot.duration > 0 {
            didStartPlayback = true
            seekAndPlayRequest = clip.start
        }

        guard snapshot.isPlaying, snapshot.currentTime >= clip.end else { return }
        pauseRequest = true
    }

    private func formatTime(_ time: Double) -> String {
        let total = Int(time.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
