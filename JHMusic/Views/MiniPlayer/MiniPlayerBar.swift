import SwiftUI

struct MiniPlayerBar: View {
    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return min(1, max(0, player.currentTime / player.duration))
    }

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkImageView(
                        url: track.artworkURL,
                        trackId: track.id,
                        cornerRadius: 10
                    )
                    .frame(width: 46, height: 46)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        HStack(spacing: 5) {
                            if player.isLoading {
                                Text("Buffering...")
                                    .font(.caption)
                                    .foregroundStyle(JHColors.accentSecondary)
                            } else {
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer(minLength: 6)

                    HStack(spacing: 4) {
                        Button {
                            Haptics.light()
                            player.togglePlayPause()
                        } label: {
                            Group {
                                if player.isLoading {
                                    ProgressView()
                                        .tint(.white)
                                        .scaleEffect(0.85)
                                } else {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(.white)
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .frame(width: 40, height: 40)
                        }
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                        Button {
                            Haptics.light()
                            player.nextTrack(userInitiated: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: 38, height: 40)
                        }
                        .accessibilityLabel("Next track")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, 8)

                // Live progress indicator bar along the bottom edge
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.14))
                            .frame(height: 2.5)
                        Capsule()
                            .fill(JHColors.accentGradient)
                            .frame(width: max(0, geo.size.width * progress), height: 2.5)
                            .animation(.linear(duration: 0.25), value: progress)
                    }
                }
                .frame(height: 2.5)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            }
            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle)
            .padding(.horizontal, 12)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
