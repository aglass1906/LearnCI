import SwiftData
import SwiftUI

struct PublishedStoryLibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthManager.self) private var authManager
    @Environment(SyncManager.self) private var syncManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Query(sort: \PublishedStorySummary.updatedAt, order: .reverse) private var summaries: [PublishedStorySummary]

    @State private var languageFilter: String?
    @State private var typeFilter: PublishedStoryV1.StoryType?

    private var stories: [PublishedStorySummary] {
        summaries.filter { $0.isVisible(to: authManager.currentUser) }
    }

    private var filtered: [PublishedStorySummary] {
        stories.filter {
            (languageFilter == nil || $0.language == languageFilter) && (typeFilter == nil || $0.storyType == typeFilter)
        }
    }

    private var languages: [String] {
        Set(stories.map(\.language)).sorted { PublishedStoryFormat.languageName($0) < PublishedStoryFormat.languageName($1) }
    }

    private var isFiltered: Bool { languageFilter != nil || typeFilter != nil }

    var body: some View {
        List {
            if library.syncFailed {
                Label(stories.isEmpty ? "Couldn't load stories. Check your connection and try again."
                                      : "Couldn't refresh stories. Showing saved stories.",
                      systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !stories.isEmpty {
                filterBar
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            if filtered.isEmpty {
                emptyState
            }
            ForEach(filtered) { story in
                NavigationLink {
                    PublishedStoryOverviewView(storyID: story.id, summary: story, userID: authManager.currentUser)
                } label: {
                    PublishedStoryCard(
                        story: story,
                        coverURL: library.mediaCache.resolver.url(forObjectKey: story.remoteCoverPath),
                        isPrivate: !story.isPublic && story.isOwned(by: authManager.currentUser)
                    )
                }
            }
        }
        .navigationTitle("Stories")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    if library.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(library.isSyncing)
                .accessibilityLabel("Refresh stories")
            }
        }
        .refreshable { await refresh() }
        .task { await refresh() }
    }

    private var filterBar: some View {
        PublishedStoryBadgeFlow(spacing: 8) {
            Menu {
                Picker("Language", selection: $languageFilter) {
                    Text("All Languages").tag(String?.none)
                    ForEach(languages, id: \.self) { code in
                        Text(PublishedStoryFormat.languageName(code)).tag(String?.some(code))
                    }
                }
            } label: {
                filterLabel(languageFilter.map(PublishedStoryFormat.languageName) ?? "All Languages", icon: "globe")
            }
            .accessibilityLabel("Language filter")
            .accessibilityValue(languageFilter.map(PublishedStoryFormat.languageName) ?? "All Languages")

            Menu {
                Picker("Book Type", selection: $typeFilter) {
                    Text("All Types").tag(PublishedStoryV1.StoryType?.none)
                    ForEach(PublishedStoryV1.StoryType.allCases, id: \.self) { type in
                        Label(type.displayName, systemImage: type.icon).tag(PublishedStoryV1.StoryType?.some(type))
                    }
                }
            } label: {
                filterLabel(typeFilter?.displayName ?? "All Types", icon: "books.vertical")
            }
            .accessibilityLabel("Book type filter")
            .accessibilityValue(typeFilter?.displayName ?? "All Types")
        }
        .buttonStyle(.borderless)
    }

    private func filterLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(title)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.12), in: Capsule())
        .foregroundStyle(Color.accentColor)
    }

    @ViewBuilder
    private var emptyState: some View {
        if isFiltered {
            ContentUnavailableView {
                Label("No Matching Stories", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("Try clearing your filters.")
            } actions: {
                Button("Clear Filters") {
                    languageFilter = nil
                    typeFilter = nil
                }
            }
        } else if library.isSyncing || (!library.hasSynced && !library.syncFailed && !UITestMode.isActive) {
            HStack {
                Spacer()
                ProgressView("Loading stories…")
                Spacer()
            }
            .padding(.vertical, 40)
        } else {
            ContentUnavailableView("No Stories Yet", systemImage: "book",
                                   description: Text("Published stories will appear here."))
        }
    }

    private func refresh() async {
        await syncManager.syncPublishedStories(modelContext: modelContext)
    }
}

private struct PublishedStoryCard: View {
    let story: PublishedStorySummary
    let coverURL: URL?
    let isPrivate: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var coverSize: CGFloat = 64

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        let side = min(coverSize, 96)
        layout {
            PublishedStoryImage(url: coverURL, placeholderIcon: story.storyType?.icon ?? "book.closed")
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                Text(story.title)
                    .font(.headline)
                PublishedStoryBadges(language: story.language, level: story.levelLabel, type: story.storyType, isPrivate: isPrivate)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [story.title, story.languageName, "Level \(story.levelLabel)"]
        if let type = story.storyType { parts.append(type.displayName) }
        if isPrivate { parts.append("Private") }
        return parts.joined(separator: ", ")
    }
}
