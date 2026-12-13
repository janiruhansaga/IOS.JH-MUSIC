import SwiftUI
import SwiftData

enum NowPlayingTab: String, CaseIterable, Identifiable {
    case playing = "Now Playing"
    case lyrics = "Lyrics"
    case queue = "Up Next"

    var id: String { rawValue }
}

/// Artwork-Only Now Playing Sheet (NO video player, NO Song/Video toggle) with
/// dynamic extracted album gradient, real-time beat-reactive artwork & 16-band spectrum visualizer,
/// 3 top tabs (Now Playing / Lyrics / Up Next), Playback Speed, Sleep Timer & Pro Audio DSP.
struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var selectedTab: NowPlayingTab = .playing
    @State private var showEqualizer = false
    @State private var showSleepTimer = false
    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0
    @State private var isFavorite = false

    private let player = AudioPlayerEngine.shared
    private let downloads = DownloadManager.shared
    private let commute = CommuteAlarmService.shared
    private let appState = AppState.shared

    var body: some View {
        ZStack {
            // Dynamic multi-color gradient extracted from current album cover
            ZStack {
                LinearGradient(
                    colors: [
                        player.albumColors.primary,
                        player.albumColors.secondary,
                        JHColors.baseBackground
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.8), value: player.albumColors)

                RadialGradient(
                    colors: [
                        player.albumColors.accent.opacity(0.45 + Double(player.beatEnergy) * 0.2),
                        .clear
                    ],
                    center: .center,
                    startRadius: 20,
                    endRadius: 340
                )
                .ignoresSafeArea()

                Color.black.opacity(0.28).ignoresSafeArea()
            }

            if let track = player.currentTrack {
                VStack(spacing: 14) {
                    topBarAndTabs(track: track)

                    switch selectedTab {
                    case .playing:
                        artworkAndSpectrumHero(track: track)
                        trackInfoAndActionsRow(track: track)
                        seekSliderSection
                        primaryPlaybackControls
                        utilityActionBar(track: track)
                    case .lyrics:
                        LyricsView(track: track)
                        compactMiniControlsBar
                    case .queue:
                        inlineUpNextQueueView
                        compactMiniControlsBar
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 18)
                .animation(.spring(response: 0.36, dampingFraction: 0.84), value: selectedTab)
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
        .sheet(isPresented: $showEqualizer) {
            EqualizerView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheet()
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .onAppear { refreshFavoriteState() }
        .onChange(of: player.currentTrack?.id) { _, _ in refreshFavoriteState() }
    }

    // MARK: - Top Bar + 3 Tabs (Now Playing / Lyrics / Up Next)

    private func topBarAndTabs(track: Track) -> some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    Haptics.light()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Collapse Now Playing")

                Spacer()

                // 3 Top Tabs Pill
                HStack(spacing: 2) {
                    ForEach(NowPlayingTab.allCases) { tab in
                        let active = selectedTab == tab
                        Button {
                            Haptics.selection()
                            selectedTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.caption.weight(active ? .bold : .medium))
                                .foregroundStyle(active ? .black : .white.opacity(0.82))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(active ? Color.white : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(.ultraThinMaterial, in: Capsule())

                Spacer()

                // Stop Alarm Shortcut
                Button {
                    Haptics.medium()
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        appState.isCommuteAlarmPresented = true
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: commute.isTracking ? "tram.fill" : "bus.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(commute.isTracking ? .green : .white)
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())

                        if commute.isTracking {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                        }
                    }
                }
                .accessibilityLabel("Commute Stop Alarm")
            }
        }
    }

    // MARK: - Beat-Reactive Artwork + Faded 16-Band Spectrum Visualizer

    private func artworkAndSpectrumHero(track: Track) -> some View {
        GeometryReader { geo in
            let side = max(145, min(geo.size.width - 28, geo.size.height - 54, 305))
            let beatScale: CGFloat = player.isPlaying ? (1.0 + CGFloat(player.beatEnergy) * 0.045) : 0.93

            VStack(spacing: 14) {
                Spacer(minLength: 0)

                ZStack {
                    // Subtle Beat-Reactive Halo Ring around Artwork
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    player.albumColors.accent.opacity(0.65),
                                    Color.white.opacity(0.25),
                                    player.albumColors.primary.opacity(0.65)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2 + CGFloat(player.beatEnergy) * 2.5
                        )
                        .frame(width: side + 10, height: side + 10)
                        .blur(radius: 6)
                        .opacity(player.isPlaying ? 0.85 : 0.25)

                    ArtworkImageView(
                        url: track.highResArtworkURL ?? track.artworkURL,
                        trackId: track.id,
                        cornerRadius: 24
                    )
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.5), radius: 26, y: 14)
                }
                .scaleEffect(beatScale)
                .animation(.easeOut(duration: 0.14), value: beatScale)

                // Faded 16-Band Spectrum Visualizer
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<16, id: \.self) { idx in
                        let level = CGFloat(idx < player.spectrumBands.count ? player.spectrumBands[idx] : 0.08)
                        let edgeFade = 1.0 - abs(Double(idx) - 7.5) / 9.5
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.92), player.albumColors.accent.opacity(0.65)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 4.5, height: max(4, level * 30))
                            .opacity(max(0.22, edgeFade * 0.9))
                            .animation(.easeOut(duration: 0.09), value: level)
                    }
                }
                .frame(height: 32, alignment: .bottom)
                .accessibilityHidden(true)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Track Info, Artist Jump, Offline Download & Favorite

    private func trackInfoAndActionsRow(track: Track) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Button {
                    Haptics.light()
                    let artistName = track.artist
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                        appState.openArtistProfile(name: artistName, artworkURL: track.artworkURL)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .buttonStyle(.plain)

                if let err = player.playbackError {
                    Text(err).font(.caption2).foregroundStyle(.orange).lineLimit(2)
                }
            }

            Spacer()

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
                    .frame(width: 36, height: 36)
                }
            }

            Button {
                isFavorite = LibraryRepository.toggleFavorite(track: track, in: modelContext)
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.title2)
                    .foregroundStyle(isFavorite ? JHColors.accentWarm : .white.opacity(0.85))
                    .symbolEffect(.bounce, value: isFavorite)
                    .frame(width: 36, height: 36)
            }
        }
    }

    // MARK: - Seek Slider

    private var seekSliderSection: some View {
        let total = max(player.duration, 1)
        let displayedTime = isScrubbing ? scrubTime : player.currentTime

        return VStack(spacing: 4) {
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
                if player.equalizerSettings.slowedReverbEnabled {
                    Text("SLOWED + REVERB")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(JHColors.accentSecondary)
                } else if player.equalizerSettings.spatial8DEnabled {
                    Text("8D SPATIAL")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(JHColors.accentSecondary)
                }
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
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
            }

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
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Utility Bar (Speed, Pro DSP EQ, Sleep Timer, Add to Playlist, Share)

    private func utilityActionBar(track: Track) -> some View {
        HStack(spacing: 4) {
            // Playback Speed Menu (0.5x – 2.0x)
            Menu {
                ForEach([Float(0.5), 0.75, 0.85, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0], id: \.self) { speed in
                    Button {
                        player.playbackSpeed = speed
                        Haptics.selection()
                    } label: {
                        HStack {
                            Text(String(format: "%.2gx", speed))
                            if abs(player.playbackSpeed - speed) < 0.01 {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                VStack(spacing: 3) {
                    Text(String(format: "%.2gx", player.playbackSpeed))
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                    Text("Speed")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(abs(player.playbackSpeed - 1.0) > 0.01 ? JHColors.accentSecondary : .white.opacity(0.8))
                .frame(maxWidth: .infinity)
            }

            // Pro DSP / EQ / Slowed+Reverb / 8D
            Button {
                Haptics.light()
                showEqualizer = true
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "slider.vertical.3").font(.system(size: 17))
                    Text("DSP/EQ").font(.caption2.weight(.medium))
                }
                .foregroundStyle(player.equalizerSettings.requiresAudioEngineDSP ? JHColors.accentSecondary : .white.opacity(0.8))
                .frame(maxWidth: .infinity)
            }

            // Sleep Timer
            Button {
                Haptics.light()
                showSleepTimer = true
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "moon.zzz.fill").font(.system(size: 17))
                    Text(player.sleepTimerBadgeText ?? "Sleep")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(player.sleepTimerMode != .off ? JHColors.accentSecondary : .white.opacity(0.8))
                .frame(maxWidth: .infinity)
            }

            // Add to Playlist
            Button {
                Haptics.light()
                appState.trackToAddToPlaylist = track
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "plus.square.on.square").font(.system(size: 17))
                    Text("Playlist").font(.caption2.weight(.medium))
                }
                .foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity)
            }

            // Share
            if let shareURL = track.shareURL {
                ShareLink(item: shareURL, subject: Text(track.title), message: Text("\(track.title) — \(track.artist)")) {
                    VStack(spacing: 3) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 17))
                        Text("Share").font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .jhSurface(cornerRadius: 20, style: .liquidGlass)
    }

    // MARK: - Inline Up Next Queue Tab (Drag-to-Reorder, Swipe-to-Delete, Smart Autoplay)

    private var inlineUpNextQueueView: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Autoplay Radio")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Auto-queues unique related songs without duplicates")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { player.autoplayEnabled },
                    set: { player.autoplayEnabled = $0 }
                ))
                .labelsHidden()
                .tint(JHColors.accent)
            }
            .padding(12)
            .jhSurface(cornerRadius: 18, style: .liquidGlass)

            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, track in
                    let isCurrent = index == player.currentIndex
                    Button {
                        player.playQueue(player.queue, startIndex: index)
                    } label: {
                        HStack(spacing: 10) {
                            ArtworkImageView(url: track.artworkURL, trackId: track.id, cornerRadius: 8)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isCurrent ? JHColors.accentSecondary : .white)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.68))
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isCurrent {
                                Image(systemName: "waveform")
                                    .foregroundStyle(JHColors.accentSecondary)
                            }
                        }
                    }
                    .listRowBackground(isCurrent ? JHColors.accent.opacity(0.22) : Color.white.opacity(0.06))
                }
                .onMove { src, dst in player.moveQueueItem(from: src, to: dst) }
                .onDelete { offsets in player.removeQueueItem(at: offsets) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var compactMiniControlsBar: some View {
        HStack(spacing: 18) {
            Button { player.previousTrack() } label: {
                Image(systemName: "backward.fill").font(.title3).foregroundStyle(.white)
            }
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.white)
            }
            Button { player.nextTrack(userInitiated: true) } label: {
                Image(systemName: "forward.fill").font(.title3).foregroundStyle(.white)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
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
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
