import SwiftUI

struct AudioPlayerBar: View {
    @Binding var isPlaying: Bool
    @Binding var sliderValue: Double
    let duration: Double
    @Binding var playbackRate: Float
    @Binding var ambientVolume: Float
    let isAmbientPlaying: Bool
    var canSeek: Bool = true
    var canControlPlayback: Bool = true
    var playbackContextLabel: String? = nil
    var isBuffering: Bool = false
    var bufferingLabel: String = "Buffering…"
    var isMinimized: Bool = false
    var showsRateControl: Bool = true
    /// Seconds moved by the back/forward buttons; must match the host's skipForward/skipBackward.
    var skipInterval: Int = 10

    var onPlayPause: () -> Void
    var onSkipForward: () -> Void
    var onSkipBackward: () -> Void
    var onSeek: (Double) -> Void
    var onChangeRate: (Float) -> Void
    
    var onNextChapter: (() -> Void)? = nil
    var onPreviousChapter: (() -> Void)? = nil
    var onSkipPreviousChapter: (() -> Void)? = nil
    var onSkipNextChapter: (() -> Void)? = nil
    var onShowSpine: (() -> Void)? = nil
    var onExpand: (() -> Void)? = nil
    var onMinimize: (() -> Void)? = nil

    @State private var isScrubbing = false
    @State private var scrubberPreviewValue: Double = 0

    private var displayedSliderValue: Double {
        isScrubbing ? scrubberPreviewValue : sliderValue
    }

    var body: some View {
        Group {
            if isMinimized {
                minimizedBody
            } else {
                expandedBody
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var minimizedBody: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(Color.white.opacity(0.35))
                .frame(width: 28, height: 5)
                .accessibilityHidden(true)

            Text(formatTime(displayedSliderValue))
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(PlayerTheme.secondaryText)

            Spacer(minLength: 4)

            Button(action: onSkipBackward) {
                Image(systemName: "gobackward.\(skipInterval)")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: PlayerTheme.minTapTarget, height: PlayerTheme.minTapTarget)
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(!canControlPlayback)
            .opacity(canControlPlayback ? 1 : 0.4)
            .accessibilityLabel("Back \(skipInterval) seconds")

            Button(action: onPlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(canControlPlayback ? PlayerTheme.accent : Color.white.opacity(0.18))
                    .clipShape(Circle())
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(!canControlPlayback)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")

            Button(action: onSkipForward) {
                Image(systemName: "goforward.\(skipInterval)")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: PlayerTheme.minTapTarget, height: PlayerTheme.minTapTarget)
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(!canControlPlayback)
            .opacity(canControlPlayback ? 1 : 0.4)
            .accessibilityLabel("Forward \(skipInterval) seconds")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                colors: [PlayerTheme.backgroundTop, PlayerTheme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .cornerRadius(24, corners: [.topLeft, .topRight])
            .ignoresSafeArea(edges: .bottom)
        )
        .shadow(radius: 8, y: -4)
        .contentShape(Rectangle())
        .onTapGesture { onExpand?() }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onEnded { value in
                    if value.translation.height < -12 {
                        onExpand?()
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Minimized audio player")
        .accessibilityHint("Swipe up or tap to show playback controls")
    }

    private var expandedBody: some View {
        VStack(spacing: 14) {
            if let onMinimize {
                HStack {
                    Spacer()
                    Button(action: onMinimize) {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(PlayerTheme.secondaryText)
                            .frame(width: 34, height: 28)
                            .background(Color.white.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Minimize player")
                }
                .padding(.horizontal, 20)
            }

            if isBuffering {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                    Text(bufferingLabel)
                        .font(.caption)
                        .foregroundStyle(PlayerTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
            }

            if let playbackContextLabel {
                Text(playbackContextLabel)
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .foregroundStyle(PlayerTheme.primaryText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal)
            }

            // Ambient volume row — only visible while ambient audio is active
            if isAmbientPlaying {
                HStack(spacing: 8) {
                    Image(systemName: "music.note")
                        .font(.caption2)
                        .foregroundStyle(PlayerTheme.secondaryText)
                        .frame(width: 16)
                    Slider(value: $ambientVolume, in: 0...1)
                        .tint(.white.opacity(0.7))
                    Image(systemName: "music.note.list")
                        .font(.caption2)
                        .foregroundStyle(PlayerTheme.secondaryText)
                        .frame(width: 16)
                }
                .padding(.horizontal)
            }

            PlayerScrubber(
                position: min(max(0, sliderValue), duration),
                duration: duration,
                isEnabled: canSeek,
                accessibilityStep: TimeInterval(skipInterval),
                onSeek: { newValue in
                    let clamped = min(max(0, newValue), duration)
                    sliderValue = clamped
                    onSeek(clamped)
                }
            )
            .padding(.horizontal, 24)

            if onSkipPreviousChapter != nil || onSkipNextChapter != nil {
                HStack(spacing: 12) {
                    Button {
                        onSkipPreviousChapter?()
                    } label: {
                        Image(systemName: "chevron.left.2")
                            .font(.caption.weight(.semibold))
                    }
                    .disabled(onSkipPreviousChapter == nil)
                    .opacity(onSkipPreviousChapter == nil ? 0.35 : 1)

                    Spacer()

                    Text("Chapter")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PlayerTheme.secondaryText)

                    Spacer()

                    Button {
                        onSkipNextChapter?()
                    } label: {
                        Image(systemName: "chevron.right.2")
                            .font(.caption.weight(.semibold))
                    }
                    .disabled(onSkipNextChapter == nil)
                    .opacity(onSkipNextChapter == nil ? 0.35 : 1)
                }
                .foregroundStyle(PlayerTheme.iconTint)
                .padding(.horizontal, 28)
            }

            PlayerTransportControls(
                isPlaying: isPlaying,
                isBuffering: false,
                canGoPrevious: onPreviousChapter != nil,
                canGoNext: onNextChapter != nil,
                canPlayPause: canControlPlayback,
                skipInterval: skipInterval,
                onPrevious: { onPreviousChapter?() },
                onSkipBackward: onSkipBackward,
                onPlayPause: onPlayPause,
                onSkipForward: onSkipForward,
                onNext: { onNextChapter?() }
            )
            .padding(.horizontal, 12)

            PlayerSecondaryRow(
                rate: Binding(
                    get: { playbackRate },
                    set: { onChangeRate($0) }
                ),
                showsSpeed: showsRateControl,
                onChapters: onShowSpine
            )
            .padding(.horizontal, 12)
        }
        .padding(.top, onMinimize == nil ? 20 : 10)
        .padding(.bottom, 16)
        .environment(\.colorScheme, .dark)
        .background(
            LinearGradient(
                colors: [PlayerTheme.backgroundTop, PlayerTheme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .cornerRadius(24, corners: [.topLeft, .topRight])
            .ignoresSafeArea(edges: .bottom)
        )
        .shadow(radius: 10, y: -5)
    }
    
    private func formatTime(_ time: Double) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

extension View {
    func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
        clipShape(RoundedCorner(radius: radius, corners: corners))
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners
    
    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(roundedRect: rect, byRoundingCorners: corners, cornerRadii: CGSize(width: radius, height: radius))
        return Path(path.cgPath)
    }
}
