import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum LibrarySectionTab: String, CaseIterable, Identifiable {
    case playlists = "Playlists"
    case favorites = "Favorites"
    case downloads = "Offline"
    case history = "History"
    case local = "Local Audio"
    case community = "Community"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .playlists: return "music.note.list"
        case .favorites: return "heart.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .history: return "clock.arrow.circlepath"
        case .local: return "folder.fill"
        case .community: return "globe"
        }
    }
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \FavoriteTrackEntity.addedAt, order: .reverse)
    private var favorites: [FavoriteTrackEntity]

    @Query(sort: \DownloadedTrackEntity.downloadedAt, order: .reverse)
    private var downloads: [DownloadedTrackEntity]

    @Query(sort: \PlaylistEntity.updatedAt, order: .reverse)
    private var playlists: [PlaylistEntity]

    @Query(sort: \PlayHistoryEntity.playedAt, order: .reverse)
    private var history: [PlayHistoryEntity]

    @Query(sort: \LocalAudioTrackEntity.importedAt, order: .reverse)
    private var localTracks: [LocalAudioTrackEntity]

    @State private var selectedSection: LibrarySectionTab = .favorites
    @State private var showCreatePlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var newPlaylistDetails = ""
    @State private var importSource: PlaylistImportSource?
    @State private var showLocalAudioPicker = false
    @State private var playlistToEdit: PlaylistEntity?
    @State private var editPlaylistName = ""
    @State private var editPlaylistDetails = ""

    private let player = AudioPlayerEngine.shared
    private let downloadManager = DownloadManager.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.25
                )

                VStack(spacing: 14) {
                    headerRow
                    sectionTabsRow

                    ScrollView(.vertical, showsIndicators: false) {
                        ScrollDockCollapseObserver(coordinateSpaceName: "libraryScroll")
                        VStack(spacing: 14) {
                            // JH Wrapped Quick Banner
                            Button {
                                Haptics.light()
                                appState.isWrappedPresented = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "sparkles")
                                        .font(.title2)
                                        .foregroundStyle(JHColors.accentSecondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("JH Wrapped Analytics")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)
                                        Text("Top songs, top artists, total minutes & shareable story card")
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.7))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 13)
                            }
                            .buttonStyle(.plain)

                            switch selectedSection {
                            case .favorites:
                                favoritesContent
                            case .downloads:
                                downloadsContent
                            case .playlists:
                                playlistsContent
                            case .history:
                                historyContent
                            case .local:
                                localAudioContent
                            case .community:
                                communityContent
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, player.currentTrack == nil ? 96 : 168)
                    }
                    .coordinateSpace(name: "libraryScroll")
                }
                .padding(.top, 8)
            }
            .toolbar(.hidden, for: .navigationBar)
            .alert("New Playlist", isPresented: $showCreatePlaylistAlert) {
                TextField("Playlist Name", text: $newPlaylistName)
                TextField("Description (optional)", text: $newPlaylistDetails)
                Button("Create") {
                    let trimmed = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    LibraryRepository.createPlaylist(
                        name: trimmed,
                        details: newPlaylistDetails.trimmingCharacters(in: .whitespacesAndNewlines),
                        in: modelContext
                    )
                    newPlaylistName = ""
                    newPlaylistDetails = ""
                    appState.showToast("Playlist created")
                }
                Button("Cancel", role: .cancel) {
                    newPlaylistName = ""
                    newPlaylistDetails = ""
                }
            }
            .alert("Edit Playlist", isPresented: Binding(
                get: { playlistToEdit != nil },
                set: { if !$0 { playlistToEdit = nil } }
            )) {
                TextField("Name", text: $editPlaylistName)
                TextField("Description", text: $editPlaylistDetails)
                Button("Save") {
                    if let target = playlistToEdit {
                        let trimmed = editPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            target.name = trimmed
                        }
                        target.details = editPlaylistDetails.trimmingCharacters(in: .whitespacesAndNewlines)
                        target.updatedAt = Date()
                        try? modelContext.save()
                        appState.showToast("Playlist updated")
                    }
                    playlistToEdit = nil
                }
                Button("Cancel", role: .cancel) {
                    playlistToEdit = nil
                }
            }
            .sheet(item: $importSource) { source in
                PlaylistImportSheet(source: source)
            }
            .fileImporter(
                isPresented: $showLocalAudioPicker,
                allowedContentTypes: [.mp3, .mpeg4Audio, .wav, .audio],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    Task {
                        let count = await LocalAudioImportService.importAudioFiles(urls: urls, modelContext: modelContext)
                        if count > 0 {
                            Haptics.success()
                            appState.showToast("Imported \(count) local audio \(count == 1 ? "file" : "files")")
                        }
                    }
                case .failure(let error):
                    appState.showToast("Import error: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Header & Section Pills

    private var headerRow: some View {
        HStack {
            Text("Library")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            Spacer()

            Menu {
                Button {
                    showCreatePlaylistAlert = true
                } label: {
                    Label("Create Playlist", systemImage: "plus.rectangle.on.folder")
                }
                Button {
                    importSource = .spotify
                } label: {
                    Label("Import Spotify Playlist", systemImage: "square.and.arrow.down")
                }
                Button {
                    importSource = .youtube
                } label: {
                    Label("Import YouTube Playlist", systemImage: "play.square.stack")
                }
                Divider()
                Button {
                    showLocalAudioPicker = true
                } label: {
                    Label("Import Local Audio (MP3/M4A/WAV)", systemImage: "folder.badge.plus")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)
            }
            .accessibilityLabel("Add playlist or import music")
        }
        .padding(.horizontal, 16)
    }

    private var sectionTabsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibrarySectionTab.allCases) { tab in
                    let isSelected = selectedSection == tab
                    Button {
                        Haptics.selection()
                        selectedSection = tab
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.systemImage)
                                .font(.caption.weight(.semibold))
                            Text(tab.rawValue)
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? .black : .white.opacity(0.9))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background {
                            if isSelected {
                                Capsule().fill(JHColors.accentGradient)
                            } else {
                                Capsule()
                                    .fill(appState.isLiquidGlass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(JHColors.standardCard))
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 1. Favorites

    @ViewBuilder
    private var favoritesContent: some View {
        let tracks = favorites.map { $0.toTrack() }
        if tracks.isEmpty {
            emptyCard(
                icon: "heart.fill",
                title: "No Favorite Songs Yet",
                subtitle: "Tap the heart on any song to save it here for instant playback."
            )
        } else {
            playShuffleHeader(tracks: tracks, countLabel: "\(tracks.count) Favorites")
            VStack(spacing: 4) {
                ForEach(tracks) { track in
                    TrackRowView(track: track) {
                        player.play(track: track, in: tracks)
                    }
                }
            }
            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
        }
    }

    // MARK: - 2. Offline Downloads

    @ViewBuilder
    private var downloadsContent: some View {
        let tracks = downloads.map { $0.toTrack() }
        if downloads.isEmpty {
            emptyCard(
                icon: "arrow.down.circle.fill",
                title: "No Offline Downloads",
                subtitle: "Download any song from Home, Search, or Now Playing to listen anywhere without internet."
            )
        } else {
            playShuffleHeader(tracks: tracks, countLabel: "\(downloads.count) Offline • \(CacheManager.shared.formattedOfflineDownloadsSize)")
            VStack(spacing: 6) {
                ForEach(downloads) { entity in
                    let track = entity.toTrack()
                    let sizeMB = String(format: "%.1f MB", Double(entity.fileSizeBytes) / (1024.0 * 1024.0))
                    HStack(spacing: 6) {
                        TrackRowView(track: track, subtitleOverride: "\(track.artist) • \(sizeMB)") {
                            player.play(track: track, in: tracks)
                        }
                        Button(role: .destructive) {
                            downloadManager.deleteDownload(entity: entity, modelContext: modelContext)
                            appState.showToast("Removed offline download")
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.red.opacity(0.85))
                                .frame(width: 30, height: 30)
                        }
                        .accessibilityLabel("Delete offline download \(track.title)")
                    }
                }
            }
            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
        }
    }

    // MARK: - 3. Custom Playlists & Importers

    private var playlistsContent: some View {
        VStack(spacing: 14) {
            // Importer Action Buttons
            HStack(spacing: 10) {
                Button {
                    Haptics.light()
                    importSource = .spotify
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "music.note.tv.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                        Text("Import Spotify")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.light()
                    importSource = .youtube
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.title3)
                            .foregroundStyle(.red)
                        Text("Import YouTube")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.light()
                    showCreatePlaylistAlert = true
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(JHColors.accentSecondary)
                        Text("New Playlist")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                }
                .buttonStyle(.plain)
            }

            if playlists.isEmpty {
                emptyCard(
                    icon: "music.note.list",
                    title: "No Custom Playlists Yet",
                    subtitle: "Create a custom playlist or import directly from a public Spotify or YouTube Music playlist URL."
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(playlists) { playlist in
                        NavigationLink {
                            PlaylistDetailView(playlist: playlist)
                        } label: {
                            HStack(spacing: 14) {
                                ArtworkImageView(
                                    url: playlist.sortedTracks.first?.artworkURL,
                                    trackId: playlist.sortedTracks.first?.id,
                                    cornerRadius: 12
                                )
                                .frame(width: 58, height: 58)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(playlist.name)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)

                                    Text("\(playlist.entries.count) \(playlist.entries.count == 1 ? "song" : "songs") • \(playlist.isPublic ? "Public" : "Private")")
                                        .font(.caption)
                                        .foregroundStyle(playlist.isPublic ? .green : JHColors.accentSecondary)

                                    if !playlist.details.isEmpty {
                                        Text(playlist.details)
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.6))
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                Menu {
                                    Button {
                                        playlist.isPublic.toggle()
                                        playlist.authorName = AuthService.shared.currentUser?.displayName ?? "JH Music Listener"
                                        playlist.updatedAt = Date()
                                        try? modelContext.save()
                                        Task { await SocialChatService.shared.syncPublicPlaylists(localPublicPlaylists: playlists) }
                                        appState.showToast(playlist.isPublic ? "Published to Community!" : "Set to Private")
                                    } label: {
                                        Label(playlist.isPublic ? "Make Private" : "Publish to Community", systemImage: playlist.isPublic ? "lock.fill" : "globe")
                                    }
                                    Button {
                                        editPlaylistName = playlist.name
                                        editPlaylistDetails = playlist.details
                                        playlistToEdit = playlist
                                    } label: {
                                        Label("Rename / Edit Description", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        modelContext.delete(playlist)
                                        try? modelContext.save()
                                        appState.showToast("Deleted playlist")
                                    } label: {
                                        Label("Delete Playlist", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(.white.opacity(0.65))
                                        .frame(width: 32, height: 32)
                                }
                            }
                            .padding(10)
                            .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 4. Play History

    @ViewBuilder
    private var historyContent: some View {
        let tracks = history.map { $0.toTrack() }
        if tracks.isEmpty {
            emptyCard(
                icon: "clock.arrow.circlepath",
                title: "No Play History Yet",
                subtitle: "Songs you listen to will appear here and power \"Because You Listened\" recommendations."
            )
        } else {
            HStack {
                Text("\(tracks.count) Recently Played")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Button("Clear History", role: .destructive) {
                    LibraryRepository.clearHistory(in: modelContext)
                    appState.showToast("Play history cleared")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(JHColors.accentWarm)
            }

            VStack(spacing: 4) {
                ForEach(tracks) { track in
                    TrackRowView(track: track) {
                        player.play(track: track, in: tracks)
                    }
                }
            }
            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
        }
    }

    // MARK: - 5. Local Device Audio

    private var localAudioContent: some View {
        VStack(spacing: 14) {
            Button {
                Haptics.light()
                showLocalAudioPicker = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus")
                        .font(.title3)
                    Text("Import MP3, M4A, or WAV from Files")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            let tracks = localTracks.map { $0.toTrack() }
            if localTracks.isEmpty {
                emptyCard(
                    icon: "waveform.and.magnifyingglass",
                    title: "No Local Audio Imported",
                    subtitle: "Import local MP3, M4A, or WAV files from iOS Files to play them offline with full 5-band Equalizer support."
                )
            } else {
                playShuffleHeader(tracks: tracks, countLabel: "\(localTracks.count) Local Files")
                VStack(spacing: 6) {
                    ForEach(localTracks) { entity in
                        let track = entity.toTrack()
                        HStack(spacing: 6) {
                            TrackRowView(track: track) {
                                player.play(track: track, in: tracks)
                            }
                            Button(role: .destructive) {
                                LocalAudioImportService.deleteLocalTrack(entity, modelContext: modelContext)
                                appState.showToast("Removed local file")
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red.opacity(0.85))
                                    .frame(width: 30, height: 30)
                            }
                        }
                    }
                }
                .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
            }
        }
    }

    // MARK: - 6. Community Public Playlists

    @ViewBuilder
    private var communityContent: some View {
        let items = SocialChatService.shared.communityPlaylists
        if items.isEmpty {
            emptyCard(
                icon: "globe",
                title: "No Community Playlists Yet",
                subtitle: "Toggle any of your playlists to Public from the ••• menu to publish it to the JH Music community!"
            )
        } else {
            VStack(spacing: 10) {
                ForEach(items) { pl in
                    Button {
                        if !pl.tracks.isEmpty {
                            player.playQueue(pl.tracks, startIndex: 0)
                            appState.showToast("Playing \(pl.name)")
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Text("#\(pl.rank)")
                                .font(.headline.weight(.black).monospacedDigit())
                                .foregroundStyle(JHColors.accentSecondary)
                                .frame(width: 30)
                            ArtworkImageView(url: pl.tracks.first?.artworkURL, trackId: pl.tracks.first?.id, cornerRadius: 10)
                                .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(pl.name)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("by \(pl.authorName) • \(pl.tracks.count) tracks")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(JHColors.accentSecondary)
                        }
                        .padding(10)
                        .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Shared Helpers

    private func playShuffleHeader(tracks: [Track], countLabel: String) -> some View {
        HStack(spacing: 10) {
            Text(countLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
            Button {
                player.playQueue(tracks, startIndex: 0)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(JHColors.accentGradient, in: Capsule())
            }
            Button {
                player.playQueue(tracks, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
            }
        }
    }

    private func emptyCard(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 38))
                .foregroundStyle(JHColors.accentSecondary.opacity(0.85))
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 28)
    }
}
