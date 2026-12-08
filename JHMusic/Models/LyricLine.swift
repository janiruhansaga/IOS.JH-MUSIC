import Foundation

struct LyricLine: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let timestamp: TimeInterval
    let text: String

    init(id: UUID = UUID(), timestamp: TimeInterval, text: String) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
    }

    var formattedTimestamp: String {
        let minutes = Int(timestamp) / 60
        let seconds = Int(timestamp) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

enum LyricsSource: String, Codable, Sendable {
    case lrclibSynced = "LRCLIB Synced"
    case lrclibPlain = "LRCLIB Plain"
    case localLRC = "Imported .lrc"
}

struct LyricsResult: Equatable, Sendable {
    let syncedLines: [LyricLine]
    let plainLyrics: String?
    let source: LyricsSource

    var isSynced: Bool { !syncedLines.isEmpty }
}
