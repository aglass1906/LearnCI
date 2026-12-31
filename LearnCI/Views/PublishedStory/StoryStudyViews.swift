import SwiftData
import SwiftUI

/// Opens a published story and runs its scene study session. Used from the overview and from Studying rows.
struct StoryStudyLauncherView: View {
    let storyID: UUID

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthManager.self) private var authManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(StoryStudyStore.self) private var studyStore

    @State private var session: StoryStudySession?
    @State private var story: PublishedStoryAdapter?
    @State private var failure: PublishedStoryError?
    @State private var nothingToStudy = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let session, let story {
                StoryStudySessionView(session: session, story: story)
            } else if let failure {
                ContentUnavailableView {
                    Label("This Story Can't Be Opened", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(PublishedStoryOverviewView.message(for: failure))
                } actions: {
                    if failure == .network { Button("Try Again") { attempt += 1 }.buttonStyle(.bordered) }
                    Button("Back") { dismiss() }.buttonStyle(.borderedProminent)
                }
            } else if nothingToStudy {
                ContentUnavailableView {
                    Label("Nothing to Study", systemImage: "book")
                } description: {
                    Text("This story has no scenes to study.")
                } actions: {
                    Button("Back") { dismiss() }.buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("Opening story…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: attempt) { await load() }
    }

    private func load() async {
        guard session == nil else { return }
        failure = nil
        do {
            let loaded = try await library.open(id: storyID, userID: authManager.currentUser, context: modelContext)
            let descriptor = FetchDescriptor<PublishedStorySummary>(predicate: #Predicate { $0.id == storyID })
            let summary = try? modelContext.fetch(descriptor).first
            if let started = StoryStudySession(
                story: loaded, updatedAtRaw: summary?.updatedAtRaw, coverPath: summary?.remoteCoverPath,
                userID: authManager.currentUser, store: studyStore, context: modelContext
            ) {
                story = loaded
                session = started
            } else {
                nothingToStudy = true
            }
        } catch let error as PublishedStoryError {
            failure = error
        } catch {}
    }
}

/// The study session shell: title, scene picker, stage rail, the current stage, and a bottom primary action.
struct StoryStudySessionView: View {
    let session: StoryStudySession
    let story: PublishedStoryAdapter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(DataManager.self) private var dataManager
    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(PublishedStoryLibrary.self) private var library

    @State private var showTranslations = false
    @State private var showText = false
    @State private var confirmContinue = false
    @State private var tick = 0

    private var page: PublishedStoryAdapter.Page? {
        story.pages.first { $0.id == session.chunk.pageID }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomAction }
        .navigationTitle(story.metadata.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar }
        .confirmationDialog(confirmTitle, isPresented: $confirmContinue, titleVisibility: .visible) {
            Button("Continue") { advance() }
            Button("Stay Here", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
        .onAppear {
            dataManager.isFullScreen = true
            prepareAudio()
        }
        .onDisappear {
            dataManager.isFullScreen = false
            session.persist()
            stopAudio()
        }
        .onChange(of: session.phase) { _, _ in prepareAudio() }
        .onChange(of: session.chunk.sceneID) { _, _ in
            showText = false
            prepareAudio()
        }
        .task(id: session.phase) { await runClock() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(story.metadata.title).font(.headline).lineLimit(2)
                    Text(session.chunk.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Text("Scene \(session.sceneNumber) of \(session.chunks.count)")
                    .font(.subheadline.weight(.semibold))
            }
            stageRail
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var stageRail: some View {
        ViewThatFits(in: .horizontal) {
            railItems(fill: true)
            ScrollView(.horizontal, showsIndicators: false) { railItems(fill: false) }
        }
    }

    private func railItems(fill: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(session.chunk.stages) { stage in
                let isCurrent = session.stage == stage
                let isDone = isStageDone(stage)
                Label(stage.title, systemImage: isDone ? "checkmark.circle.fill" : stage.icon)
                    .font(.footnote.weight(isCurrent ? .bold : .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: fill ? .infinity : nil)
                    .background(isCurrent ? Color.accentColor.opacity(0.18) : Color(.secondarySystemGroupedBackground), in: Capsule())
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(stage.title), \(isDone ? "done" : isCurrent ? "current stage" : "not started")")
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
    }

    private func isStageDone(_ stage: StoryStudyStage) -> Bool {
        switch session.phase {
        case .sceneDone, .storyDone: return true
        case .stage(let current):
            let stages = session.chunk.stages
            return (stages.firstIndex(of: stage) ?? 0) < (stages.firstIndex(of: current) ?? 0)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .stage(.read): readStage
        case .stage(.listen): listenStage
        case .stage(.lookUp): StoryStudyLookUpView(session: session, story: story, page: page, showTranslations: showTranslations)
        case .stage(.shadow): StoryStudyShadowView(session: session, story: story, showTranslations: showTranslations)
        case .sceneDone: wrapUpView
        case .storyDone: storyDoneView
        }
    }

    private var readStage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                sceneImage
                if session.chunk.hasAudio { readAudioControl }
                if let page { paragraphs(page) }
                readProgress
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private var readAudioControl: some View {
        let playing = isStudyAudioCurrent && player.isPlaying
        return Button {
            if isStudyAudioCurrent { player.togglePlay() } else { startAudio() }
        } label: {
            Label(playing ? "Pause Audio" : "Play Audio", systemImage: playing ? "pause.fill" : "play.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private var readProgress: some View {
        let target = StoryStudySession.readTargetSeconds
        let text = "Reading time \(Self.clock(session.readSeconds)) of \(Self.clock(target))"
        return VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: min(1, session.readSeconds / target))
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private var listenStage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                sceneImage
                listenControls
                if showText, let page {
                    paragraphs(page)
                }
                Button { showText.toggle() } label: {
                    Label(showText ? "Hide Text" : "Show Text", systemImage: showText ? "eye.slash" : "text.alignleft")
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private var listenControls: some View {
        let isCurrent = isStudyAudioCurrent
        let target = StoryStudySession.listenLoops
        let done = isCurrent && player.completedLoops >= target
        let pass = min(player.completedLoops + 1, target)
        let playing = isCurrent && player.isPlaying
        return VStack(spacing: 10) {
            Button {
                if done { replay() } else if isCurrent { player.togglePlay() } else { startAudio() }
            } label: {
                Label(done ? "Play Again" : (playing ? "Pause" : "Play"),
                      systemImage: done ? "arrow.counterclockwise" : (playing ? "pause.fill" : "play.fill"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Text(done ? "All \(target) plays finished" : "Play \(pass) of \(target)")
                .font(.subheadline).foregroundStyle(.secondary)
            if isCurrent, let message = player.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private var sceneImage: some View {
        if let image = page?.image {
            PublishedStoryImage(url: library.mediaCache.resolver.url(forPackagePath: image.storagePath),
                                contentMode: .fit, placeholderIcon: "photo",
                                accessibilityText: image.alt ?? "Illustration for \(session.chunk.title)")
                .frame(maxHeight: 300)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity)
        }
    }

    private func paragraphs(_ page: PublishedStoryAdapter.Page) -> some View {
        let active = isStudyAudioCurrent ? player.highlight : nil
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(page.paragraphs) { paragraph in
                PublishedStoryParagraphView(
                    paragraph: paragraph,
                    resolver: library.mediaCache.resolver,
                    showTranslation: showTranslations,
                    highlight: active.flatMap { value in
                        paragraph.units.contains { $0.id == value.textUnitID } ? value : nil
                    },
                    playableUnits: [],
                    words: [:],
                    savedWordKeys: [],
                    savedSentenceUnits: [],
                    emphasizedUnitID: nil,
                    canSave: false,
                    onPlay: { _ in },
                    onLookup: { _, _ in },
                    onToggleSentence: { _ in }
                )
            }
        }
    }

    // MARK: Wrap-up

    private var wrapUpView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(.green)
                .accessibilityHidden(true)
            Text("Scene \(session.sceneNumber) complete").font(.title2.bold())
            Text(session.isLastScene ? "That was the last scene." : "Keep going, or wrap up for today and resume here later.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private var storyDoneView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "party.popper.fill").font(.system(size: 56)).foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Story finished").font(.title2.bold())
            Text("You studied every scene of \(story.metadata.title). It has left Studying.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    // MARK: Bottom action

    private var bottomAction: some View {
        VStack(spacing: 8) {
            switch session.phase {
            case .stage:
                Button { confirmContinue = true } label: {
                    Text(isLastStage ? "Finish Scene" : "Continue").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
            case .sceneDone:
                Button {
                    session.nextScene()
                } label: {
                    Text(session.isLastScene ? "Finish Story" : "Next Scene").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                if !session.isLastScene {
                    Button("Wrap Up for Today") { saveAndExit() }.buttonStyle(.bordered).controlSize(.large)
                }
            case .storyDone:
                Button { dismiss() } label: { Text("Done").font(.headline).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var isLastStage: Bool {
        guard let stage = session.stage else { return false }
        return session.chunk.stages.last == stage
    }

    private var confirmTitle: String {
        guard let stage = session.stage else { return "Continue?" }
        return "Leave \(stage.title)?"
    }

    private var confirmMessage: String {
        switch session.stage {
        case .lookUp?:
            let count = session.markedWords.count
            return count == 0 ? "You haven't saved any words in this scene." : "You saved \(count) \(count == 1 ? "word" : "words") in this scene."
        case .shadow?:
            let total = session.chunk.shadowCards.count
            let done = session.chunk.shadowCards.filter { $0.unitIDs.contains { session.shadowedUnitIDs.contains($0) } }.count
            return "You recorded \(done) of \(total) lines."
        default: break
        }
        guard session.stage == .read else { return "This finishes the Listen stage for this scene." }
        if session.readSeconds >= StoryStudySession.readTargetSeconds { return "You reached the reading target." }
        return "You have read for \(Self.clock(session.readSeconds)) of the \(Self.clock(StoryStudySession.readTargetSeconds)) target."
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Save & Exit") { saveAndExit() }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if session.hasTranslations {
                Toggle(isOn: $showTranslations) { Label("Show Translations", systemImage: "translate") }
                    .toggleStyle(.button)
                    .accessibilityLabel("Show Translations")
                    .accessibilityValue(showTranslations ? "On" : "Off")
            }
            Menu {
                ForEach(Array(session.chunks.enumerated()), id: \.element.sceneID) { index, chunk in
                    Button {
                        stopAudio()
                        session.jump(toScene: chunk.sceneID)
                    } label: {
                        Label("\(index + 1). \(chunk.title)",
                              systemImage: chunk.sceneID == session.chunk.sceneID ? "location.fill" : (session.isCompleted(chunk.sceneID) ? "checkmark.circle" : "circle"))
                    }
                }
            } label: {
                Label("Scenes", systemImage: "list.bullet")
            }
            .accessibilityLabel("Scene picker")
        }
    }

    // MARK: Actions

    private func advance() {
        stopAudio()
        session.completeStage()
    }

    private func saveAndExit() {
        stopAudio()
        session.wrapUp()
        dismiss()
    }

    // MARK: Audio and clock

    private var isStudyAudioCurrent: Bool {
        player.isCurrent(story, mode: .study(sceneID: session.chunk.sceneID))
    }

    /// Selects this scene's audio for the stage that is showing. Read plays once on request; Listen loops.
    private func prepareAudio() {
        switch session.stage {
        case .read?:
            guard session.chunk.hasAudio else { stopAudio(); return }
            player.attachStudy(story, sceneID: session.chunk.sceneID, loops: 1)
            player.isInBackground = false
        case .listen?:
            player.attachStudy(story, sceneID: session.chunk.sceneID, loops: StoryStudySession.listenLoops)
            player.isInBackground = false
        case .shadow?:
            if !isStudyAudioCurrent { player.attachStudy(story, sceneID: session.chunk.sceneID, loops: 1) }
            player.isInBackground = false
        default:
            stopAudio()
        }
    }

    private func startAudio() {
        if !isStudyAudioCurrent { prepareAudio() }
        player.play()
    }

    private func replay() {
        prepareAudio()
        player.play()
    }

    private func stopAudio() {
        if case .study = player.mode, player.story?.rowID == story.rowID { player.stop() }
    }

    /// Counts a second at a time toward the current stage while the app is active.
    private func runClock() async {
        guard session.stage != nil else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, scenePhase == .active else { continue }
            switch session.stage {
            case .read?: session.addSeconds(1)
            case .listen?: if isStudyAudioCurrent && player.isPlaying { session.addSeconds(1) }
            case .lookUp?, .shadow?: session.addSeconds(1)
            default: break
            }
            tick += 1
            if tick % 10 == 0 { session.persist() }
        }
    }

    private static func clock(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
