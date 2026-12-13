import SwiftUI

struct MiniPlayerBar: View {
    var isCompactInline: Bool = false

    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return min(1, max(0, player.currentTime / player.duration))
    }

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: isCompactInline ? 10 : 12) {
                    ArtworkImageView(
                        url: track.artworkURL,
                        trackId: track.id,
                        cornerRadius: isCompactInline ? 9 : 10
                    )
                    .frame(width: isCompactInline ? 40 : 46, height: isCompactInline ? 40 : 46)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(track.title)
                                .font((isCompactInline ? Font.caption : Font.subheadline).weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if player.isPlaying {
                                LiveMiniBeatBars(bands: Array(player.spectrumBands.prefix(4)))
                            }
                        }

                        Text(player.isLoading ? "Buffering..." : track.artist)
                            .font(.caption2)
                            .foregroundStyle(player.isLoading ? JHColors.accentSecondary : .white.opacity(0.7))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        Button {
                            Haptics.light()
                            player.togglePlayPause()
                        } label: {
                            Group {
                                if player.isLoading {
                                    ProgressView()
                                        .tint(.white)
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: isCompactInline ? 17 : 20, weight: .bold))
                                        .foregroundStyle(.white)
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .frame(width: isCompactInline ? 34 : 38, height: isCompactInline ? 34 : 38)
                        }
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                        Button {
                            Haptics.light()
                            player.nextTrack(userInitiated: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: isCompactInline ? 15 : 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: isCompactInline ? 32 : 36, height: isCompactInline ? 34 : 38)
                        }
                        .accessibilityLabel("Next track")
                    }
                }
                .padding(.horizontal, isCompactInline ? 10 : 12)
                .padding(.top, isCompactInline ? 7 : 9)
                .padding(.bottom, isCompactInline ? 6 : 8)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.14))
                            .frame(height: 2.5)
                        Capsule()
                            .fill(JHColors.accentGradient)
                            .frame(width: max(0, geo.size.width * progress), height: 2.5)
                            .animation(.linear(duration: 0.2), value: progress)
                    }
                }
                .frame(height: 2.5)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
            .jhSurface(cornerRadius: isCompactInline ? 24 : 20, style: appState.uiThemeStyle)
            .padding(.horizontal, isCompactInline ? 0 : 12)
            .contentShape(RoundedRectangle(cornerRadius: isCompactInline ? 24 : 20, style: .continuous))
            .onTapGesture {
                Haptics.medium()
                appState.isNowPlayingPresented = true
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Now playing: \(track.title) by \(track.artist). Tap to expand player.")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct LiveMiniBeatBars: View {
    let bands: [Float]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<min(4, bands.count), id: \.self) { i in
                Capsule()
                    .fill(JHColors.accentSecondary)
                    .frame(width: 2.5, height: max(3, CGFloat(bands[i]) * 12))
                    .animation(.easeOut(duration: 0.1), value: bands[i])
            }
        }
        .frame(height: 12, alignment: .bottom)
    }
}
