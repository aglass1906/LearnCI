import SwiftUI
import SwiftData

/// Shows how many cards are due and starts a review session of them with the existing flashcard session.
/// When nothing is due it says when the next card is.
struct ReviewDueView: View {
    let scope: ReviewScope

    @Environment(\.modelContext) private var modelContext
    @Environment(AuthManager.self) private var authManager
    @Environment(DataManager.self) private var dataManager
    @Environment(PublishedStoryLibrary.self) private var library
    @Environment(ReviewScheduleManager.self) private var reviewScheduleManager
    @Query private var reviewSchedules: [ReviewSchedule]
    @Query private var savedWords: [SavedStudyWord]
    @Query private var studiedDecks: [StudiedStoryDeck]
    @Query private var storySummaries: [PublishedStorySummary]
    @Query private var profiles: [UserProfile]

    @State private var reviewDeck: DeckMetadata?
    @State private var isPreparing = false
    @State private var prepareTask: Task<Void, Never>?
    @State private var message: String?

    private var userID: String? { authManager.currentUser }

    private var languageCode: String? {
        profiles.first { $0.userID == userID }?.currentLanguage.code
    }

    private var summary: ReviewDueSummary {
        guard let userID else { return ReviewDueSummary(dueCount: 0, nextDueAt: nil) }
        return reviewScheduleManager.summary(
            scope: scope,
            userID: userID,
            languageCode: languageCode,
            schedules: reviewSchedules,
            savedWords: savedWords,
            studiedDecks: studiedDecks,
            availableStoryIDs: Set(storySummaries.map { $0.id.uuidString.lowercased() })
        )
    }

    var body: some View {
        let summary = summary
        VStack(spacing: 20) {
            Image(systemName: summary.dueCount > 0 ? "clock.badge.exclamationmark.fill" : "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(summary.dueCount > 0 ? Color.orange : Color.green)
                .accessibilityHidden(true)

            Text(ReviewDueText.headline(for: summary))
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)

            if let detail = ReviewDueText.detail(for: summary, now: reviewScheduleManager.scheduler.now()) {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if summary.dueCount > 0 {
                Button {
                    start()
                } label: {
                    Label("Start Review", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isPreparing)
            }

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: 520, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .navigationTitle("Review Due")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { prepareTask?.cancel() }
        .overlay {
            if isPreparing {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing review…").font(.headline)
                    Button("Cancel") {
                        prepareTask?.cancel()
                        isPreparing = false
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

    private func start() {
        guard let userID else { return }
        isPreparing = true
        message = nil
        let builder = ReviewDeckBuilder(
            library: library,
            userID: userID,
            context: modelContext,
            now: reviewScheduleManager.scheduler.now()
        )
        let scope = scope
        let languageCode = languageCode
        prepareTask = Task {
            let outcome = await builder.dueDeck(scope: scope, languageCode: languageCode)
            guard !Task.isCancelled else { return }
            isPreparing = false
            switch outcome {
            case .deck(let deck):
                dataManager.registerVirtualDeck(deck)
                reviewDeck = ReviewDeckBuilder.metadata(for: deck)
            case .nothingDue:
                message = "These cards could not be opened right now. Check your connection and try again."
            }
        }
    }
}

/// Wording shared by the review screen and the Dashboard card.
enum ReviewDueText {
    static func headline(for summary: ReviewDueSummary) -> String {
        switch summary.dueCount {
        case 0: return "Nothing due"
        case 1: return "1 card due"
        default: return "\(summary.dueCount) cards due"
        }
    }

    /// When the next card is due, or nil when no card is scheduled.
    static func detail(for summary: ReviewDueSummary, now: Date) -> String? {
        guard summary.dueCount == 0 else { return "Oldest first" }
        guard let next = summary.nextDueAt else { return "Cards you study come back here when they are due." }
        return "Next review \(relative(next, now: now))"
    }

    static func relative(_ date: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

/// The Dashboard entry to the review.
struct ReviewDueDashboardCard: View {
    @Environment(AuthManager.self) private var authManager
    @Environment(ReviewScheduleManager.self) private var reviewScheduleManager
    @Query private var reviewSchedules: [ReviewSchedule]
    @Query private var savedWords: [SavedStudyWord]
    @Query private var studiedDecks: [StudiedStoryDeck]
    @Query private var storySummaries: [PublishedStorySummary]
    @Query private var profiles: [UserProfile]

    private var summary: ReviewDueSummary? {
        guard let userID = authManager.currentUser else { return nil }
        let owned = reviewSchedules.contains { $0.userID == userID }
            || savedWords.contains { $0.userID == userID }
            || studiedDecks.contains { $0.userID == userID }
        guard owned else { return nil }
        return reviewScheduleManager.summary(
            scope: .all,
            userID: userID,
            languageCode: profiles.first { $0.userID == userID }?.currentLanguage.code,
            schedules: reviewSchedules,
            savedWords: savedWords,
            studiedDecks: studiedDecks,
            availableStoryIDs: Set(storySummaries.map { $0.id.uuidString.lowercased() })
        )
    }

    var body: some View {
        if let summary {
            let now = reviewScheduleManager.scheduler.now()
            LayoutCardView(
                title: "Due for Review",
                subTitle: ReviewDueText.headline(for: summary),
                accentColor: summary.dueCount > 0 ? .orange : .green,
                icon: "clock.arrow.circlepath",
                destination: ReviewDueView(scope: .all),
                appliesHorizontalPadding: false
            ) {
                Text(ReviewDueText.detail(for: summary, now: now) ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
