import SwiftUI

struct QueueSheetView: View {
    @Environment(\.dismiss) private var dismiss
    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()

                List {
                    // Autoplay Radio Toggle
                    Section {
                        Toggle(isOn: Binding(
                            get: { player.autoplayEnabled },
                            set: { player.autoplayEnabled = $0 }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Endless Autoplay")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text("Automatically queue similar tracks when the queue ends")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .tint(JHColors.accent)
                        .listRowBackground(JHColors.standardCard)
                    }

                    // Up Next Queue
                    Section {
                        ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, track in
                            let isCurrent = index == player.currentIndex
                            Button {
                                player.playQueue(player.queue, startIndex: index)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkImageView(url: track.artworkURL, trackId: track.id, cornerRadius: 8)
                                        .frame(width: 44, height: 44)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(isCurrent ? JHColors.accentSecondary : .white)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.65))
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    if isCurrent {
                                        Image(systemName: "waveform")
                                            .foregroundStyle(JHColors.accentSecondary)
                                    }
                                }
                            }
                            .listRowBackground(isCurrent ? JHColors.accent.opacity(0.18) : JHColors.standardCard)
                        }
                        .onMove { source, destination in
                            player.moveQueueItem(from: source, to: destination)
                        }
                        .onDelete { offsets in
                            player.removeQueueItem(at: offsets)
                        }
                    } header: {
                        HStack {
                            Text("Up Next (\(player.queue.count))")
                            Spacer()
                            if player.queue.count > 1 {
                                Button("Clear") {
                                    player.clearUpNext()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(JHColors.accentWarm)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(.active))
            }
            .navigationTitle("Playing Queue")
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
