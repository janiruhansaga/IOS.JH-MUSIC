import Foundation
import SwiftData
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

enum CloudSyncState: Equatable {
    case guestLocalOnly
    case idle
    case syncing
    case synced(Date)
    case error(String)

    var label: String {
        switch self {
        case .guestLocalOnly: return "Guest Mode • Local SwiftData Only"
        case .idle: return "Cloud Sync Ready"
        case .syncing: return "Syncing with Cloud Firestore..."
        case .synced(let date):
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .abbreviated
            return "Synced \(formatter.localizedString(for: date, relativeTo: Date()))"
        case .error(let msg): return "Sync Issue: \(msg)"
        }
    }
}

@MainActor
@Observable
final class CloudSyncService {
    static let shared = CloudSyncService()

    var syncState: CloudSyncState = .guestLocalOnly

    private init() {}

    /// Synchronizes Favorites and Custom Playlists with Cloud Firestore.
    /// Strictly makes ZERO Firestore calls in Guest Mode.
    func syncNow(modelContext: ModelContext) async {
        guard AuthService.shared.isSignedIn, let user = AuthService.shared.currentUser else {
            syncState = .guestLocalOnly
            return
        }

        #if canImport(FirebaseFirestore)
        guard AuthService.shared.isFirebaseConfigured else {
            syncState = .idle
            return
        }

        syncState = .syncing
        let db = Firestore.firestore()
        let userDoc = db.collection("users").document(user.uid)

        do {
            // 1. Push & merge local Favorites -> Firestore
            let localFavorites = (try? modelContext.fetch(FetchDescriptor<FavoriteTrackEntity>())) ?? []
            let favCollection = userDoc.collection("favorites")

            for fav in localFavorites {
                let payload: [String: Any] = [
                    "trackId": fav.trackId,
                    "title": fav.title,
                    "artist": fav.artist,
                    "album": fav.album ?? "",
                    "duration": fav.duration,
                    "artworkURLString": fav.artworkURLString ?? "",
                    "addedAt": Timestamp(date: fav.addedAt)
                ]
                try await favCollection.document(fav.trackId).setData(payload, merge: true)
            }

            // Pull remote Favorites not yet in SwiftData
            let remoteFavs = try await favCollection.getDocuments()
            let localFavIDs = Set(localFavorites.map(\.trackId))
            for doc in remoteFavs.documents {
                let data = doc.data()
                guard let trackId = data["trackId"] as? String, !localFavIDs.contains(trackId) else { continue }
                let track = Track(
                    id: trackId,
                    title: (data["title"] as? String) ?? "Unknown",
                    artist: (data["artist"] as? String) ?? "Unknown",
                    album: (data["album"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    duration: (data["duration"] as? Double) ?? 0,
                    artworkURL: (data["artworkURLString"] as? String).flatMap(URL.init(string:))
                )
                modelContext.insert(FavoriteTrackEntity(track: track))
            }

            // 2. Push & merge Custom Playlists -> Firestore
            let localPlaylists = (try? modelContext.fetch(FetchDescriptor<PlaylistEntity>())) ?? []
            let playlistCol = userDoc.collection("playlists")

            for playlist in localPlaylists {
                let tracksData: [[String: Any]] = playlist.sortedTracks.map { t in
                    [
                        "id": t.id,
                        "title": t.title,
                        "artist": t.artist,
                        "album": t.album ?? "",
                        "duration": t.duration,
                        "artworkURLString": t.artworkURL?.absoluteString ?? ""
                    ]
                }
                let payload: [String: Any] = [
                    "playlistId": playlist.playlistId,
                    "name": playlist.name,
                    "details": playlist.details,
                    "updatedAt": Timestamp(date: playlist.updatedAt),
                    "tracks": tracksData
                ]
                try await playlistCol.document(playlist.playlistId).setData(payload, merge: true)
            }

            // Pull remote Playlists not yet in SwiftData
            let remotePlaylists = try await playlistCol.getDocuments()
            let localPlaylistIDs = Set(localPlaylists.map(\.playlistId))
            for doc in remotePlaylists.documents {
                let data = doc.data()
                guard let pid = data["playlistId"] as? String, !localPlaylistIDs.contains(pid) else { continue }
                let newPlaylist = PlaylistEntity(
                    playlistId: pid,
                    name: (data["name"] as? String) ?? "Synced Playlist",
                    details: (data["details"] as? String) ?? ""
                )
                modelContext.insert(newPlaylist)
                if let rawTracks = data["tracks"] as? [[String: Any]] {
                    for (idx, item) in rawTracks.enumerated() {
                        guard let tid = item["id"] as? String else { continue }
                        let t = Track(
                            id: tid,
                            title: (item["title"] as? String) ?? "Unknown",
                            artist: (item["artist"] as? String) ?? "Unknown",
                            album: (item["album"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                            duration: (item["duration"] as? Double) ?? 0,
                            artworkURL: (item["artworkURLString"] as? String).flatMap(URL.init(string:))
                        )
                        let entry = PlaylistTrackEntry(track: t, orderIndex: idx, playlist: newPlaylist)
                        modelContext.insert(entry)
                    }
                }
            }

            try? modelContext.save()
            syncState = .synced(Date())
        } catch {
            syncState = .error(error.localizedDescription)
        }
        #else
        syncState = .synced(Date())
        #endif
    }
}
