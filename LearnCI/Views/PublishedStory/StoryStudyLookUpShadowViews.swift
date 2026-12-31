import SwiftData
import SwiftUI

/// Look Up stage: the scene text with tappable published vocabulary, saving, and a short review of the
/// words saved during this scene. Words without a published entry stay untappable.
struct StoryStudyLookUpView: View {
    let session: StoryStudySession
    let story: PublishedStoryAdapter
    let page: PublishedStoryAdapter.Page?
    let showTranslations: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(AuthManager.self) private var authManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(SavedStudyWordManager.self) private var savedStudyWordManager
    @Query(filter: #Predicate<SavedStudyWord> { $0.sourceTypeRaw == "story" }) private var savedStoryWords: [SavedStudyWord]

    @State private var lookup: WordLookup?
    @State private var reviewing = false
    @State private var reviewSkipped = false

    private struct WordLookup: Identifiable {
        let unitID: String
        let tokenID: String
        var id: String { "\(unitID)/\(tokenID)" }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(hint).font(.subheadline).foregroundStyle(.secondary)
                if let page { paragraphs(page) }
                reviewSection
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $lookup) { target in
            if let match = story.word(forToken: target.tokenID, inUnit: target.unitID) {
                WordLookupSheet(
                    word: match.entry.lemma,
                    languageLabel: Language.fromStoredValue(story.targetLanguage).displayName,
                    translation: match.entry.translation,
                    partOfSpeech: match.entry.partOfSpeech,
                    isLoading: false,
                    seekTime: nil,
                    onSeek: { _ in },
                    onMarkForStudy: authManager.currentUser == nil ? nil : { toggleWord(match) },
                    isMarkedForStudy: savedWordKeys.contains(SavedStudyWord.normalize(match.entry.lemma))
                )
                .presentationDetents([.medium, .large])
            }
        }
    }

    private var hasPublishedWords: Bool {
        (page?.units ?? []).contains { !story.words(inUnit: $0.id).isEmpty }
    }

    private var hint: String {
        if !hasPublishedWords { return "This scene has no published vocabulary to look up." }
        return authManager.currentUser == nil
            ? "Tap an underlined word to see its published translation. Sign in to save words."
            : "Tap an underlined word to see its translation and save it for study."
    }

    private func paragraphs(_ page: PublishedStoryAdapter.Page) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(page.paragraphs) { paragraph in
                PublishedStoryParagraphView(
                    paragraph: paragraph,
                    resolver: library.mediaCache.resolver,
                    showTranslation: showTranslations,
                    highlight: nil,
                    playableUnits: [],
                    words: Dictionary(uniqueKeysWithValues: paragraph.units.map { ($0.id, story.words(inUnit: $0.id)) }),
                    savedWordKeys: savedWordKeys,
                    savedSentenceUnits: [],
                    emphasizedUnitID: nil,
                    canSave: false,
                    onPlay: { _ in },
                    onLookup: { unitID, tokenID in lookup = WordLookup(unitID: unitID, tokenID: tokenID) },
                    onToggleSentence: { _ in }
                )
            }
        }
    }

    // MARK: Review

    private var reviewEntries: [PublishedStoryV1.VocabularyEntry] {
        var seen = Set<String>()
        return story.vocabulary.filter {
            let key = SavedStudyWord.normalize($0.lemma)
            return session.markedWords.contains(key) && seen.insert(key).inserted
        }
    }

    @ViewBuilder
    private var reviewSection: some View {
        let entries = reviewEntries
        if !entries.isEmpty && !reviewSkipped {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(entries.count) \(entries.count == 1 ? "word" : "words") saved in this scene")
                    .font(.headline)
                if reviewing {
                    ForEach(entries, id: \.id) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.lemma).font(.title3.weight(.semibold))
                            if let translation = entry.translation {
                                Text(translation).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityElement(children: .combine)
                    }
                    Button("Done Reviewing") { reviewing = false; reviewSkipped = true }
                        .buttonStyle(.bordered).controlSize(.large)
                } else {
                    HStack {
                        Button("Review") { reviewing = true }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        Button("Skip Review") { reviewSkipped = true }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: Saving

    private var savedWordKeys: Set<String> {
        guard let userID = authManager.currentUser else { return [] }
        let sourceID = PublishedStoryStudyItems.sourceID(forRow: story.rowID)
        return Set(savedStoryWords
            .filter { $0.userID == userID && $0.sourceId == sourceID && !$0.isStorySentence }
            .map(\.normalizedWord))
    }

    private func toggleWord(_ match: PublishedStoryAdapter.WordMatch) {
        guard let userID = authManager.currentUser,
              let capture = PublishedStoryStudyItems.wordCapture(story: story, match: match, userID: userID) else { return }
        let key = SavedStudyWord.normalize(match.entry.lemma)
        let wasSaved = savedWordKeys.contains(key)
        savedStudyWordManager.toggleSave(capture: capture, in: modelContext, enrich: false)
        session.setWordMarked(key, marked: !wasSaved)
        if !wasSaved { reviewSkipped = false }
    }
}

/// Shadow stage: one card per paragraph. Each card plays the published clip, records the learner, and plays
/// the learner's take. Takes stay on this device and are deleted when the stage is left.
struct StoryStudyShadowView: View {
    let session: StoryStudySession
    let story: PublishedStoryAdapter
    let showTranslations: Bool

    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(\.openURL) private var openURL
    @State private var recorder = ShadowRecorder()
    @State private var playingClipCardID: String?
    @State private var clipTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Play a line, record yourself saying it, then tap Mine to hear your take. Recordings stay on this device.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if recorder.access == .denied {
                    deniedNotice
                }
                ForEach(session.chunk.shadowCards) { card in
                    cardView(card)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .onDisappear(perform: leave)
    }

    private var deniedNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Microphone access is off", systemImage: "mic.slash").font(.headline)
            Text("You can still play the lines. To record, allow the microphone in Settings, or skip this stage with Continue.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func units(_ card: ShadowCard) -> [PublishedStoryAdapter.Unit] {
        card.unitIDs.compactMap { story.unit($0) }
    }

    private func cardView(_ card: ShadowCard) -> some View {
        let text = units(card).map(\.text).joined(separator: " ")
        let translation = units(card).compactMap(\.translation).joined(separator: " ")
        let isRecording = recorder.recordingCardID == card.id
        let hasTake = recorder.takenCardIDs.contains(card.id)
        let clipPlaying = playingClipCardID == card.id
        let minePlaying = recorder.playingCardID == card.id
        return VStack(alignment: .leading, spacing: 10) {
            if let speaker = units(card).first?.speaker {
                Text(speaker.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
            }
            Text(text).font(.body).lineSpacing(5)
            if showTranslations && !translation.isEmpty {
                Text(translation).font(.subheadline).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { controls(card, isRecording, hasTake, clipPlaying, minePlaying) }
                VStack(spacing: 8) { controls(card, isRecording, hasTake, clipPlaying, minePlaying) }
            }
            if isRecording {
                Label("Recording…", systemImage: "waveform").font(.footnote).foregroundStyle(.red)
            }
            if let message = recorder.errorMessage, recorder.access != .denied, isRecording || hasTake {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func controls(_ card: ShadowCard, _ isRecording: Bool, _ hasTake: Bool,
                          _ clipPlaying: Bool, _ minePlaying: Bool) -> some View {
        Button { toggleClip(card) } label: {
            Label(clipPlaying ? "Stop" : "Play", systemImage: clipPlaying ? "stop.fill" : "play.fill")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered).controlSize(.large)
        .accessibilityLabel(clipPlaying ? "Stop the line" : "Play the line")

        Button { Task { await toggleRecording(card) } } label: {
            Label(isRecording ? "Stop" : "Record", systemImage: isRecording ? "stop.circle.fill" : "mic.fill")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .tint(isRecording ? .red : .accentColor)
        .disabled(recorder.access == .denied)
        .accessibilityLabel(isRecording ? "Stop recording" : "Record your take")

        Button { toggleTake(card) } label: {
            Label(minePlaying ? "Stop" : "Mine", systemImage: minePlaying ? "stop.fill" : "person.wave.2.fill")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered).controlSize(.large)
        .disabled(!hasTake)
        .accessibilityLabel(minePlaying ? "Stop your take" : "Play your take")
    }

    // MARK: Actions

    /// Plays the card's clips in order through the story player. One audio source at a time.
    private func toggleClip(_ card: ShadowCard) {
        let wasPlaying = playingClipCardID == card.id
        stopClip()
        guard !wasPlaying else { return }
        recorder.stopAll()
        if !player.isCurrent(story, mode: .study(sceneID: session.chunk.sceneID)) {
            player.attachStudy(story, sceneID: session.chunk.sceneID, loops: 1)
        }
        playingClipCardID = card.id
        clipTask = Task {
            for unitID in card.unitIDs {
                guard !Task.isCancelled else { break }
                player.playUnit(unitID)
                try? await Task.sleep(for: .milliseconds(200))
                while !Task.isCancelled, player.isPlayingSingleUnit, player.isPlaying || player.isLoading {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            if !Task.isCancelled { playingClipCardID = nil }
        }
    }

    private func stopClip() {
        clipTask?.cancel()
        clipTask = nil
        playingClipCardID = nil
        if case .study = player.mode, player.story?.rowID == story.rowID { player.pause() }
    }

    private func toggleRecording(_ card: ShadowCard) async {
        if recorder.recordingCardID == card.id {
            if let kept = recorder.stopRecording(), kept == card.id { session.markShadowed(card.unitIDs) }
            return
        }
        stopClip()
        await recorder.startRecording(card: card.id)
    }

    private func toggleTake(_ card: ShadowCard) {
        if recorder.playingCardID == card.id {
            recorder.stopPlayback()
        } else {
            stopClip()
            recorder.playTake(card: card.id)
        }
    }

    /// Leaving Shadow stops the clip, any recording in progress, and take playback, and deletes the takes.
    private func leave() {
        clipTask?.cancel()
        clipTask = nil
        playingClipCardID = nil
        recorder.teardown()
        if case .study = player.mode, player.story?.rowID == story.rowID { player.stop() }
    }
}
