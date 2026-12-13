import SwiftUI
import SwiftData

struct SearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SearchHistoryEntity.searchedAt, order: .reverse)
    private var searchHistory: [SearchHistoryEntity]

    @State private var viewModel = SearchViewModel()
    @FocusState private var isSearchFocused: Bool
    @State private var selectedBrowseItem: BrowseTarget?

    private let appState = AppState.shared
    private let player = AudioPlayerEngine.shared

    struct BrowseTarget: Identifiable {
        let id: String
        let title: String
        let subtitle: String?
        let artworkURL: URL?
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.25
                )

                VStack(spacing: 12) {
                    searchBarHeader
                    filterChipsBar

                    ScrollView(.vertical, showsIndicators: false) {
                        ScrollDockCollapseObserver(coordinateSpaceName: "searchScroll")
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if !viewModel.suggestions.isEmpty && isSearchFocused {
                                suggestionsSection
                            } else if !viewModel.hasSearched {
                                historySection
                            } else if viewModel.isSearching {
                                searchLoadingView
                            } else if let err = viewModel.errorMessage {
                                emptyStateView(message: err)
                            } else {
                                resultsSection
                            }
                        }
                        .padding(.bottom, player.currentTrack == nil ? 96 : 168)
                    }
                    .coordinateSpace(name: "searchScroll")
                }
                .padding(.top, 8)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedBrowseItem) { target in
                BrowseTracksSheet(
                    browseId: target.id,
                    title: target.title,
                    subtitle: target.subtitle,
                    artworkURL: target.artworkURL
                )
            }
        }
        .onChange(of: appState.shouldFocusSearch) { _, shouldFocus in
            if shouldFocus {
                isSearchFocused = true
                appState.shouldFocusSearch = false
            }
        }
    }

    // MARK: - Search Input Bar

    private var searchBarHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Search")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.65))

                TextField("Songs, latest drops, videos, artists...", text: $viewModel.query)
                    .foregroundStyle(.white)
                    .tint(JHColors.accentSecondary)
                    .focused($isSearchFocused)
                    .submitLabel(.search)
                    .onChange(of: viewModel.query) { _, newValue in
                        viewModel.onQueryChanged(newValue)
                    }
                    .onSubmit {
                        isSearchFocused = false
                        viewModel.executeSearch(modelContext: modelContext)
                    }

                if !viewModel.query.isEmpty {
                    Button {
                        viewModel.query = ""
                        viewModel.onQueryChanged("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .accessibilityLabel("Clear search text")
                }

                Button {
                    isSearchFocused = false
                    Haptics.medium()
                    appState.isMicFinderPresented = true
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(JHColors.accentSecondary)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel("Mic Song Finder")
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Filter Chips (Songs, Latest, Videos, Albums, Artists)

    private var filterChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchFilter.allCases) { filter in
                    let isSelected = viewModel.selectedFilter == filter
                    Button {
                        isSearchFocused = false
                        viewModel.selectFilter(filter, modelContext: modelContext)
                    } label: {
                        HStack(spacing: 5) {
                            if filter == .latest {
                                Image(systemName: "clock.badge.checkmark")
                                    .font(.caption.weight(.semibold))
                            }
                            Text(filter.rawValue)
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? .black : .white.opacity(0.9))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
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

    // MARK: - Live Search Suggestions

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(viewModel.suggestions, id: \.self) { suggestion in
                Button {
                    isSearchFocused = false
                    viewModel.executeSearch(modelContext: modelContext, overrideQuery: suggestion)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(JHColors.accentSecondary)
                        Text(suggestion)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "arrow.up.left")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .padding(.vertical, 11)
                    .padding(.horizontal, 12)
                }
                .buttonStyle(.plain)
            }
        }
        .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 6)
        .padding(.horizontal, 16)
    }

    // MARK: - Local Search History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !searchHistory.isEmpty {
                HStack {
                    Text("Recent Searches")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Clear All") {
                        for item in searchHistory {
                            modelContext.delete(item)
                        }
                        try? modelContext.save()
                        Haptics.light()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(JHColors.accentWarm)
                }
                .padding(.horizontal, 16)

                VStack(spacing: 2) {
                    ForEach(searchHistory) { item in
                        HStack(spacing: 12) {
                            Button {
                                isSearchFocused = false
                                viewModel.executeSearch(modelContext: modelContext, overrideQuery: item.query)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundStyle(.white.opacity(0.55))
                                    Text(item.query)
                                        .font(.subheadline)
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                modelContext.delete(item)
                                try? modelContext.save()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.5))
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("Delete \(item.query) from history")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                }
                .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 6)
                .padding(.horizontal, 16)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 40))
                        .foregroundStyle(JHColors.accentSecondary.opacity(0.8))
                    Text("Search Live YouTube Music")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Use the \"Latest\" chip to discover songs uploaded hours ago with publish timestamps.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 28)
                .padding(.horizontal, 16)
                .padding(.top, 20)
            }
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private var resultsSection: some View {
        switch viewModel.selectedFilter {
        case .all:
            if !viewModel.results.artists.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(viewModel.results.artists.prefix(6)) { artist in
                            Button {
                                appState.openArtistProfile(name: artist.name, browseId: artist.id, artworkURL: artist.artworkURL)
                            } label: {
                                VStack(spacing: 6) {
                                    ArtworkImageView(url: artist.artworkURL, cornerRadius: 32)
                                        .frame(width: 64, height: 64)
                                        .clipShape(Circle())
                                    Text(artist.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .frame(width: 78)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            if !viewModel.results.tracks.isEmpty {
                VStack(spacing: 4) {
                    ForEach(viewModel.results.tracks) { track in
                        TrackRowView(track: track, showPublishBadge: true) {
                            player.play(track: track, in: viewModel.results.tracks)
                        }
                    }
                }
                .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
                .padding(.horizontal, 16)
            }

        case .songs, .latest, .videos:
            VStack(spacing: 4) {
                ForEach(viewModel.results.tracks) { track in
                    TrackRowView(
                        track: track,
                        showPublishBadge: viewModel.selectedFilter == .latest || viewModel.selectedFilter == .songs
                    ) {
                        player.play(track: track, in: viewModel.results.tracks)
                    }
                }
            }
            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
            .padding(.horizontal, 16)

        case .albums:
            VStack(spacing: 8) {
                ForEach(viewModel.results.albums) { album in
                    Button {
                        selectedBrowseItem = BrowseTarget(
                            id: album.id,
                            title: album.title,
                            subtitle: [album.artist, album.year].compactMap { $0 }.joined(separator: " • "),
                            artworkURL: album.artworkURL
                        )
                    } label: {
                        HStack(spacing: 14) {
                            ArtworkImageView(url: album.artworkURL, cornerRadius: 12)
                                .frame(width: 60, height: 60)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(album.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text([album.artist, album.year].compactMap { $0 }.joined(separator: " • "))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.68))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .padding(10)
                        .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

        case .artists:
            VStack(spacing: 8) {
                ForEach(viewModel.results.artists) { artist in
                    Button {
                        appState.openArtistProfile(
                            name: artist.name,
                            browseId: artist.id,
                            artworkURL: artist.artworkURL
                        )
                    } label: {
                        HStack(spacing: 14) {
                            ArtworkImageView(url: artist.artworkURL, cornerRadius: 30)
                                .frame(width: 58, height: 58)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                if let sub = artist.subscribersText {
                                    Text(sub)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .padding(10)
                        .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var searchLoadingView: some View {
        VStack(spacing: 10) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(spacing: 12) {
                    ShimmerPlaceholder().frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 8) {
                        ShimmerPlaceholder().frame(height: 15)
                        ShimmerPlaceholder().frame(width: 140, height: 12)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func emptyStateView(message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.5))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 28)
        .padding(.horizontal, 16)
    }
}

/// Drill-down sheet for Albums and Artists discovered via live InnerTube search.
struct BrowseTracksSheet: View {
    let browseId: String
    let title: String
    let subtitle: String?
    let artworkURL: URL?

    @Environment(\.dismiss) private var dismiss
    @State private var tracks: [Track] = []
    @State private var isLoading = true

    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: artworkURL,
                    trackId: nil,
                    style: appState.uiThemeStyle,
                    intensity: 0.42
                )

                ScrollView {
                    VStack(spacing: 18) {
                        ArtworkImageView(url: artworkURL, cornerRadius: 20)
                            .frame(width: 170, height: 170)
                            .shadow(color: .black.opacity(0.45), radius: 18, y: 10)

                        VStack(spacing: 4) {
                            Text(title)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            if let subtitle {
                                Text(subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }

                        if !tracks.isEmpty {
                            HStack(spacing: 12) {
                                Button {
                                    player.playQueue(tracks, startIndex: 0)
                                } label: {
                                    Label("Play All", systemImage: "play.fill")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.black)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(JHColors.accentGradient, in: Capsule())
                                }

                                Button {
                                    player.playQueue(tracks, shuffled: true)
                                } label: {
                                    Label("Shuffle", systemImage: "shuffle")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle)
                                }
                            }
                            .padding(.horizontal, 16)
                        }

                        if isLoading {
                            ProgressView("Loading tracks...")
                                .tint(.white)
                                .foregroundStyle(.white.opacity(0.8))
                                .padding(.top, 24)
                        } else if tracks.isEmpty {
                            Text("No playable tracks found.")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.top, 24)
                        } else {
                            VStack(spacing: 4) {
                                ForEach(tracks) { track in
                                    TrackRowView(track: track) {
                                        player.play(track: track, in: tracks)
                                    }
                                }
                            }
                            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.vertical, 20)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
        .task {
            let fetched = await InnerTubeClient.shared.fetchBrowseTracks(browseId: browseId)
            tracks = fetched.tracks
            isLoading = false
        }
    }
}
