import SwiftUI

/// Game settings for Word Order and Scene Ordering.
struct OrderingConfigView: View {
    let gameType: GameConfiguration.GameType
    let deck: DeckMetadata
    @Environment(DataManager.self) private var dataManager
    @Binding var customConfig: GameConfiguration

    let onNext: () -> Void
    let onBack: () -> Void
    let onSkipToSummary: () -> Void

    private var profile: StoryGameProfile? { dataManager.storyGameProfile(for: deck) }

    private var tint: Color { gameType == .wordOrder ? .mint : .brown }

    var body: some View {
        VStack(spacing: 24) {
            Form {
                if gameType == .wordOrder {
                    wordOrderSections
                } else {
                    sceneOrderSections
                }

                Section(header: Text("About")) {
                    Text(gameType == .wordOrder
                         ? "Tap the shuffled words to rebuild each sentence. You can check twice before the answer is shown."
                         : "Put the scenes of a chapter back in story order. You can check twice before the answer is shown.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .scrollContentBackground(.hidden)

            Spacer()

            VStack(spacing: 12) {
                Button(action: onNext) {
                    HStack {
                        Text("Next")
                        Image(systemName: "chevron.right")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(tint)
                    .cornerRadius(12)
                }

                Button(action: onSkipToSummary) {
                    Label("Use Defaults", systemImage: "play.fill")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
        }
        .background(Color(UIColor.systemGroupedBackground))
    }

    // MARK: - Word Order

    @ViewBuilder
    private var wordOrderSections: some View {
        // Recordings exist only for some stories, so the audio choices appear only when the deck has them.
        if profile?.hasSentenceAudio ?? true {
            Section(header: Text("Audio")) {
                Picker("Sentence Audio", selection: $customConfig.wordOrderAudio) {
                    ForEach(GameConfiguration.OrderingAudioMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(customConfig.wordOrderAudio.description)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if customConfig.wordOrderAudio != .off {
                    Toggle("Play After Answer", isOn: $customConfig.wordOrderReplayAfterAnswer)
                }
            }
        } else {
            Section(header: Text("Audio")) {
                Text("This story has no recordings for these sentences, so the game is silent.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }

        Section(header: Text("Translation Hint")) {
            Picker("Translation", selection: $customConfig.wordOrderTranslation) {
                ForEach(ElementVisibility.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)

            Text(translationDescription)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var translationDescription: String {
        switch customConfig.wordOrderTranslation {
        case .visible: return "The native language sentence is shown above the words."
        case .hint: return "The translation is blurred until you tap it."
        case .hidden: return "No translation. Rebuild the sentence from the words and the audio."
        }
    }

    // MARK: - Scene Ordering

    @ViewBuilder
    private var sceneOrderSections: some View {
        Section(header: Text("Scene Display")) {
            Toggle("Show Pictures", isOn: $customConfig.sceneOrderShowPictures)
            Toggle("Show First Line", isOn: $customConfig.sceneOrderShowFirstLine)

            Text("Hide them for a harder challenge: the titles alone then have to tell you the plot.")
                .font(.caption)
                .foregroundColor(.secondary)
        }

        if profile?.hasSceneAudio ?? true {
            Section(header: Text("Audio")) {
                Toggle("Speaker Button on Each Scene", isOn: $customConfig.sceneOrderAudioButtons)

                Text("Tap a scene's speaker to hear its first line.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}
