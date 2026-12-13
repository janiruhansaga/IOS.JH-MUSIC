import SwiftUI

struct SleepTimerSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    private let presets = [5, 10, 15, 30, 45, 60]

    var body: some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()

                VStack(spacing: 18) {
                    if let badge = player.sleepTimerBadgeText {
                        HStack {
                            Image(systemName: "moon.zzz.fill")
                                .font(.title2)
                                .foregroundStyle(JHColors.accentSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sleep Timer Active")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(player.sleepTimerMode == .endOfTrack
                                     ? "Playback will pause after the current song finishes"
                                     : "Pausing in \(badge)")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            Spacer()
                            Button("Cancel", role: .destructive) {
                                player.cancelSleepTimer()
                                appState.showToast("Sleep timer cancelled")
                            }
                            .font(.caption.weight(.bold))
                        }
                        .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 14)
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(presets, id: \.self) { mins in
                            Button {
                                player.setSleepTimer(minutes: mins)
                                appState.showToast("Sleep timer set for \(mins) min")
                                dismiss()
                            } label: {
                                VStack(spacing: 4) {
                                    Text("\(mins)")
                                        .font(.title2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                    Text("minutes")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        player.setSleepTimerEndOfTrack()
                        appState.showToast("Will pause at end of current track")
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "music.note.list")
                                .foregroundStyle(JHColors.accentSecondary)
                            Text("Stop at End of Current Track")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                            Spacer()
                            if player.sleepTimerMode == .endOfTrack {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(JHColors.accentSecondary)
                            }
                        }
                        .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 16)
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("Sleep Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
