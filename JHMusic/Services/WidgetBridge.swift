import Foundation
import UIKit
#if canImport(WidgetKit)
import WidgetKit
#endif

struct JHWidgetSnapshot: Codable, Sendable {
    let trackId: String
    let title: String
    let artist: String
    let isPlaying: Bool
    let activeLyric: String?
    let updatedAt: Date
}

/// Bridges playback metadata, artwork thumbnail, and live active synced lyric line to the WidgetKit Home & Lock Screen Widget.
@MainActor
final class WidgetBridge {
    static let shared = WidgetBridge()

    static let appGroupID = "group.com.jhmusic.ios"
    static let snapshotKey = "jh_widget_now_playing_snapshot"

    private var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroupID) ?? .standard
    }

    private var sharedArtworkURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID)?
            .appendingPathComponent("widget_artwork.jpg")
    }

    private init() {}

    func updateSnapshot(
        track: Track?,
        isPlaying: Bool,
        activeLyric: String?,
        artworkImage: UIImage?
    ) {
        if let track {
            let snap = JHWidgetSnapshot(
                trackId: track.id,
                title: track.title,
                artist: track.artist,
                isPlaying: isPlaying,
                activeLyric: activeLyric,
                updatedAt: Date()
            )
            if let data = try? JSONEncoder().encode(snap) {
                sharedDefaults.set(data, forKey: Self.snapshotKey)
            }
            if let img = artworkImage,
               let jpeg = img.jpegData(compressionQuality: 0.72),
               let artURL = sharedArtworkURL {
                try? jpeg.write(to: artURL, options: [.atomic])
            }
        } else {
            sharedDefaults.removeObject(forKey: Self.snapshotKey)
        }

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
