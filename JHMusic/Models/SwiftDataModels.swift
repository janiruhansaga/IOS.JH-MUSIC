import Foundation
import SwiftData

@Model
final class FavoriteTrackEntity {
    var trackId: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double
    var artworkURLString: String?
    var isLocal: Bool
    var localFileName: String?
    var sourceTypeRaw: String
    var addedAt: Date

    init(track: Track, addedAt: Date = Date()) {
        self.trackId = track.id
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.duration = track.duration
        self.artworkURLString = track.artworkURL?.absoluteString
        self.isLocal = track.isLocal
        self.localFileName = track.localFileName
        self.sourceTypeRaw = track.sourceType.rawValue
        self.addedAt = addedAt
    }

    func toTrack() -> Track {
        Track(
            id: trackId,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artworkURL: artworkURLString.flatMap(URL.init(string:)),
            isLocal: isLocal,
            localFileName: localFileName,
            sourceType: TrackSourceType(rawValue: sourceTypeRaw) ?? .youtubeMusic
        )
    }
}

@Model
final class PlayHistoryEntity {
    var entryId: String
    var trackId: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double
    var artworkURLString: String?
    var isLocal: Bool
    var localFileName: String?
    var sourceTypeRaw: String
    var playedAt: Date

    init(track: Track, playedAt: Date = Date()) {
        self.entryId = UUID().uuidString
        self.trackId = track.id
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.duration = track.duration
        self.artworkURLString = track.artworkURL?.absoluteString
        self.isLocal = track.isLocal
        self.localFileName = track.localFileName
        self.sourceTypeRaw = track.sourceType.rawValue
        self.playedAt = playedAt
    }

    func toTrack() -> Track {
        Track(
            id: trackId,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artworkURL: artworkURLString.flatMap(URL.init(string:)),
            isLocal: isLocal,
            localFileName: localFileName,
            sourceType: TrackSourceType(rawValue: sourceTypeRaw) ?? .youtubeMusic
        )
    }
}

@Model
final class DownloadedTrackEntity {
    var trackId: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double
    var artworkURLString: String?
    var localAudioFileName: String
    var localArtworkFileName: String?
    var fileSizeBytes: Int64
    var downloadedAt: Date

    init(
        track: Track,
        localAudioFileName: String,
        localArtworkFileName: String? = nil,
        fileSizeBytes: Int64,
        downloadedAt: Date = Date()
    ) {
        self.trackId = track.id
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.duration = track.duration
        self.artworkURLString = track.artworkURL?.absoluteString
        self.localAudioFileName = localAudioFileName
        self.localArtworkFileName = localArtworkFileName
        self.fileSizeBytes = fileSizeBytes
        self.downloadedAt = downloadedAt
    }

    func toTrack() -> Track {
        Track(
            id: trackId,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artworkURL: artworkURLString.flatMap(URL.init(string:)),
            isLocal: false,
            localFileName: localAudioFileName,
            sourceType: .youtubeMusic
        )
    }
}

@Model
final class LocalAudioTrackEntity {
    var trackId: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double
    var localAudioFileName: String
    var localArtworkFileName: String?
    var fileSizeBytes: Int64
    var importedAt: Date

    init(
        trackId: String = UUID().uuidString,
        title: String,
        artist: String,
        album: String? = nil,
        duration: Double,
        localAudioFileName: String,
        localArtworkFileName: String? = nil,
        fileSizeBytes: Int64,
        importedAt: Date = Date()
    ) {
        self.trackId = trackId
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.localAudioFileName = localAudioFileName
        self.localArtworkFileName = localArtworkFileName
        self.fileSizeBytes = fileSizeBytes
        self.importedAt = importedAt
    }

    func toTrack() -> Track {
        Track(
            id: trackId,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artworkURL: nil,
            isLocal: true,
            localFileName: localAudioFileName,
            sourceType: .localFile
        )
    }
}

@Model
final class PlaylistEntity {
    var playlistId: String
    var name: String
    var details: String
    var isPublic: Bool = false
    var authorName: String = "JH Music Listener"
    var likesCount: Int = 0
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \PlaylistTrackEntry.playlist)
    var entries: [PlaylistTrackEntry] = []

    init(
        playlistId: String = UUID().uuidString,
        name: String,
        details: String = "",
        isPublic: Bool = false,
        authorName: String = "JH Music Listener",
        likesCount: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.playlistId = playlistId
        self.name = name
        self.details = details
        self.isPublic = isPublic
        self.authorName = authorName
        self.likesCount = likesCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var sortedTracks: [Track] {
        entries.sorted { $0.orderIndex < $1.orderIndex }.map { $0.toTrack() }
    }
}

@Model
final class PlaylistTrackEntry {
    var entryId: String
    var trackId: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double
    var artworkURLString: String?
    var isLocal: Bool
    var localFileName: String?
    var sourceTypeRaw: String
    var orderIndex: Int
    var addedAt: Date
    var playlist: PlaylistEntity?

    init(track: Track, orderIndex: Int, playlist: PlaylistEntity? = nil, addedAt: Date = Date()) {
        self.entryId = UUID().uuidString
        self.trackId = track.id
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.duration = track.duration
        self.artworkURLString = track.artworkURL?.absoluteString
        self.isLocal = track.isLocal
        self.localFileName = track.localFileName
        self.sourceTypeRaw = track.sourceType.rawValue
        self.orderIndex = orderIndex
        self.addedAt = addedAt
        self.playlist = playlist
    }

    func toTrack() -> Track {
        Track(
            id: trackId,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artworkURL: artworkURLString.flatMap(URL.init(string:)),
            isLocal: isLocal,
            localFileName: localFileName,
            sourceType: TrackSourceType(rawValue: sourceTypeRaw) ?? .youtubeMusic
        )
    }
}

@Model
final class SearchHistoryEntity {
    var query: String
    var searchedAt: Date

    init(query: String, searchedAt: Date = Date()) {
        self.query = query
        self.searchedAt = searchedAt
    }
}

@Model
final class RecentStopEntity {
    var stopId: String
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var lastUsedAt: Date

    init(destination: CommuteDestination, lastUsedAt: Date = Date()) {
        self.stopId = destination.id
        self.name = destination.name
        self.subtitle = destination.subtitle
        self.latitude = destination.latitude
        self.longitude = destination.longitude
        self.lastUsedAt = lastUsedAt
    }

    func toDestination() -> CommuteDestination {
        CommuteDestination(
            id: stopId,
            name: name,
            subtitle: subtitle,
            latitude: latitude,
            longitude: longitude
        )
    }
}

@Model
final class ListeningStatEntity {
    var statId: String
    var trackId: String
    var title: String
    var artist: String
    var artworkURLString: String?
    var listenedSeconds: Double
    var playCount: Int
    var lastPlayedAt: Date
    var lastPlayedHour: Int

    init(
        track: Track,
        listenedSeconds: Double = 0,
        playCount: Int = 1,
        lastPlayedAt: Date = Date()
    ) {
        self.statId = UUID().uuidString
        self.trackId = track.id
        self.title = track.title
        self.artist = track.artist
        self.artworkURLString = track.artworkURL?.absoluteString
        self.listenedSeconds = listenedSeconds
        self.playCount = playCount
        self.lastPlayedAt = lastPlayedAt
        self.lastPlayedHour = Calendar.current.component(.hour, from: lastPlayedAt)
    }
}
