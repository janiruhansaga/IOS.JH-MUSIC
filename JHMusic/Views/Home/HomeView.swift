import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var viewModel = HomeViewModel()

    private let appState = AppState.shared
    private let player = AudioPlayerEngine.shared
    private let commute = CommuteAlarmService.shared
    private let updater = UpdateCheckerService.shared
    private let auth = AuthService.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.32
                )

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        heroHeader
                        if commute.isTracking, let dest = commute.activeDestination {
                            activeCommuteBanner(destination: dest)
                        }
                        if let update = updater.availableUpdate {
                            updateAvailableBanner(update: update)
                        }
                        moodChipsRow

                        if viewModel.selectedMood == .all {
                            allHomeContent
                        } else {
                            moodFilteredContent
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, player.currentTrack == nil ? 96 : 168)
                }
                .refreshable {
                    if viewModel.selectedMood == .all {
                        await viewModel.refreshHome(modelContext: modelContext)
                    } else {
                        await viewModel.selectMood(viewModel.selectedMood, modelContext: modelContext)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task {
            await viewModel.loadInitialIfNeeded(modelContext: modelContext)
        }
        .onChange(of: player.currentTrack?.id) { _, _ in
            if let track = player.currentTrack, !track.isLocal {
                Task {
                    await viewModel.refreshBecauseYouListened(for: track)
                }
            }
        }
    }

    // MARK: - Hero Header

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.greetingText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JHColors.accentSecondary)
                        .textCase(.uppercase)
                        .tracking(0.8)

                    Text(auth.currentUser?.displayName.components(separatedBy: " ").first ?? "JH Music")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }

                Spacer()

                // Bus/Train Stop Alarm Shortcut Button
                Button {
                    Haptics.medium()
                    appState.isCommuteAlarmPresented = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: commute.isTracking ? "tram.fill" : "bus.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(commute.isTracking ? .green : .white)
                            .frame(width: 42, height: 42)
                            .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)

                        if commute.isTracking {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 10, height: 10)
                                .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                                .offset(x: 2, y: -2)
                        }
                    }
                }
                .accessibilityLabel("Bus and Train Stop Alarm")

                // Settings Quick Shortcut
                Button {
                    Haptics.light()
                    appState.selectedTab = .settings
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)
                }
                .accessibilityLabel("Open Settings")
            }

            // Quick Search Pill
            Button {
                appState.openSearchFocused()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.white.opacity(0.65))
                    Text("Search songs, Sinhala drops, artists...")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundStyle(JHColors.accentSecondary)
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search music")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Active Commute Tracking Banner

    private func activeCommuteBanner(destination: CommuteDestination) -> some View {
        Button {
            Haptics.light()
            appState.isCommuteAlarmPresented = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.22))
                        .frame(width: 40, height: 40)
                    Image(systemName: "location.north.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                        .symbolEffect(.pulse)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Stop Alarm Active • \(destination.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(commute.formattedDistance) away  •  ETA \(commute.formattedETA)  •  Alert at \(Int(commute.triggerRadiusMeters))m")
                        .font(.caption)
                        .foregroundStyle(.green.opacity(0.9))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 12)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.green.opacity(0.4), lineWidth: 1)
            )
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Update Available Banner

    private func updateAvailableBanner(update: AppUpdateInfo) -> some View {
        Button {
            updater.showUpdateAlert = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.title2)
                    .foregroundStyle(JHColors.accentSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Update Available • v\(update.version)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Tap to view release notes & download")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Text("Update")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(JHColors.accentSecondary, in: Capsule())
            }
            .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 12)
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Mood & Genre Chips

    private var moodChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(MoodChip.allCases) { mood in
                    let isSelected = viewModel.selectedMood == mood
                    Button {
                        Task { await viewModel.selectMood(mood, modelContext: modelContext) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mood.systemImage)
                                .font(.caption.weight(.semibold))
                            Text(mood.rawValue)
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
                                    .overlay(
                                        Capsule().strokeBorder(Color.white.opacity(appState.isLiquidGlass ? 0.25 : 0.1), lineWidth: 0.9)
                                    )
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - All Home Sections

    @ViewBuilder
    private var allHomeContent: some View {
        if viewModel.isLoading && viewModel.newReleases.isEmpty && viewModel.homeShelves.isEmpty {
            loadingSkeletonView
        } else if let err = viewModel.errorMessage, viewModel.newReleases.isEmpty && viewModel.sinhalaDrops.isEmpty {
            errorRetryCard(message: err) {
                Task { await viewModel.refreshHome(modelContext: modelContext) }
            }
        } else {
            // 1. New Releases
            if !viewModel.newReleases.isEmpty {
                TrackCarouselSection(
                    title: "New Releases",
                    subtitle: "Today & this week's freshest drops",
                    tracks: viewModel.newReleases,
                    showPublishBadge: true
                )
            }

            // 2. Just Dropped • Sinhala
            if !viewModel.sinhalaDrops.isEmpty {
                TrackCarouselSection(
                    title: "Just Dropped • Sinhala",
                    subtitle: "Newest Sri Lankan uploads (LK)",
                    tracks: viewModel.sinhalaDrops,
                    showPublishBadge: true
                )
            }

            // 3. Because You Listened
            if !viewModel.becauseYouListened.isEmpty {
                TrackCarouselSection(
                    title: "Because You Listened",
                    subtitle: viewModel.seededTrackTitle.map { "Similar to \($0)" },
                    tracks: viewModel.becauseYouListened,
                    showPublishBadge: false
                )
            }

            // 4. Personalized & Regional Shelves from FEmusic_home & FEmusic_explore
            ForEach(viewModel.homeShelves) { shelf in
                TrackCarouselSection(
                    title: shelf.title,
                    subtitle: shelf.subtitle,
                    tracks: shelf.tracks,
                    showPublishBadge: false
                )
            }
        }
    }

    // MARK: - Mood Filtered Content

    @ViewBuilder
    private var moodFilteredContent: some View {
        if viewModel.isLoadingMood {
            loadingSkeletonView
        } else if let err = viewModel.errorMessage, viewModel.moodShelves.isEmpty {
            errorRetryCard(message: err) {
                Task { await viewModel.selectMood(viewModel.selectedMood, modelContext: modelContext) }
            }
        } else {
            ForEach(viewModel.moodShelves) { shelf in
                if shelf.style == .featuredDrops {
                    TrackCarouselSection(
                        title: shelf.title,
                        subtitle: shelf.subtitle,
                        tracks: shelf.tracks,
                        showPublishBadge: true
                    )
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView(title: shelf.title, subtitle: shelf.subtitle)
                        VStack(spacing: 4) {
                            ForEach(shelf.tracks.prefix(15)) { track in
                                TrackRowView(track: track, showPublishBadge: true) {
                                    player.play(track: track, in: shelf.tracks)
                                }
                            }
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
    }

    private var loadingSkeletonView: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    ShimmerPlaceholder()
                        .frame(width: 170, height: 22)
                        .padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(0..<4, id: \.self) { _ in
                                VStack(alignment: .leading, spacing: 8) {
                                    ShimmerPlaceholder().frame(width: 152, height: 152)
                                    ShimmerPlaceholder().frame(width: 120, height: 14)
                                    ShimmerPlaceholder().frame(width: 85, height: 12)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
    }

    private func errorRetryCard(message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(JHColors.accentWarm)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
            Button("Retry", action: retry)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(JHColors.accentGradient, in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 24)
        .padding(.horizontal, 16)
    }
}

private struct SectionHeaderView: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct TrackCarouselSection: View {
    let title: String
    let subtitle: String?
    let tracks: [Track]
    let showPublishBadge: Bool

    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: title, subtitle: subtitle)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(tracks) { track in
                        TrackCardView(
                            track: track,
                            showPublishBadge: showPublishBadge
                        ) {
                            Haptics.light()
                            player.play(track: track, in: tracks)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

private struct TrackCardView: View {
    let track: Track
    let showPublishBadge: Bool
    let onTap: () -> Void

    @Environment(\.modelContext) private var modelContext
    private let appState = AppState.shared
    private let player = AudioPlayerEngine.shared
    private let downloads = DownloadManager.shared

    private var isPlayingThis: Bool {
        player.currentTrack?.id == track.id
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    ArtworkImageView(
                        url: track.highResArtworkURL ?? track.artworkURL,
                        trackId: track.id,
                        cornerRadius: 14
                    )
                    .frame(width: 152, height: 152)

                    if showPublishBadge, let pub = track.publishedText, !pub.isEmpty {
                        Text(pub)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(7)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }

                    ZStack {
                        Circle()
                            .fill(isPlayingThis ? JHColors.accent : Color.black.opacity(0.65))
                            .frame(width: 36, height: 36)
                        Image(systemName: isPlayingThis && player.isPlaying ? "waveform" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(8)
                }
                .frame(width: 152, height: 152)
                .clipped()

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isPlayingThis ? JHColors.accentSecondary : .white)
                        .lineLimit(1)

                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.66))
                        .lineLimit(1)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            }
            .frame(width: 152)
            .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 6)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                player.playNext(track)
                appState.showToast("Playing next")
            } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button {
                player.addToQueue(track)
                appState.showToast("Added to Queue")
            } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
            Button {
                let fav = LibraryRepository.toggleFavorite(track: track, in: modelContext)
                appState.showToast(fav ? "Added to Favorites" : "Removed from Favorites")
            } label: {
                Label("Toggle Favorite", systemImage: "heart")
            }
            Button {
                downloads.download(track: track, modelContext: modelContext)
                appState.showToast("Downloading offline...")
            } label: {
                Label("Download Offline", systemImage: "arrow.down.circle")
            }
            Button {
                appState.trackToAddToPlaylist = track
            } label: {
                Label("Add to Playlist", systemImage: "plus.square.on.square")
            }
        }
    }
}
