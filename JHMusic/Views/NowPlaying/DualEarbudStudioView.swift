import SwiftUI
import SwiftData

struct DualEarbudStudioView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FavoriteTrackEntity.addedAt, order: .reverse) private var favorites: [FavoriteTrackEntity]
    @Query(sort: \PlayHistoryEntity.playedAt, order: .reverse) private var history: [PlayHistoryEntity]
    @Query(sort: \LocalAudioTrackEntity.importedAt, order: .reverse) private var localAudio: [LocalAudioTrackEntity]

    @State private var pickingForLeft: Bool? = nil
    @State private var pickerQuery = ""
    @State private var pickerSearchResults: [Track] = []
    @State private var isSearching = false
    @State private var pickerTab = 0

    private let studio = DualEarbudEngine.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: studio.deckLeft.track?.artworkURL ?? studio.deckRight.track?.artworkURL,
                    trackId: studio.deckLeft.track?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.3
                )

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 16) {
                        outputStatusBanner
                        masterControlBar

                        deckCard(
                            label: studio.channelsSwapped ? "DECK L → RIGHT EAR" : "DECK L → LEFT EAR",
                            earColor: .cyan,
                            deck: studio.deckLeft,
                            isLeft: true
                        )

                        deckCard(
                            label: studio.channelsSwapped ? "DECK R → LEFT EAR" : "DECK R → RIGHT EAR",
                            earColor: .pink,
                            deck: studio.deckRight,
                            isLeft: false
                        )
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Dual Earbud Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { pickingForLeft != nil },
                set: { if !$0 { pickingForLeft = nil } }
            )) {
                deckTrackPickerSheet(isLeft: pickingForLeft ?? true)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            studio.refreshAudioRouteStatus()
        }
    }

    private var outputStatusBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: studio.isStereoEarbudsConnected ? "airpodspro" : "speaker.wave.2.fill")
                .font(.title2)
                .foregroundStyle(studio.isStereoEarbudsConnected ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(studio.isStereoEarbudsConnected ? "Stereo Earbuds Connected" : "Connect Stereo Earbuds / AirPods")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Text("Output: \(studio.connectedOutputName) • Split Left & Right channels simultaneously")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.68))
            }
            Spacer()
        }
        .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 14)
    }

    private var masterControlBar: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.medium()
                studio.toggleMasterPlayPauseBoth()
            } label: {
                let anyPlaying = studio.deckLeft.isPlaying || studio.deckRight.isPlaying
                Label(anyPlaying ? "Pause Both" : "Play Both", systemImage: anyPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button {
                studio.swapChannels()
                appState.showToast(studio.channelsSwapped ? "Swapped: Deck L→Right, Deck R→Left" : "Standard: Deck L→Left, Deck R→Right")
            } label: {
                Label("Swap L ↔ R", systemImage: "arrow.left.arrow.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)
            }
        }
    }

    private func deckCard(label: String, earColor: Color, deck: DualEarbudDeckState, isLeft: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(label)
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(earColor)
                Spacer()
                Button {
                    pickingForLeft = isLeft
                } label: {
                    Label(deck.track == nil ? "Pick Track" : "Change", systemImage: "music.note.list")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(earColor, in: Capsule())
                }
            }

            if let track = deck.track {
                HStack(spacing: 12) {
                    ArtworkImageView(url: track.artworkURL, trackId: track.id, cornerRadius: 10)
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    Spacer()

                    Button {
                        deck.isLooping.toggle()
                        Haptics.selection()
                    } label: {
                        Image(systemName: "repeat.1")
                            .foregroundStyle(deck.isLooping ? earColor : .white.opacity(0.5))
                            .frame(width: 34, height: 34)
                    }

                    Button {
                        Haptics.light()
                        studio.togglePlayPause(isLeft: isLeft)
                    } label: {
                        ZStack {
                            Circle().fill(earColor).frame(width: 42, height: 42)
                            if deck.isLoading {
                                ProgressView().tint(.black).scaleEffect(0.8)
                            } else {
                                Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                                    .foregroundStyle(.black)
                                    .font(.subheadline.weight(.bold))
                            }
                        }
                    }
                }

                if let err = deck.errorMessage {
                    Text(err).font(.caption2).foregroundStyle(.orange)
                }

                // Seek Slider
                Slider(
                    value: Binding(
                        get: { deck.currentTime },
                        set: { studio.seek(isLeft: isLeft, to: $0) }
                    ),
                    in: 0...max(deck.duration, 1)
                )
                .tint(earColor)

                HStack {
                    Text(formatTime(deck.currentTime))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                    Spacer()
                    Text(formatTime(deck.duration))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                }

                // Independent Volume Slider
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").font(.caption2).foregroundStyle(.white.opacity(0.6))
                    Slider(
                        value: Binding(
                            get: { Double(deck.volume) },
                            set: { studio.setVolume(isLeft: isLeft, volume: Float($0)) }
                        ),
                        in: 0...1
                    )
                    .tint(earColor)
                    Image(systemName: "speaker.wave.3.fill").font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
            } else {
                Button {
                    pickingForLeft = isLeft
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(earColor)
                        Text("Tap to load a song for this earbud")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                        Spacer()
                    }
                    .padding(.vertical, 16)
                }
                .buttonStyle(.plain)
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(earColor.opacity(0.35), lineWidth: 1)
        )
    }

    private func deckTrackPickerSheet(isLeft: Bool) -> some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()
                VStack(spacing: 12) {
                    Picker("Source", selection: $pickerTab) {
                        Text("Search").tag(0)
                        Text("Favorites").tag(1)
                        Text("History").tag(2)
                        Text("Local").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    if pickerTab == 0 {
                        HStack {
                            TextField("Search YouTube Music...", text: $pickerQuery)
                                .foregroundStyle(.white)
                                .submitLabel(.search)
                                .onSubmit { runPickerSearch() }
                            Button("Go") { runPickerSearch() }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(JHColors.accentSecondary)
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 16)
                    }

                    ScrollView {
                        LazyVStack(spacing: 6) {
                            let tracks: [Track] = {
                                switch pickerTab {
                                case 0: return pickerSearchResults
                                case 1: return favorites.map { $0.toTrack() }
                                case 2: return history.map { $0.toTrack() }
                                default: return localAudio.map { $0.toTrack() }
                                }
                            }()

                            if isSearching && pickerTab == 0 {
                                ProgressView("Searching...").tint(.white).padding(.top, 24)
                            } else if tracks.isEmpty {
                                Text("No tracks available here yet.")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                                    .padding(.top, 24)
                            } else {
                                ForEach(tracks) { track in
                                    Button {
                                        studio.loadTrack(track, isLeft: isLeft)
                                        pickingForLeft = nil
                                    } label: {
                                        HStack(spacing: 12) {
                                            ArtworkImageView(url: track.artworkURL, trackId: track.id, cornerRadius: 8)
                                                .frame(width: 46, height: 46)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(track.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(track.artist)
                                                    .font(.caption)
                                                    .foregroundStyle(.white.opacity(0.65))
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Image(systemName: "plus.circle.fill")
                                                .foregroundStyle(JHColors.accentSecondary)
                                        }
                                        .padding(10)
                                        .background(JHColors.standardCard, in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 10)
            }
            .navigationTitle(isLeft ? "Select Left Ear Track" : "Select Right Ear Track")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { pickingForLeft = nil }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func runPickerSearch() {
        let q = pickerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        Task {
            let bundle = await InnerTubeClient.shared.search(query: q, filter: .songs)
            pickerSearchResults = bundle.tracks
            isSearching = false
        }
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
