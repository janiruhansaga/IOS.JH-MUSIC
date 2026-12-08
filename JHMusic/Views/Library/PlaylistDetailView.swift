import SwiftUI
import SwiftData

struct PlaylistDetailView: View {
    @Bindable var playlist: PlaylistEntity
    @Environment(\.modelContext) private var modelContext

    @State private var showEditAlert = false
    @State private var draftName = ""
    @State private var draftDetails = ""

    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    private var sortedEntries: [PlaylistTrackEntry] {
        playlist.entries.sorted { $0.orderIndex < $1.orderIndex }
    }

    var body: some View {
        ZStack {
            DynamicArtworkBackdrop(
                artworkURL: sortedEntries.first?.toTrack().artworkURL,
                trackId: sortedEntries.first?.trackId,
                style: appState.uiThemeStyle,
                intensity: 0.35
            )

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                    ArtworkImageView(
                        url: sortedEntries.first?.toTrack().highResArtworkURL,
                        trackId: sortedEntries.first?.trackId,
                        cornerRadius: 22
                    )
                    .frame(width: 180, height: 180)
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 10)

                    VStack(spacing: 4) {
                        Text(playlist.name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        if !playlist.details.isEmpty {
                            Text(playlist.details)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                                .multilineTextAlignment(.center)
                        }

                        Text("\(sortedEntries.count) \(sortedEntries.count == 1 ? "song" : "songs")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(JHColors.accentSecondary)
                    }

                    let tracks = sortedEntries.map { $0.toTrack() }
                    if !tracks.isEmpty {
                        HStack(spacing: 12) {
                            Button {
                                player.playQueue(tracks, startIndex: 0)
                            } label: {
                                Label("Play All", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .background(JHColors.accentGradient, in: Capsule())
                            }

                            Button {
                                player.playQueue(tracks, shuffled: true)
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .jhSurface(cornerRadius: 23, style: appState.uiThemeStyle)
                            }
                        }

                        VStack(spacing: 6) {
                            ForEach(sortedEntries) { entry in
                                let track = entry.toTrack()
                                HStack(spacing: 6) {
                                    TrackRowView(track: track) {
                                        player.play(track: track, in: tracks)
                                    }
                                    Button(role: .destructive) {
                                        LibraryRepository.removeEntry(entry, from: playlist, in: modelContext)
                                        appState.showToast("Removed from playlist")
                                    } label: {
                                        Image(systemName: "minus.circle")
                                            .foregroundStyle(.red.opacity(0.85))
                                            .frame(width: 30, height: 30)
                                    }
                                    .accessibilityLabel("Remove \(track.title) from playlist")
                                }
                            }
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
                    } else {
                        Text("This playlist is empty. Add songs from Home, Search, or Now Playing.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 24)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, player.currentTrack == nil ? 96 : 168)
            }
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    draftName = playlist.name
                    draftDetails = playlist.details
                    showEditAlert = true
                } label: {
                    Image(systemName: "pencil")
                }
            }
        }
        .alert("Edit Playlist", isPresented: $showEditAlert) {
            TextField("Name", text: $draftName)
            TextField("Description", text: $draftDetails)
            Button("Save") {
                let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    playlist.name = trimmed
                }
                playlist.details = draftDetails.trimmingCharacters(in: .whitespacesAndNewlines)
                playlist.updatedAt = Date()
                try? modelContext.save()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
