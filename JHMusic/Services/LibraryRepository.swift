import Foundation
import SwiftData

enum LibraryRepository {
    @MainActor
    static func isFavorite(trackId: String, in context: ModelContext) -> Bool {
        let descriptor = FetchDescriptor<FavoriteTrackEntity>(
            predicate: #Predicate { $0.trackId == trackId }
        )
        let count = (try? context.fetchCount(descriptor)) ?? 0
        return count > 0
    }

    @MainActor
    @discardableResult
    static func toggleFavorite(track: Track, in context: ModelContext) -> Bool {
        let trackId = track.id
        let descriptor = FetchDescriptor<FavoriteTrackEntity>(
            predicate: #Predicate { $0.trackId == trackId }
        )
        if let existing = try? context.fetch(descriptor), !existing.isEmpty {
            for item in existing {
                context.delete(item)
            }
            try? context.save()
            Haptics.light()
            triggerSyncIfSignedIn(context: context)
            return false
        } else {
            context.insert(FavoriteTrackEntity(track: track))
            try? context.save()
            Haptics.success()
            triggerSyncIfSignedIn(context: context)
            return true
        }
    }

    @MainActor
    static func recordPlayHistory(track: Track, in context: ModelContext) {
        let trackId = track.id
        let descriptor = FetchDescriptor<PlayHistoryEntity>(
            predicate: #Predicate { $0.trackId == trackId }
        )
        if let existing = try? context.fetch(descriptor) {
            for item in existing {
                context.delete(item)
            }
        }
        context.insert(PlayHistoryEntity(track: track, playedAt: Date()))
        try? context.save()
    }

    @MainActor
    static func mostRecentOnlineTrack(in context: ModelContext) -> Track? {
        var descriptor = FetchDescriptor<PlayHistoryEntity>(
            predicate: #Predicate { $0.isLocal == false },
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.toTrack()
    }

    @MainActor
    static func clearHistory(in context: ModelContext) {
        let items = (try? context.fetch(FetchDescriptor<PlayHistoryEntity>())) ?? []
        for item in items {
            context.delete(item)
        }
        try? context.save()
    }

    @MainActor
    @discardableResult
    static func createPlaylist(
        name: String,
        details: String = "",
        initialTracks: [Track] = [],
        in context: ModelContext
    ) -> PlaylistEntity {
        let playlist = PlaylistEntity(name: name, details: details)
        context.insert(playlist)
        for (idx, track) in initialTracks.enumerated() {
            let entry = PlaylistTrackEntry(track: track, orderIndex: idx, playlist: playlist)
            context.insert(entry)
        }
        try? context.save()
        triggerSyncIfSignedIn(context: context)
        return playlist
    }

    @MainActor
    static func addTrack(_ track: Track, to playlist: PlaylistEntity, in context: ModelContext) {
        let alreadyExists = playlist.entries.contains(where: { $0.trackId == track.id })
        guard !alreadyExists else { return }
        let nextIndex = (playlist.entries.map(\.orderIndex).max() ?? -1) + 1
        let entry = PlaylistTrackEntry(track: track, orderIndex: nextIndex, playlist: playlist)
        context.insert(entry)
        playlist.updatedAt = Date()
        try? context.save()
        Haptics.success()
        triggerSyncIfSignedIn(context: context)
    }

    @MainActor
    static func removeEntry(_ entry: PlaylistTrackEntry, from playlist: PlaylistEntity, in context: ModelContext) {
        context.delete(entry)
        playlist.updatedAt = Date()
        try? context.save()
        triggerSyncIfSignedIn(context: context)
    }

    @MainActor
    static func saveSearchQuery(_ query: String, in context: ModelContext) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let descriptor = FetchDescriptor<SearchHistoryEntity>(
            predicate: #Predicate { $0.query == trimmed }
        )
        if let existing = try? context.fetch(descriptor) {
            for item in existing { context.delete(item) }
        }
        context.insert(SearchHistoryEntity(query: trimmed, searchedAt: Date()))
        try? context.save()
    }

    @MainActor
    static func saveRecentStop(_ destination: CommuteDestination, in context: ModelContext) {
        let stopId = destination.id
        let descriptor = FetchDescriptor<RecentStopEntity>(
            predicate: #Predicate { $0.stopId == stopId }
        )
        if let existing = try? context.fetch(descriptor) {
            for item in existing { context.delete(item) }
        }
        context.insert(RecentStopEntity(destination: destination, lastUsedAt: Date()))
        try? context.save()
    }

    @MainActor
    static func recordListeningSeconds(track: Track, seconds: TimeInterval, in context: ModelContext) {
        let tid = track.id
        let descriptor = FetchDescriptor<ListeningStatEntity>(
            predicate: #Predicate { $0.trackId == tid }
        )
        if let existing = (try? context.fetch(descriptor))?.first {
            existing.listenedSeconds += seconds
            existing.lastPlayedAt = Date()
            existing.lastPlayedHour = Calendar.current.component(.hour, from: Date())
        } else {
            context.insert(ListeningStatEntity(track: track, listenedSeconds: seconds, playCount: 1))
        }
        try? context.save()
    }

    @MainActor
    static func incrementPlayCount(track: Track, in context: ModelContext) {
        let tid = track.id
        let descriptor = FetchDescriptor<ListeningStatEntity>(
            predicate: #Predicate { $0.trackId == tid }
        )
        if let existing = (try? context.fetch(descriptor))?.first {
            existing.playCount += 1
            existing.lastPlayedAt = Date()
            existing.lastPlayedHour = Calendar.current.component(.hour, from: Date())
        } else {
            context.insert(ListeningStatEntity(track: track, listenedSeconds: 0, playCount: 1))
        }
        try? context.save()
    }

    @MainActor
    private static func triggerSyncIfSignedIn(context: ModelContext) {
        // Strictly zero Firestore calls in Guest Mode
        guard AuthService.shared.isSignedIn else { return }
        Task {
            await CloudSyncService.shared.syncNow(modelContext: context)
        }
    }
}
