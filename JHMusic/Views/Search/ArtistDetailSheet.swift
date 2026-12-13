import SwiftUI

struct ArtistDetailSheet: View {
    let target: ArtistProfileTarget
    @Environment(\.dismiss) private var dismiss

    @State private var profile: InnerTubeClient.ArtistProfileResult?
    @State private var isLoading = true
    @State private var selectedSection = 0

    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: profile?.artworkURL ?? target.artworkURL,
                    trackId: nil,
                    style: appState.uiThemeStyle,
                    intensity: 0.45
                )

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        ArtworkImageView(url: profile?.artworkURL ?? target.artworkURL, cornerRadius: 72)
                            .frame(width: 144, height: 144)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 2))
                            .shadow(color: .black.opacity(0.45), radius: 18, y: 10)

                        Text(target.name)
                            .font(.title.weight(.bold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        if let profile, !profile.allSongs.isEmpty {
                            HStack(spacing: 12) {
                                Button {
                                    player.playQueue(profile.topSongs.isEmpty ? profile.allSongs : profile.topSongs, startIndex: 0)
                                } label: {
                                    Label("Play Top Songs", systemImage: "play.fill")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.black)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(JHColors.accentGradient, in: Capsule())
                                }

                                Button {
                                    player.playQueue(profile.allSongs, shuffled: true)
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

                            Picker("Artist Section", selection: $selectedSection) {
                                Text("Top Songs").tag(0)
                                Text("Latest Releases").tag(1)
                                Text("All Songs").tag(2)
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal, 16)

                            let activeTracks: [Track] = {
                                switch selectedSection {
                                case 0: return profile.topSongs
                                case 1: return profile.latestReleases
                                default: return profile.allSongs
                                }
                            }()

                            VStack(spacing: 4) {
                                ForEach(activeTracks) { track in
                                    TrackRowView(track: track, showPublishBadge: selectedSection == 1) {
                                        player.play(track: track, in: activeTracks)
                                    }
                                }
                            }
                            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 8)
                            .padding(.horizontal, 16)
                        } else if isLoading {
                            ProgressView("Loading \(target.name)...")
                                .tint(.white)
                                .foregroundStyle(.white.opacity(0.8))
                                .padding(.top, 28)
                        } else {
                            Text("No tracks found for \(target.name).")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.top, 24)
                        }
                    }
                    .padding(.vertical, 20)
                }
            }
            .navigationTitle("Artist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            isLoading = true
            profile = await InnerTubeClient.shared.fetchArtistProfile(
                name: target.name,
                browseId: target.browseId
            )
            isLoading = false
        }
    }
}
