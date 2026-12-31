import SwiftUI

/// Shared reader for every book type. Listening mode adds a larger player and follows the audio.
struct PublishedStoryReaderView: View {
    enum Mode: Hashable {
        case read
        case listen(autoplay: Bool)

        var isListening: Bool { self != .read }
    }

    let story: PublishedStoryAdapter
    let mode: Mode
    let isSheet: Bool

    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(DataManager.self) private var dataManager
    @State private var showTranslations = false
    @State private var didAppear = false
    @State private var scrollTarget: String?
    private let rows: [Row]
    private let anchorByUnit: [String: String]

    /// One flat list of rows, so every page and paragraph is a scroll target.
    private struct Row: Identifiable {
        enum Content {
            case header(Int)
            case paragraph(PublishedStoryAdapter.Paragraph)
        }
        let id: String
        let content: Content
    }

    init(story: PublishedStoryAdapter, mode: Mode, isSheet: Bool = false) {
        self.story = story
        self.mode = mode
        self.isSheet = isSheet
        var rows: [Row] = []
        var anchors: [String: String] = [:]
        for (index, page) in story.pages.enumerated() {
            rows.append(Row(id: "page-\(index)", content: .header(index)))
            for (offset, paragraph) in page.paragraphs.enumerated() {
                let id = "page-\(index)-\(offset)"
                rows.append(Row(id: id, content: .paragraph(paragraph)))
                for unit in paragraph.units where anchors[unit.id] == nil { anchors[unit.id] = id }
            }
        }
        self.rows = rows
        anchorByUnit = anchors
    }

    private var isCurrent: Bool { player.isCurrent(story) }
    private var highlight: PublishedStoryPlaybackPlan.Highlight? { isCurrent ? player.highlight : nil }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(rows) { row in
                        switch row.content {
                        case .header(let index):
                            pageHeader(story.pages[index], previous: index > 0 ? story.pages[index - 1] : nil)
                        case .paragraph(let paragraph):
                            PublishedStoryParagraphView(
                                paragraph: paragraph,
                                resolver: library.mediaCache.resolver,
                                showTranslation: showTranslations,
                                highlight: activeHighlight(in: paragraph),
                                playableUnits: Set(paragraph.units.map(\.id).filter { story.clip(forUnit: $0) != nil }),
                                onPlay: { unitID in
                                    player.attach(story)
                                    player.playUnit(unitID)
                                }
                            )
                        }
                    }
                    if story.pages.isEmpty {
                        ContentUnavailableView("Nothing to Read", systemImage: "book")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: highlight?.textUnitID) { _, unitID in
                guard let unitID, !player.isPlayingSingleUnit, let anchor = anchor(forUnit: unitID) else { return }
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(anchor, anchor: .center) }
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                proxy.scrollTo(target, anchor: .top)
                scrollTarget = nil
            }
            .onAppear { appear(proxy) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if story.hasAudio {
                PublishedStoryPlayerBar(story: story, expanded: mode.isListening)
            }
        }
        .navigationTitle(story.metadata.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if story.hasTranslations {
                    Toggle(isOn: $showTranslations) {
                        Label("Show Translations", systemImage: "translate")
                    }
                    .toggleStyle(.button)
                    .accessibilityLabel("Show Translations")
                    .accessibilityValue(showTranslations ? "On" : "Off")
                }
                contentsMenu
            }
        }
        .onDisappear(perform: leave)
    }

    private var contentsMenu: some View {
        Menu {
            ForEach(Array(story.pages.enumerated()).filter { $0.element.startsChapter || Self.isMatter($0.element) }, id: \.offset) { index, page in
                Button(Self.isMatter(page) ? page.title : page.chapterTitle) {
                    scrollTarget = "page-\(index)"
                }
            }
        } label: {
            Label("Contents", systemImage: "list.bullet")
        }
    }

    private static func isMatter(_ page: PublishedStoryAdapter.Page) -> Bool {
        page.kind == .frontMatter || page.kind == .backMatter
    }

    @ViewBuilder
    private func pageHeader(_ page: PublishedStoryAdapter.Page, previous: PublishedStoryAdapter.Page?) -> some View {
        let isMatter = Self.isMatter(page)
        // A repeated fallback image is shown once per chapter.
        let showsImage = page.image != nil && (page.startsChapter || page.image != previous?.image)
        VStack(alignment: .leading, spacing: 10) {
            if page.startsChapter && !isMatter {
                Text(page.chapterTitle)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            if isMatter || page.title != page.chapterTitle {
                Text(page.title)
                    .font(isMatter ? .title3.bold() : .headline)
                    .foregroundStyle(isMatter ? .primary : .secondary)
                    .accessibilityAddTraits(.isHeader)
                if showTranslations, let translation = page.titleTranslation {
                    Text(translation).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if showsImage, let image = page.image {
                PublishedStoryImage(url: library.mediaCache.resolver.url(forPackagePath: image.storagePath),
                                    contentMode: .fit, placeholderIcon: "photo",
                                    accessibilityText: image.alt ?? "Illustration for \(page.title)")
                    .frame(maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, previous == nil ? 0 : 16)
    }

    private func activeHighlight(in paragraph: PublishedStoryAdapter.Paragraph) -> PublishedStoryPlaybackPlan.Highlight? {
        guard let highlight, paragraph.units.contains(where: { $0.id == highlight.textUnitID }) else { return nil }
        return highlight
    }

    private func anchor(forUnit unitID: String) -> String? { anchorByUnit[unitID] }

    private func appear(_ proxy: ScrollViewProxy) {
        if !isSheet { dataManager.isFullScreen = true }
        if isCurrent || !player.isActive { player.attach(story) }
        if isCurrent {
            player.isInBackground = false
            if let unitID = player.highlight?.textUnitID, let anchor = anchor(forUnit: unitID) {
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    proxy.scrollTo(anchor, anchor: .center)
                }
            }
        }
        guard !didAppear else { return }
        didAppear = true
        if mode == .listen(autoplay: true) {
            player.attach(story)
            player.isInBackground = false
            if !player.isPlaying { player.play() }
        }
    }

    private func leave() {
        if !isSheet { dataManager.isFullScreen = false }
        guard isCurrent else { return }
        if player.isPlaying && !player.isPlayingSingleUnit {
            player.isInBackground = true
        } else {
            player.stop()
        }
    }
}

private struct PublishedStoryParagraphView: View {
    let paragraph: PublishedStoryAdapter.Paragraph
    let resolver: PublishedStoryMediaResolver
    let showTranslation: Bool
    let highlight: PublishedStoryPlaybackPlan.Highlight?
    let playableUnits: Set<String>
    let onPlay: (String) -> Void

    @ScaledMetric(relativeTo: .subheadline) private var portraitSize: CGFloat = 28

    private var translation: String {
        paragraph.units.compactMap(\.translation).joined(separator: " ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                if let heading = paragraph.heading {
                    Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
                }
                if let speaker = paragraph.speaker {
                    HStack(spacing: 8) {
                        if let portrait = speaker.portrait {
                            PublishedStoryImage(url: resolver.url(forPackagePath: portrait.storagePath), placeholderIcon: "person.fill")
                                .frame(width: min(portraitSize, 48), height: min(portraitSize, 48))
                                .clipShape(Circle())
                        }
                        Text(speaker.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(attributedText)
                    .font(.body)
                    .lineSpacing(5)
                    .tint(.primary)
                    .environment(\.openURL, OpenURLAction { url in
                        if let index = Int(url.lastPathComponent), paragraph.units.indices.contains(index) {
                            onPlay(paragraph.units[index].id)
                        }
                        return .handled
                    })
                    .accessibilityLabel(paragraph.units.map(\.text).joined(separator: " "))
                    .accessibilityAddTraits(highlight == nil ? [] : .isSelected)
                    .accessibilityActions {
                        ForEach(playable) { unit in
                            Button("Play \(unit.text)") { onPlay(unit.id) }
                        }
                    }
                if showTranslation && !translation.isEmpty {
                    Text(translation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            playControl
        }
    }

    private var playable: [PublishedStoryAdapter.Unit] {
        paragraph.units.filter { playableUnits.contains($0.id) }
    }

    @ViewBuilder
    private var playControl: some View {
        let units = playable
        if units.count == 1 {
            Button { onPlay(units[0].id) } label: { playIcon }
                .buttonStyle(.plain)
                .accessibilityLabel("Play this line")
        } else if units.count > 1 {
            Menu {
                ForEach(units) { unit in
                    Button(unit.text) { onPlay(unit.id) }
                }
            } label: { playIcon }
                .accessibilityLabel("Play a line from this paragraph")
        }
    }

    private var playIcon: some View {
        Image(systemName: "speaker.wave.2")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(minWidth: 36, minHeight: 36)
            .contentShape(Rectangle())
    }

    private var attributedText: AttributedString {
        var result = AttributedString()
        for (index, unit) in paragraph.units.enumerated() {
            if index > 0 { result += AttributedString(" ") }
            var part = AttributedString(unit.text)
            part.foregroundColor = .primary
            if playableUnits.contains(unit.id) {
                part.link = URL(string: "learnci-unit://play/\(index)")
            }
            if let highlight, highlight.textUnitID == unit.id {
                part.backgroundColor = Color.yellow.opacity(0.28)
                if let tokenID = highlight.tokenID,
                   let token = unit.tokens.first(where: { $0.id == tokenID }),
                   let range = CodePointRange.range(in: unit.text, start: token.characterStart, end: token.characterEnd),
                   let wordRange = Range(range, in: part) {
                    part[wordRange].backgroundColor = Color.orange.opacity(0.6)
                }
            }
            result += part
        }
        return result
    }
}
