import SwiftUI

struct MicSongFinderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var finder = SpeechFinderService()

    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.3
                )

                VStack(spacing: 20) {
                    Spacer(minLength: 10)

                    // Animated Reactive Microphone Orb
                    ZStack {
                        ForEach(0..<3, id: \.self) { ring in
                            Circle()
                                .stroke(JHColors.accentSecondary.opacity(finder.isListening ? 0.35 : 0.1), lineWidth: 2)
                                .frame(
                                    width: CGFloat(120 + ring * 30) + CGFloat(finder.micLevel * 38),
                                    height: CGFloat(120 + ring * 30) + CGFloat(finder.micLevel * 38)
                                )
                                .animation(.easeOut(duration: 0.12), value: finder.micLevel)
                        }

                        Button {
                            if finder.isListening {
                                finder.stopListening(triggerSearch: true)
                            } else {
                                finder.startListening()
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(JHColors.accentGradient)
                                    .frame(width: 96, height: 96)
                                    .shadow(color: JHColors.accent.opacity(0.6), radius: 22)

                                Image(systemName: finder.isListening ? "stop.fill" : "mic.fill")
                                    .font(.system(size: 36, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .accessibilityLabel(finder.isListening ? "Stop listening" : "Start listening for song or lyrics")
                    }
                    .frame(height: 190)

                    VStack(spacing: 6) {
                        Text(finder.isListening ? "Listening... Speak lyrics or song title" : "Tap the mic & speak a song or lyric")
                            .font(.headline)
                            .foregroundStyle(.white)

                        if !finder.transcript.isEmpty {
                            Text("\"\(finder.transcript)\"")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(JHColors.accentSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }

                        if let err = finder.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }
                    }

                    if finder.isSearchingMatches {
                        ProgressView("Finding matching songs...")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.8))
                    } else if !finder.matchedTracks.isEmpty {
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(finder.matchedTracks.prefix(12)) { track in
                                    TrackRowView(track: track) {
                                        player.play(track: track, in: finder.matchedTracks)
                                        dismiss()
                                    }
                                }
                            }
                            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
                            .padding(.horizontal, 16)
                        }
                    } else {
                        Spacer()
                    }
                }
                .padding(.bottom, 16)
            }
            .navigationTitle("Mic Song Finder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        finder.stopListening(triggerSearch: false)
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            finder.stopListening(triggerSearch: false)
        }
    }
}
