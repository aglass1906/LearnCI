import SwiftUI

/// Playback controls pinned to the bottom of the reader.
struct PublishedStoryPlayerBar: View {
    let story: PublishedStoryAdapter
    let expanded: Bool

    @Environment(PublishedStoryPlayer.self) private var player
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isCurrent: Bool { player.isCurrent(story) }
    private var sections: [PublishedStoryPlaybackPlan.Section] { story.playback.sections }
    private var index: Int { isCurrent ? player.sectionIndex : 0 }
    private var section: PublishedStoryPlaybackPlan.Section? { sections.indices.contains(index) ? sections[index] : nil }
    private var isPlaying: Bool { isCurrent && player.isPlaying }
    private var isSingle: Bool { isCurrent && player.isPlayingSingleUnit }
    private var duration: Double { Double(section?.durationMs ?? 0) / 1000 }
    private var elapsed: Double { isCurrent && !isSingle ? player.sectionElapsed : 0 }

    var body: some View {
        VStack(spacing: 8) {
            if isCurrent, let message = player.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.yellow)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if expanded && verticalSizeClass != .compact {
                expandedLayout
            } else {
                compactLayout
            }
        }
        .foregroundStyle(PlayerTheme.primaryText)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [PlayerTheme.backgroundTop, PlayerTheme.backgroundBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var compactLayout: some View {
        HStack(spacing: 4) {
            sectionMenu
            previousButton
            playButton(diameter: 44)
            nextButton
        }
    }

    private var expandedLayout: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                PublishedStoryImage(url: library.mediaCache.resolver.url(forPackagePath: activeImage?.storagePath),
                                    placeholderIcon: "headphones")
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                sectionMenu
            }
            ProgressView(value: min(elapsed, max(duration, 1)), total: max(duration, 1))
                .tint(PlayerTheme.accent)
                .accessibilityLabel("Section progress")
                .accessibilityValue("\(PlayerTimeFormat.clock(elapsed)) of \(PlayerTimeFormat.clock(duration))")
            HStack {
                Text(PlayerTimeFormat.clock(elapsed))
                Spacer()
                Text(PlayerTimeFormat.clock(duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(PlayerTheme.secondaryText)
            .accessibilityHidden(true)
            HStack(spacing: 32) {
                previousButton
                playButton(diameter: 56)
                nextButton
            }
        }
    }

    private var activeImage: PublishedStoryAdapter.Image? {
        if isCurrent, let unitID = player.highlight?.textUnitID, let unit = story.unit(unitID) {
            return story.image(forScene: unit.sceneID)
        }
        return story.pages.first { $0.id == section?.id }?.image ?? story.cover
    }

    private var sectionMenu: some View {
        Menu {
            ForEach(Array(sections.enumerated()), id: \.element.id) { offset, item in
                Button {
                    player.attach(story)
                    player.jump(toSection: offset)
                } label: {
                    if offset == index { Label(item.title, systemImage: "checkmark") } else { Text(item.title) }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(isSingle ? "Playing one line" : (section?.title ?? ""))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("Section \(index + 1) of \(sections.count)")
                    .font(.caption)
                    .foregroundStyle(PlayerTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose a section to play")
    }

    private var previousButton: some View {
        trackButton("backward.end.fill", label: "Previous section", enabled: index > 0) { player.previous() }
    }

    private var nextButton: some View {
        trackButton("forward.end.fill", label: "Next section", enabled: index + 1 < sections.count) {
            player.attach(story)
            player.next()
        }
    }

    private func trackButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: PlayerTheme.minTapTarget, height: PlayerTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private func playButton(diameter: CGFloat) -> some View {
        Button {
            player.attach(story)
            player.togglePlay()
        } label: {
            ZStack {
                Circle().fill(PlayerTheme.accent)
                if isCurrent && player.isLoading && player.isPlaying {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: diameter * 0.4, weight: .bold))
                }
            }
            .frame(width: diameter, height: diameter)
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}
