import SwiftUI

/// Story image backed by the story media cache, with a placeholder while missing or failed.
struct PublishedStoryImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    var placeholderIcon = "book.closed"
    var accessibilityText: String?

    @Environment(PublishedStoryLibrary.self) private var library
    @State private var loaded: (url: URL, image: UIImage)?
    @State private var failed = false

    private var image: UIImage? {
        guard let url else { return nil }
        if let loaded, loaded.url == url { return loaded.image }
        return library.mediaCache.cachedImage(for: url)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .accessibilityLabel(accessibilityText ?? "Illustration")
                    .accessibilityHidden(accessibilityText == nil)
            } else {
                ZStack {
                    Color.gray.opacity(0.2)
                    if url != nil && !failed {
                        ProgressView()
                    } else {
                        Image(systemName: placeholderIcon)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                }
                .aspectRatio(contentMode == .fit ? 16 / 9 : nil, contentMode: .fit)
                .accessibilityHidden(true)
            }
        }
        .task(id: url) {
            failed = false
            guard let url, image == nil else { return }
            if let result = await library.mediaCache.image(for: url) {
                loaded = (url, result)
            } else if !Task.isCancelled {
                failed = true
            }
        }
    }
}

struct PublishedStoryBadge: View {
    let text: String
    var icon: String?
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).accessibilityHidden(true) }
            Text(text)
        }
        .font(.caption2.weight(.bold))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
        .foregroundStyle(color)
    }
}

extension PublishedStoryV1.StoryType {
    var color: Color {
        switch self {
        case .storyBook: return .blue
        case .audioStory: return .teal
        case .interactiveStory: return .orange
        case .comicBook: return .indigo
        case .pictureBook: return .pink
        case .dialogueStory: return .purple
        }
    }
}

/// Lays badges out in rows and wraps when Dynamic Type needs more room.
struct PublishedStoryBadgeFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews, width: bounds.width)
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: maxX, height: y + rowHeight), frames)
    }
}

struct PublishedStoryBadges: View {
    let language: String
    let level: String?
    let type: PublishedStoryV1.StoryType?
    var isPrivate = false

    var body: some View {
        PublishedStoryBadgeFlow {
            if let type { PublishedStoryBadge(text: type.displayName, icon: type.icon, color: type.color) }
            PublishedStoryBadge(text: PublishedStoryFormat.languageName(language), color: .green)
            if let level, !level.isEmpty { PublishedStoryBadge(text: level, color: .orange) }
            if isPrivate { PublishedStoryBadge(text: "Private", icon: "lock.fill") }
        }
    }
}
