import SwiftUI

struct WordLookupSheet: View {
    let word: String
    let languageLabel: String
    let translation: String?
    let partOfSpeech: String?
    var details: WordTranslationResult? = nil
    let isLoading: Bool
    let seekTime: Double?
    let onSeek: (Double) -> Void
    var onSelectPhrase: (() -> Void)? = nil
    var onMarkForStudy: (() -> Void)? = nil
    var isMarkedForStudy: Bool = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        // Word or phrase + language badge
                        Text(word)
                            .font(.system(size: 20, weight: .semibold, design: .serif))
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)

                        Text(languageLabel)
                            .font(.caption.bold())
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())

                        // Part of speech
                        if let pos = partOfSpeech, !pos.isEmpty {
                            Text(pos)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .italic()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)

                    Divider()
                        .padding(.vertical, 16)

                    // Translation
                    Group {
                        if isLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Translating...")
                                    .foregroundColor(.secondary)
                            }
                        } else if let t = translation, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(t)
                                    .font(.system(size: 22, weight: .regular))
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)

                                lookupDetailsView
                            }
                        } else {
                            Text("Translation unavailable.")
                                .font(.body)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 16)
                }

                if let onMarkForStudy {
                    SaveForStudyControl(
                        isSaved: isMarkedForStudy,
                        style: .prominentButton,
                        action: onMarkForStudy
                    )
                    .disabled(isLoading)
                    .padding(.horizontal)
                    .padding(.bottom, onSelectPhrase == nil && seekTime == nil ? 20 : 8)
                }

                if let onSelectPhrase {
                    Button {
                        onSelectPhrase()
                        dismiss()
                    } label: {
                        Label("Select phrase", systemImage: "text.cursor")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.secondary.opacity(0.12))
                            .foregroundColor(.primary)
                            .cornerRadius(12)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, seekTime == nil ? 20 : 8)
                    .disabled(isLoading)
                }

                // Seek button
                if let time = seekTime {
                    Button {
                        onSeek(time)
                        dismiss()
                    } label: {
                        Label("Jump to this word in audio", systemImage: "arrow.right.circle")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue.opacity(0.1))
                            .foregroundColor(.blue)
                            .cornerRadius(12)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle("Word Lookup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var lookupDetailsView: some View {
        if let details {
            let rows = lookupDetailRows(details)
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows, id: \.label) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(row.value)
                                .font(.subheadline)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func lookupDetailRows(_ details: WordTranslationResult) -> [(label: String, value: String)] {
        [
            ("Lemma", details.lemma),
            ("Level", details.level),
            ("Verb tense", details.verbTense),
            ("Grammar", details.grammarNotes),
            ("Usage", details.usageNote),
            ("Example", details.exampleTarget),
            ("Example translation", details.exampleEnglish)
        ].compactMap { label, value in
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : (label, trimmed)
        }
    }
}
