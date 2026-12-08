import SwiftUI
import SwiftData

struct AddToPlaylistSheet: View {
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PlaylistEntity.updatedAt, order: .reverse)
    private var playlists: [PlaylistEntity]

    @State private var newName = ""
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()

                List {
                    Section("Create New Playlist") {
                        HStack {
                            TextField("Playlist name...", text: $newName)
                                .foregroundStyle(.white)
                            Button("Create & Add") {
                                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty else { return }
                                LibraryRepository.createPlaylist(
                                    name: trimmed,
                                    initialTracks: [track],
                                    in: modelContext
                                )
                                appState.showToast("Added to \"\(trimmed)\"")
                                dismiss()
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(JHColors.accentSecondary)
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .listRowBackground(JHColors.standardCard)
                    }

                    Section("Your Playlists") {
                        if playlists.isEmpty {
                            Text("No playlists yet. Create one above!")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                                .listRowBackground(JHColors.standardCard)
                        } else {
                            ForEach(playlists) { playlist in
                                Button {
                                    LibraryRepository.addTrack(track, to: playlist, in: modelContext)
                                    appState.showToast("Added to \"\(playlist.name)\"")
                                    dismiss()
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(playlist.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                            Text("\(playlist.entries.count) songs")
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.6))
                                        }
                                        Spacer()
                                        Image(systemName: "plus.circle.fill")
                                            .foregroundStyle(JHColors.accentSecondary)
                                    }
                                }
                                .listRowBackground(JHColors.standardCard)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
