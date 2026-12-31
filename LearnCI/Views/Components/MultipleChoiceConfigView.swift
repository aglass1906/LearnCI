import SwiftUI

struct MultipleChoiceConfigView: View {
    let deck: DeckMetadata
    @Environment(DataManager.self) private var dataManager
    @Binding var customConfig: GameConfiguration

    let onNext: () -> Void
    let onBack: () -> Void
    let onSkipToSummary: () -> Void

    private var profile: StoryGameProfile? { dataManager.storyGameProfile(for: deck) }

    var body: some View {
        VStack(spacing: 24) {
            Form {
                Section(header: Text("Stimulus")) {
                    Picker("Stimulus", selection: $customConfig.multipleChoiceStimulusMode) {
                        ForEach(profile?.multipleChoiceStimulusModes ?? GameConfiguration.MultipleChoiceStimulusMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(customConfig.multipleChoiceStimulusMode.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .animation(.easeInOut, value: customConfig.multipleChoiceStimulusMode)
                }

                Section(header: Text("Answer Options")) {
                    Picker("Number of Options", selection: $customConfig.multipleChoiceOptionCount) {
                        ForEach(profile?.multipleChoiceOptionCounts ?? [2, 3, 4], id: \.self) { count in
                            Text("\(count) Options").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("Fewer options makes the challenge easier — good for beginners.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section(header: Text("After Correct Answer")) {
                    Toggle("Show Translation", isOn: $customConfig.multipleChoiceShowTranslation)

                    if customConfig.multipleChoiceShowTranslation {
                        Text("The native language sentence meaning will appear after you pick the right answer, then the game advances automatically.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("About")) {
                    Text("Hear a sentence in the target language and choose the correct translation from the options shown.")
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
                    .background(Color.green)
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
}
