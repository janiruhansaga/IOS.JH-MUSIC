import SwiftUI
import SwiftData

struct TrackRowView: View {
    let track: Track
    var showPublishBadge: Bool = false
    var subtitleOverride: String? = nil
    var onTap: () -> Void

    @Environment(\.modelContext) private var modelContext
    private let player = AudioPlayerEngine.shared
    private let downloads = DownloadManager.shared
    private let appState = AppState.shared

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    private var isDownloaded: Bool {
        downloads.isDownloaded(track.id)
    }

    var body: some View {
        Button {
            Haptics.light()
            onTap()
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    ArtworkImageView(
                        url: track.artworkURL,
                        trackId: track.id,
                        cornerRadius: 10
                    )
                    .frame(width: 54, height: 54)

                    if isCurrent {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 54, height: 54)
                        Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                    }
                }
                .frame(width: 54, height: 54)
                .clipped()

                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? JHColors.accentSecondary : .white)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if isDownloaded || track.isLocal {
                            Image(systemName: track.isLocal ? "folder.fill" : "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }

                        Text(subtitleOverride ?? track.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)

                        if showPublishBadge, let published = track.publishedText, !published.isEmpty {
                            Text("•")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.4))
                            Text(published)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(JHColors.accentSecondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                if let progress = downloads.activeProgress[track.id] {
                    ProgressView(value: progress)
                        .progressViewStyle(.circular)
                        .tint(JHColors.accentSecondary)
                        .scaleEffect(0.78)
                } else if !track.formattedDuration.isEmpty {
                    Text(track.formattedDuration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.48))
                }

                Menu {
                    trackMenuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More actions for \(track.title)")
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            trackMenuItems
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(track.title) by \(track.artist)")
        .accessibilityHint("Double tap to play")
    }

    @ViewBuilder
    private var trackMenuItems: some View {
        Button {
            player.playNext(track)
            appState.showToast("Playing next: \(track.title)")
        } label: {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }

        Button {
            player.addToQueue(track)
            appState.showToast("Added to Queue")
        } label: {
            Label("Add to Queue", systemImage: "text.append")
        }

        let isFav = LibraryRepository.isFavorite(trackId: track.id, in: modelContext)
        Button {
            let nowFav = LibraryRepository.toggleFavorite(track: track, in: modelContext)
            appState.showToast(nowFav ? "Saved to Favorites" : "Removed from Favorites")
        } label: {
            Label(isFav ? "Remove Favorite" : "Add to Favorites", systemImage: isFav ? "heart.slash" : "heart")
        }

        Button {
            appState.trackToAddToPlaylist = track
        } label: {
            Label("Add to Playlist", systemImage: "plus.square.on.square")
        }

        if !track.isLocal {
            if isDownloaded {
                Label("Downloaded Offline", systemImage: "checkmark.circle.fill")
            } else if downloads.isDownloading(track.id) {
                Button(role: .destructive) {
                    downloads.cancelDownload(trackId: track.id)
                } label: {
                    Label("Cancel Download", systemImage: "xmark.circle")
                }
            } else {
                Button {
                    downloads.download(track: track, modelContext: modelContext)
                    appState.showToast("Downloading for offline playback...")
                } label: {
                    Label("Download Offline", systemImage: "arrow.down.circle")
                }
            }
        }

        if let shareURL = track.shareURL {
            ShareLink(item: shareURL, subject: Text(track.title), message: Text("\(track.title) — \(track.artist)")) {
                Label("Share Track", systemImage: "square.and.arrow.up")
            }
        }
    }
}
