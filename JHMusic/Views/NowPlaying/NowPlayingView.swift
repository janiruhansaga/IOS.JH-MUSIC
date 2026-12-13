import SwiftUI
import SwiftData

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showEqualizer = false
    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0
    @State private var isFavorite = false

    private let player = AudioPlayerEngine.shared
    private let downloads = DownloadManager.shared
    private let commute = CommuteAlarmService.shared
    private let appState = AppState.shared

    var body: some View {
        ZStack {
            DynamicArtworkBackdrop(
                artworkURL: player.currentTrack?.highResArtworkURL ?? player.currentTrack?.artworkURL,
                trackId: player.currentTrack?.id,
                style: .liquidGlass,
                intensity: 0.72
            )

            if let track = player.currentTrack {
                VStack(spacing: 16) {
                    topBar(track: track)

                    if showLyrics {
                        LyricsView(track: track)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    } else {
                        artworkHero(track: track)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }

                    trackInfoAndFavoriteRow(track: track)
                    seekSliderSection
                    primaryPlaybackControls
                    utilityActionBar(track: track)
                }
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 22)
                .animation(.spring(response: 0.38, dampingFraction: 0.85), value: showLyrics)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "music.note")
                        .font(.system(size: 48))
                        .foregroundStyle(.white.opacity(0.45))
                    Text("Nothing Playing")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    Button("Close") { dismiss() }
                        .foregroundStyle(JHColors.accentSecondary)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQueue) {
            QueueSheetView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            refreshFavoriteState()
        }
        .onChange(of: player.currentTrack?.id) { _, _ in
            refreshFavoriteState()
        }
    }

    // MARK: - Top Bar

    private func topBar(track: Track) -> some View {
        HStack {
            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Collapse Now Playing")

            Spacer()

            VStack(spacing: 2) {
                Text(track.isLocal ? "LOCAL AUDIO" : (downloads.isDownloaded(track.id) ? "OFFLINE PLAYBACK" : "NOW PLAYING"))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(.white.opacity(0.7))

                if player.equalizerSettings.isEnabled {
                    Text("EQ • \(player.equalizerSettings.preset.rawValue)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(JHColors.accentSecondary)
                }
            }

            Spacer()

            // Commute Stop Alarm Quick Shortcut
            Button {
                Haptics.medium()
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    appState.isCommuteAlarmPresented = true
                }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: commute.isTracking ? "tram.fill" : "bus.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(commute.isTracking ? .green : .white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())

                    if commute.isTracking {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                    }
                }
            }
            .accessibilityLabel("Bus and Train Stop Alarm")
        }
    }

    // MARK: - Artwork Hero

    private func artworkHero(track: Track) -> some View {
        GeometryReader { geo in
            let side = max(140, min(geo.size.width - 8, geo.size.height - 8, 320))
            ArtworkImageView(
                url: track.highResArtworkURL ?? track.artworkURL,
                trackId: track.id,
                cornerRadius: 24
            )
            .frame(width: side, height: side)
            .scaleEffect(player.isPlaying ? 1.0 : 0.93)
            .shadow(color: .black.opacity(0.5), radius: 24, y: 14)
            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: player.isPlaying)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Title, Artist & Favorite

    private func trackInfoAndFavoriteRow(track: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)

                if let err = player.playbackError {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }

            Spacer()

            // Offline Download Button
            if !track.isLocal {
                Button {
                    Haptics.light()
                    if downloads.isDownloading(track.id) {
                        downloads.cancelDownload(trackId: track.id)
                    } else if !downloads.isDownloaded(track.id) {
                        downloads.download(track: track, modelContext: modelContext)
                        appState.showToast("Downloading for offline playback...")
                    }
                } label: {
                    Group {
                        if let progress = downloads.activeProgress[track.id] {
                            ProgressView(value: progress)
                                .progressViewStyle(.circular)
                                .tint(JHColors.accentSecondary)
                                .scaleEffect(0.85)
                        } else if downloads.isDownloaded(track.id) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.green)
                        } else {
                            Image(systemName: "arrow.down.circle")
                                .font(.title2)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                    .frame(width: 38, height: 38)
                }
                .accessibilityLabel(downloads.isDownloaded(track.id) ? "Downloaded offline" : "Download offline")
            }

            // Favorite Heart
            Button {
                isFavorite = LibraryRepository.toggleFavorite(track: track, in: modelContext)
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.title2)
                    .foregroundStyle(isFavorite ? JHColors.accentWarm : .white.opacity(0.85))
                    .symbolEffect(.bounce, value: isFavorite)
                    .frame(width: 38, height: 38)
            }
            .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
        }
    }

    // MARK: - Seek Slider & Monospaced Timestamps

    private var seekSliderSection: some View {
        let total = max(player.duration, 1)
        let displayedTime = isScrubbing ? scrubTime : player.currentTime

        return VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { displayedTime },
                    set: { newVal in
                        scrubTime = newVal
                        isScrubbing = true
                    }
                ),
                in: 0...total,
                onEditingChanged: { editing in
                    if !editing {
                        player.seek(to: scrubTime)
                        isScrubbing = false
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(formatTime(displayedTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(formatTime(player.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    // MARK: - Primary Transport Controls

    private var primaryPlaybackControls: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                player.shuffleEnabled.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(player.shuffleEnabled ? JHColors.accentSecondary : .white.opacity(0.65))
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel(player.shuffleEnabled ? "Shuffle On" : "Shuffle Off")

            Spacer(minLength: 8)

            Button {
                Haptics.light()
                player.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("Previous Track")

            Spacer(minLength: 8)

            Button {
                Haptics.medium()
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 68, height: 68)
                        .shadow(color: .white.opacity(0.25), radius: 14)

                    if player.isLoading {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            Spacer(minLength: 8)

            Button {
                Haptics.light()
                player.nextTrack(userInitiated: true)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("Next Track")

            Spacer(minLength: 8)

            Button {
                Haptics.selection()
                player.repeatMode = player.repeatMode.next
            } label: {
                Image(systemName: player.repeatMode.systemImage)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.65) : JHColors.accentSecondary)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel(player.repeatMode.accessibilityLabel)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Utility Bar (Lyrics, Equalizer, Add to Playlist, Share, Queue)

    private func utilityActionBar(track: Track) -> some View {
        HStack {
            Button {
                Haptics.selection()
                showLyrics.toggle()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.system(size: 18))
                    Text("Lyrics")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(showLyrics ? JHColors.accentSecondary : .white.opacity(0.78))
                .frame(maxWidth: .infinity)
            }

            Button {
                Haptics.light()
                showEqualizer = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "slider.vertical.3")
                        .font(.system(size: 18))
                    Text("EQ")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(player.equalizerSettings.isEnabled ? JHColors.accentSecondary : .white.opacity(0.78))
                .frame(maxWidth: .infinity)
            }

            Button {
                Haptics.light()
                appState.trackToAddToPlaylist = track
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 18))
                    Text("Playlist")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(.white.opacity(0.78))
                .frame(maxWidth: .infinity)
            }

            if let shareURL = track.shareURL {
                ShareLink(item: shareURL, subject: Text(track.title), message: Text("\(track.title) — \(track.artist)")) {
                    VStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 18))
                        Text("Share")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(maxWidth: .infinity)
                }
            }

            Button {
                Haptics.light()
                showQueue = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18))
                    Text("Queue")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(.white.opacity(0.78))
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .jhSurface(cornerRadius: 20, style: .liquidGlass)
    }

    private func refreshFavoriteState() {
        guard let trackId = player.currentTrack?.id else {
            isFavorite = false
            return
        }
        isFavorite = LibraryRepository.isFavorite(trackId: trackId, in: modelContext)
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
