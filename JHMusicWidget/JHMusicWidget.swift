import WidgetKit
import SwiftUI
import AppIntents

struct WidgetNowPlayingData: Codable {
    let trackId: String
    let title: String
    let artist: String
    let isPlaying: Bool
    let activeLyric: String?
    let updatedAt: Date
}

struct JHMusicWidgetEntry: TimelineEntry {
    let date: Date
    let data: WidgetNowPlayingData?
    let artwork: UIImage?
}

struct JHMusicTimelineProvider: TimelineProvider {
    private let appGroupID = "group.com.jhmusic.ios"
    private let snapshotKey = "jh_widget_now_playing_snapshot"

    func placeholder(in context: Context) -> JHMusicWidgetEntry {
        JHMusicWidgetEntry(
            date: Date(),
            data: WidgetNowPlayingData(
                trackId: "",
                title: "JH Music",
                artist: "Tap to start listening",
                isPlaying: false,
                activeLyric: "Synced lyrics appear live here...",
                updatedAt: Date()
            ),
            artwork: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (JHMusicWidgetEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<JHMusicWidgetEntry>) -> Void) {
        let entry = loadEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadEntry() -> JHMusicWidgetEntry {
        let defaults = UserDefaults(suiteName: appGroupID) ?? .standard
        var parsed: WidgetNowPlayingData? = nil
        if let raw = defaults.data(forKey: snapshotKey) {
            parsed = try? JSONDecoder().decode(WidgetNowPlayingData.self, from: raw)
        }
        var image: UIImage? = nil
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let artURL = container.appendingPathComponent("widget_artwork.jpg")
            if let imgData = try? Data(contentsOf: artURL) {
                image = UIImage(data: imgData)
            }
        }
        return JHMusicWidgetEntry(date: Date(), data: parsed, artwork: image)
    }
}

struct JHMusicWidgetCommandIntent: AppIntent {
    static var title: LocalizedStringResource = "Control JH Music Playback"
    @Parameter(title: "Action") var action: String

    init() { self.action = "toggle" }
    init(action: String) { self.action = action }

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults(suiteName: "group.com.jhmusic.ios") ?? .standard
        defaults.set(action, forKey: "jh_widget_pending_command")
        return .result()
    }
}

struct JHMusicWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: JHMusicWidgetEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.data?.title ?? "JH Music")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Text(entry.data?.activeLyric ?? entry.data?.artist ?? "Open to stream")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Group {
                        if let uiImg = entry.artwork {
                            Image(uiImage: uiImg)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            LinearGradient(
                                colors: [Color.purple, Color.cyan],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                        }
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.data?.title ?? "JH Music")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(entry.data?.artist ?? "Tap to listen")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    Spacer()
                }

                if let lyric = entry.data?.activeLyric, !lyric.isEmpty {
                    Text("“\(lyric)”")
                        .font(.caption2.italic())
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                }

                HStack(spacing: 20) {
                    Button(intent: JHMusicWidgetCommandIntent(action: "prev")) {
                        Image(systemName: "backward.fill")
                    }
                    Button(intent: JHMusicWidgetCommandIntent(action: "toggle")) {
                        Image(systemName: (entry.data?.isPlaying == true) ? "pause.fill" : "play.fill")
                    }
                    Button(intent: JHMusicWidgetCommandIntent(action: "next")) {
                        Image(systemName: "forward.fill")
                    }
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .buttonStyle(.plain)
            }
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.09, blue: 0.16), Color(red: 0.18, green: 0.13, blue: 0.34)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }
}

@main
struct JHMusicWidgetBundle: WidgetBundle {
    var body: some Widget {
        JHMusicNowPlayingWidget()
    }
}

struct JHMusicNowPlayingWidget: Widget {
    let kind: String = "JHMusicNowPlayingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: JHMusicTimelineProvider()) { entry in
            JHMusicWidgetView(entry: entry)
        }
        .configurationDisplayName("JH Music Player")
        .description("Live album art, synced lyrics, and quick playback controls on your Home & Lock Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
