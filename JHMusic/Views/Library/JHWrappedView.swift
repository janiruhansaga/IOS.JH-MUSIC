import SwiftUI
import SwiftData
import UIKit

struct JHWrappedView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ListeningStatEntity.listenedSeconds, order: .reverse)
    private var stats: [ListeningStatEntity]
    @Query(sort: \PlayHistoryEntity.playedAt, order: .reverse)
    private var history: [PlayHistoryEntity]

    @State private var renderedStoryImage: UIImage?
    private let appState = AppState.shared

    private var totalMinutes: Int {
        let totalSecs = stats.reduce(0.0) { $0 + $1.listenedSeconds }
        return max(Int((totalSecs / 60.0).rounded()), history.count * 3)
    }

    private var topArtists: [(name: String, minutes: Int)] {
        var bucket: [String: Double] = [:]
        for s in stats {
            bucket[s.artist, default: 0] += max(s.listenedSeconds, Double(s.playCount) * 180)
        }
        if bucket.isEmpty {
            for h in history {
                bucket[h.artist, default: 0] += 180
            }
        }
        return bucket
            .map { (name: $0.key, minutes: max(1, Int($0.value / 60.0))) }
            .sorted { $0.minutes > $1.minutes }
            .prefix(5)
            .map { $0 }
    }

    private var topSongs: [(title: String, artist: String, plays: Int, artworkURL: URL?)] {
        if !stats.isEmpty {
            return stats.prefix(5).map {
                ($0.title, $0.artist, max(1, $0.playCount), $0.artworkURLString.flatMap(URL.init(string:)))
            }
        }
        return history.prefix(5).map {
            ($0.title, $0.artist, 1, $0.artworkURLString.flatMap(URL.init(string:)))
        }
    }

    private var peakHourLabel: String {
        var counts = [Int: Int]()
        for s in stats { counts[s.lastPlayedHour, default: 0] += s.playCount }
        let peak = counts.max(by: { $0.value < $1.value })?.key ?? 20
        switch peak {
        case 5..<12: return "Morning Listener"
        case 12..<17: return "Afternoon Cruiser"
        case 17..<22: return "Evening Vibing"
        default: return "Midnight Owl"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        wrappedStoryCard
                            .shadow(color: JHColors.accent.opacity(0.35), radius: 22, y: 10)

                        if let img = renderedStoryImage {
                            ShareLink(
                                item: Image(uiImage: img),
                                preview: SharePreview("My JH Music Wrapped", image: Image(uiImage: img))
                            ) {
                                Label("Share Story Card", systemImage: "square.and.arrow.up")
                                    .font(.headline)
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 50)
                                    .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }

                        if !topSongs.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Your Top Tracks")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                ForEach(Array(topSongs.enumerated()), id: \.offset) { idx, song in
                                    HStack(spacing: 12) {
                                        Text("#\(idx + 1)")
                                            .font(.headline.monospacedDigit())
                                            .foregroundStyle(JHColors.accentSecondary)
                                            .frame(width: 28)
                                        ArtworkImageView(url: song.artworkURL, cornerRadius: 8)
                                            .frame(width: 44, height: 44)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(song.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(song.artist)
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.65))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text("\(song.plays) plays")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
                        }

                        if !topArtists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Top Artists")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                ForEach(Array(topArtists.enumerated()), id: \.offset) { idx, artist in
                                    HStack {
                                        Text("#\(idx + 1)")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(JHColors.accentWarm)
                                            .frame(width: 28, alignment: .leading)
                                        Text(artist.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text("\(artist.minutes) min")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(JHColors.accentSecondary)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("JH Wrapped")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                renderStoryCard()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var wrappedStoryCard: some View {
        let year = Calendar.current.component(.year, from: Date())
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("JH MUSIC WRAPPED \(String(year))", systemImage: "sparkles")
                    .font(.caption.weight(.black))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(peakHourLabel)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.32), in: Capsule())
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("\(totalMinutes)")
                    .font(.system(size: 56, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text("Minutes Listened on JH Music")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
            }

            Divider().background(Color.white.opacity(0.3))

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TOP ARTIST")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(topArtists.first?.name ?? "Start Listening!")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("TOP TRACK")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(topSongs.first?.title ?? "Play a song")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(22)
        .background(
            LinearGradient(
                colors: [
                    appState.colorPalette.primaryColor,
                    appState.colorPalette.secondaryColor.opacity(0.85),
                    Color(red: 0.08, green: 0.08, blue: 0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.32), lineWidth: 1.2)
        )
    }

    @MainActor
    private func renderStoryCard() {
        let renderer = ImageRenderer(content: wrappedStoryCard.frame(width: 360).padding(16).background(JHColors.baseBackground))
        renderer.scale = 3.0
        renderedStoryImage = renderer.uiImage
    }
}
