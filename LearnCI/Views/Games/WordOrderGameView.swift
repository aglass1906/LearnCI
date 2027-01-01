import SwiftUI

/// Word Order: tap shuffled words to rebuild a sentence of the story.
struct WordOrderGameView: View {
    let deck: CardDeck
    let sessionCards: [LearningCard]
    let currentCardIndex: Int
    let learnedCount: Int
    let sessionCardGoal: Int
    let sessionConfig: GameConfiguration

    let onLearned: () -> Void
    let onFinish: () -> Void
    var onGrade: ((SmartSessionManager.Grade) -> Void)?

    @Environment(AudioManager.self) private var audioManager
    @State private var model = WordOrderGameViewModel()
    @State private var translationRevealed = false

    private var currentCard: LearningCard? {
        sessionCards.indices.contains(currentCardIndex) ? sessionCards[currentCardIndex] : nil
    }

    private var currentCardId: String { currentCard?.id ?? "" }

    /// The count of correct rounds, including this one once it has been checked correctly.
    private var shownScore: Int { learnedCount + (model.isCorrect ? 1 : 0) }

    var body: some View {
        VStack(spacing: 16) {
            header

            ScrollView {
                VStack(spacing: 20) {
                    audioButton
                    translationHint

                    answerArea
                    bankArea
                    feedback
                }
                .padding(.horizontal)
            }

            actionButton
                .padding(.horizontal)
                .padding(.bottom)
        }
        .onAppear(perform: loadRound)
        .onDisappear { audioManager.stopAudio() }
        .onChange(of: currentCardId) { _, _ in loadRound() }
    }

    // MARK: - Subviews

    private var audioEnabled: Bool { sessionConfig.wordOrderAudio != .off && currentCard?.audioSentenceFile != nil }

    /// Plays the recorded sentence. Shown only when the story has a recording for this sentence.
    @ViewBuilder
    private var audioButton: some View {
        if audioEnabled {
            Button(action: playSentence) {
                Image(systemName: "speaker.wave.3.fill")
                    .font(.title2)
                    .foregroundColor(.blue)
                    .frame(width: 56, height: 56)
                    .background(Color.blue.opacity(0.1))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Play sentence")
            .accessibilityHint("Plays the recording")
        }
    }

    @ViewBuilder
    private var translationHint: some View {
        if sessionConfig.wordOrderTranslation != .hidden, let translation = currentCard?.sentenceNative, !translation.isEmpty {
            let concealed = sessionConfig.wordOrderTranslation == .hint && !translationRevealed
            VStack(spacing: 4) {
                Text(concealed ? "Translation (tap to show)" : "Translation")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(translation)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .blur(radius: concealed ? 8 : 0)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(12)
            .contentShape(Rectangle())
            .onTapGesture { translationRevealed = true }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(concealed ? "Translation hint, hidden" : "Translation hint: \(translation)")
            .accessibilityHint(concealed ? "Double tap to show" : "")
            .accessibilityAddTraits(concealed ? .isButton : [])
        }
    }

    private var header: some View {
        HStack {
            Button(action: onFinish) {
                Image(systemName: "xmark")
                    .foregroundColor(.secondary)
                    .padding(8)
                    .background(Color.gray.opacity(0.1))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Stop game")

            Spacer()

            Text("Word Order")
                .font(.headline)
                .foregroundColor(.secondary)

            Spacer()

            Text("\(shownScore)/\(sessionCardGoal)")
                .font(.subheadline)
                .bold()
                .padding(6)
                .background(Color.blue.opacity(0.1))
                .cornerRadius(8)
                .accessibilityLabel("\(shownScore) of \(sessionCardGoal) correct")
        }
        .padding(.horizontal)
    }

    /// The sentence being built. Tapping a placed word takes it back.
    private var answerArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your sentence")
                .font(.caption)
                .foregroundColor(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(model.placed) { token in
                    Button {
                        GameFeedbackManager.shared.tap()
                        model.remove(token)
                    } label: {
                        tokenLabel(token.text, tint: placedTint)
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!model.isFinished)
                    .accessibilityLabel(token.text)
                    .accessibilityHint(model.isFinished ? "" : "Placed. Double tap to remove")
                }
                if model.placed.isEmpty {
                    Text("Tap the words below")
                        .foregroundColor(.secondary)
                        .padding(.vertical, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .frame(minHeight: 80, alignment: .topLeading)
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(placedTint.opacity(0.6), lineWidth: model.isFinished || model.isRetrying ? 2 : 0))
            .cornerRadius(12)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Your sentence")
        }
    }

    private var bankArea: some View {
        FlowLayout(spacing: 8) {
            ForEach(model.bank) { token in
                Button {
                    GameFeedbackManager.shared.tap()
                    model.place(token)
                } label: {
                    tokenLabel(token.text, tint: .blue)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(token.text)
                .accessibilityHint("Double tap to add to your sentence")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var feedback: some View {
        if model.isCorrect, let sentence = model.exercise?.sentence {
            VStack(spacing: 4) {
                Label("Correct!", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundColor(.green)
                Text(sentence)
                    .font(.title3)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
        } else if model.result == .revealed, let sentence = model.exercise?.sentence {
            VStack(spacing: 4) {
                Label("The correct order", systemImage: "xmark.circle.fill")
                    .font(.headline)
                    .foregroundColor(.red)
                Text(sentence)
                    .font(.title3)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
        } else if model.isRetrying {
            Label("Not quite. Rearrange the words and check again.", systemImage: "arrow.counterclockwise")
                .font(.subheadline)
                .foregroundColor(.orange)
                .multilineTextAlignment(.center)
        }
    }

    private var actionButton: some View {
        Group {
            if model.isFinished {
                Button(action: handleContinue) {
                    Text("Continue")
                        .font(.headline)
                        .foregroundColor(.white)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(Color.green)
                        .cornerRadius(15)
                }
            } else {
                Button(action: handleCheck) {
                    Text("Check")
                        .font(.headline)
                        .foregroundColor(.white)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(model.canCheck ? Color.blue : Color.gray)
                        .cornerRadius(15)
                }
                .disabled(!model.canCheck)
            }
        }
    }

    private var placedTint: Color {
        if model.isCorrect { return .green }
        if model.result == .revealed { return .red }
        if model.isRetrying { return .orange }
        return .primary
    }

    private func tokenLabel(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.title3)
            .foregroundColor(tint == .blue ? .blue : tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(UIColor.systemBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.4), lineWidth: 1))
            .cornerRadius(10)
    }

    // MARK: - Logic

    private func loadRound() {
        guard let exercise = currentCard?.wordOrder else { return }
        audioManager.stopAudio()
        translationRevealed = false
        model.load(exercise)
        guard sessionConfig.wordOrderAudio == .autoplay, let card = currentCard, card.audioSentenceFile != nil else { return }
        let expectedID = card.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard currentCardId == expectedID, !model.isFinished else { return }
            playSentence()
        }
    }

    private func handleCheck() {
        guard let result = model.check() else { return }
        switch result {
        case .correct:
            GameFeedbackManager.shared.correct()
            playAfterAnswer()
        case .retry:
            GameFeedbackManager.shared.incorrect()
        case .revealed:
            GameFeedbackManager.shared.incorrect()
            playAfterAnswer()
        }
    }

    private func handleContinue() {
        audioManager.stopAudio()
        if let onGrade {
            onGrade(model.isCorrect ? .good : .again)
        } else if model.isCorrect {
            onLearned()
        }
    }

    private func playAfterAnswer() {
        guard sessionConfig.wordOrderReplayAfterAnswer else { return }
        playSentence()
    }

    /// Plays the recorded sentence when the story has one. There is no spoken fallback.
    private func playSentence() {
        guard sessionConfig.wordOrderAudio != .off, let card = currentCard, let file = card.audioSentenceFile else { return }
        let item = AudioManager.AudioItem(
            filename: file, text: card.sentenceTarget, language: deck.language, voiceGender: sessionConfig.ttsVoiceGender
        )
        audioManager.playSequence(items: [item], folderName: deck.baseFolderName, useFallback: false, ttsRate: sessionConfig.ttsRate)
    }
}
