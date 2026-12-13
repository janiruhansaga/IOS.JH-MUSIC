import Foundation

enum TrackSourceType: String, Codable, Sendable {
    case youtubeMusic
    case youtubeVideo
    case localFile
}

struct Track: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var title: String
    var artist: String
    var album: String?
    var duration: TimeInterval
    var artworkURL: URL?
    var isLocal: Bool
    var localFileName: String?
    var publishedText: String?
    var sourceType: TrackSourceType

    init(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval = 0,
        artworkURL: URL? = nil,
        isLocal: Bool = false,
        localFileName: String? = nil,
        publishedText: String? = nil,
        sourceType: TrackSourceType = .youtubeMusic
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkURL = artworkURL
        self.isLocal = isLocal
        self.localFileName = localFileName
        self.publishedText = publishedText
        self.sourceType = sourceType
    }

    var shareURL: URL? {
        guard !isLocal else { return nil }
        return URL(string: "https://music.youtube.com/watch?v=\(id)")
    }

    var formattedDuration: String {
        guard duration > 0 && duration.isFinite else { return "" }
        let totalSeconds = Int(duration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    var highResArtworkURL: URL? {
        guard let url = artworkURL else { return nil }
        let str = url.absoluteString
        if str.contains("lh3.googleusercontent.com") || str.contains("yt3.ggpht.com") {
            let pattern = "=w\\d+-h\\d+[^&]*"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(str.startIndex..<str.endIndex, in: str)
                let replaced = regex.stringByReplacingMatches(
                    in: str,
                    range: range,
                    withTemplate: "=w600-h600-l90-rj"
                )
                return URL(string: replaced) ?? url
            }
        }
        return url
    }
}

struct HomeShelf: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let tracks: [Track]
    let style: ShelfDisplayStyle

    enum ShelfDisplayStyle: Hashable, Sendable {
        case horizontalCards
        case compactList
        case featuredDrops
    }
}

enum MoodChip: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case newReleases = "New Releases"
    case sinhala = "Sinhala"
    case christmas = "Christmas"
    case tamil = "Tamil"
    case hindi = "Hindi"
    case chill = "Chill"
    case lofi = "Lo-Fi"
    case workout = "Workout"
    case party = "Party"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .all: return "sparkles"
        case .newReleases: return "flame.fill"
        case .sinhala: return "music.note.list"
        case .christmas: return "snowflake"
        case .tamil: return "guitars.fill"
        case .hindi: return "music.mic"
        case .chill: return "wind"
        case .lofi: return "headphones"
        case .workout: return "figure.run"
        case .party: return "party.popper.fill"
        }
    }

    var searchQuery: String {
        let year = Calendar.current.component(.year, from: Date())
        switch self {
        case .all: return "top songs \(year)"
        case .newReleases: return "new music releases \(year) official audio"
        case .sinhala: return "sinhala new songs \(year) official"
        case .christmas: return "christmas songs hits"
        case .tamil: return "tamil new hit songs \(year)"
        case .hindi: return "hindi bollywood new songs \(year)"
        case .chill: return "chill acoustic indie vibes music"
        case .lofi: return "lofi chill beats study music"
        case .workout: return "workout gym hype music mix"
        case .party: return "party dance club hits \(year)"
        }
    }
}

enum SearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case songs = "Songs"
    case latest = "Latest"
    case videos = "Videos/Audio"
    case artists = "Artists"
    case albums = "Albums"

    var id: String { rawValue }
}

struct AlbumItem: Identifiable, Hashable, Sendable {
    let id: String // browseId
    let title: String
    let artist: String
    let year: String?
    let artworkURL: URL?
}

struct ArtistItem: Identifiable, Hashable, Sendable {
    let id: String // browseId
    let name: String
    let subscribersText: String?
    let artworkURL: URL?
}

struct SearchResultsBundle: Sendable {
    var tracks: [Track] = []
    var albums: [AlbumItem] = []
    var artists: [ArtistItem] = []
}

enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var systemImage: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .off: return "Repeat Off"
        case .all: return "Repeat All"
        case .one: return "Repeat One"
        }
    }
}
