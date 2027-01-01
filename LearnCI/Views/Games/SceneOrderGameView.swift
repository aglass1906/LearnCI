import SwiftUI

/// Scene Ordering: put consecutive scenes of a chapter back in story order.
struct SceneOrderGameView: View {
    let deck: CardDeck
    let sessionCards: [LearningCard]
    let currentCardIndex: Int
    let learnedCount: Int
    let sessionCardGoal: Int
    let sessionConfig: GameConfiguration

    let onLearned: () -> Void
    let onFinish: () -> Void
    var onGrade: ((SmartSessionManager.Grade) -> Void)?

    @Environment(DataManager.self) private var dataManager
    @Environment(AudioManager.self) private var audioManager
    @State private var model = SceneOrderGameViewModel()

    private var currentCard: LearningCard? {
        sessionCards.indices.contains(currentCardIndex) ? sessionCards[currentCardIndex] : nil
    }

    private var currentCardId: String { currentCard?.id ?? "" }

    /// The count of correct rounds, including this one once it has been checked correctly.
    private var shownScore: Int { learnedCount + (model.isCorrect ? 1 : 0) }

    var body: some View {
        VStack(spacing: 12) {
            header

            VStack(spacing: 2) {
                Text(model.exercise?.chapterTitle ?? "")
                    .font(.title3)
                    .bold()
                    .multilineTextAlignment(.center)
                Text("Put the scenes in the order they happen.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal)

            sceneList

            feedback

            actionButton
                .padding(.horizontal)
                .padding(.bottom)
        }
        .onAppear(perform: loadRound)
        .onDisappear { audioManager.stopAudio() }
        .onChange(of: currentCardId) { _, _ in loadRound() }
    }

    // MARK: - Subviews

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

            Text("Scene Ordering")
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

    /// Dragging moves a scene; the move buttons and VoiceOver actions do the same without a drag.
    private var sceneList: some View {
        List {
            ForEach(Array(model.arranged.enumerated()), id: \.element.id) { index, scene in
                row(scene, position: index)
                    .listRowBackground(rowBackground(at: index))
            }
            .onMove { source, destination in
                model.move(from: source, to: destination)
            }
            .moveDisabled(model.isFinished)
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(model.isFinished ? .inactive : .active))
    }

    private func row(_ scene: PreparedSceneOrder.Scene, position: Int) -> some View {
        HStack(spacing: 12) {
            if model.isFinished {
                Text("\(position + 1)")
                    .font(.headline)
                    .frame(width: 28, height: 28)
                    .background(model.isCorrect ? Color.green.opacity(0.2) : Color.orange.opacity(0.2))
                    .clipShape(Circle())
                    .accessibilityHidden(true)
            }

            if sessionConfig.sceneOrderShowPictures {
                thumbnail(for: scene)
            }

            VStack(alignment: .leading, spacing: 2) {
                if !scene.title.isEmpty {
                    Text(scene.title)
                        .font(.headline)
                }
                if sessionConfig.sceneOrderShowFirstLine && !scene.firstLine.isEmpty {
                    Text(scene.firstLine)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(3)
                }
                if scene.title.isEmpty && (scene.firstLine.isEmpty || !sessionConfig.sceneOrderShowFirstLine) {
                    Text("Untitled scene")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if sessionConfig.sceneOrderAudioButtons, scene.audioFile != nil {
                Button { playFirstLine(of: scene) } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .frame(minWidth: 32, minHeight: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Play \(spokenName(scene))")
            }

            if !model.isFinished {
                VStack(spacing: 4) {
                    Button { model.move(scene, by: -1) } label: {
                        Image(systemName: "chevron.up")
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .disabled(position == 0)
                    .accessibilityLabel("Move \(spokenName(scene)) up")
                    Button { model.move(scene, by: 1) } label: {
                        Image(systemName: "chevron.down")
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .disabled(position == model.arranged.count - 1)
                    .accessibilityLabel("Move \(spokenName(scene)) down")
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Position \(position + 1) of \(model.arranged.count). \(spokenName(scene)). \(sessionConfig.sceneOrderShowFirstLine ? scene.firstLine : "")")
        .accessibilityAction(named: "Move up") { model.move(scene, by: -1) }
        .accessibilityAction(named: "Move down") { model.move(scene, by: 1) }
    }

    @ViewBuilder
    private func thumbnail(for scene: PreparedSceneOrder.Scene) -> some View {
        Group {
            if let file = scene.imageFile, let image = dataManager.loadImage(folderName: deck.baseFolderName, filename: file) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.gray.opacity(0.15)
                    Image(systemName: "photo")
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    private func rowBackground(at index: Int) -> Color {
        model.isCorrect ? Color.green.opacity(0.08) : Color.clear
    }

    private func spokenName(_ scene: PreparedSceneOrder.Scene) -> String {
        scene.title.isEmpty ? "Untitled scene" : scene.title
    }

    @ViewBuilder
    private var feedback: some View {
        if model.isCorrect {
            Label("Correct!", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundColor(.green)
        } else if model.result == .revealed {
            Label("This is the correct order", systemImage: "xmark.circle.fill")
                .font(.headline)
                .foregroundColor(.red)
        } else if model.isRetrying {
            Label("Not quite. Rearrange the scenes and check again.", systemImage: "arrow.counterclockwise")
                .font(.subheadline)
                .foregroundColor(.orange)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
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
                        .background(Color.blue)
                        .cornerRadius(15)
                }
            }
        }
    }

    // MARK: - Logic

    /// Plays the recording of the scene's first line; tapping another scene switches to it.
    private func playFirstLine(of scene: PreparedSceneOrder.Scene) {
        guard let file = scene.audioFile else { return }
        audioManager.stopAudio()
        let item = AudioManager.AudioItem(
            filename: file, text: scene.firstLine, language: deck.language, voiceGender: sessionConfig.ttsVoiceGender
        )
        audioManager.playSequence(items: [item], folderName: deck.baseFolderName, useFallback: false, ttsRate: sessionConfig.ttsRate)
    }

    private func loadRound() {
        audioManager.stopAudio()
        guard let exercise = currentCard?.sceneOrder else { return }
        model.load(exercise)
    }

    private func handleCheck() {
        guard let result = model.check() else { return }
        switch result {
        case .correct: GameFeedbackManager.shared.correct()
        case .retry, .revealed: GameFeedbackManager.shared.incorrect()
        }
    }

    private func handleContinue() {
        if let onGrade {
            onGrade(model.isCorrect ? .good : .again)
        } else if model.isCorrect {
            onLearned()
        }
    }
}
