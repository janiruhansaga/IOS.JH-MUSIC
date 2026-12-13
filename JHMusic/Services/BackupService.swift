import Foundation
import SwiftData

struct LibraryBackupPayload: Codable {
    struct PlaylistDTO: Codable {
        let playlistId: String
        let name: String
        let details: String
        let isPublic: Bool
        let tracks: [Track]
    }

    let version: Int
    let createdAt: Date
    let favorites: [Track]
    let playlists: [PlaylistDTO]
    let searchHistory: [String]
}

@MainActor
@Observable
final class BackupService {
    static let shared = BackupService()

    var settings: BackupSettings = BackupSettings() {
        didSet { saveSettings() }
    }
    var isWorking: Bool = false
    var statusMessage: String?
    var shouldPromptReinstallRestore: Bool = false

    private var cachedUbiquityDirectory: URL? = nil

    private var backupFileURL: URL {
        if let ubiq = cachedUbiquityDirectory {
            return ubiq.appendingPathComponent("jhmusic_library_backup.jhbackup")
        }
        let localDir = FilePaths.documentsDirectory.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
        return localDir.appendingPathComponent("jhmusic_library_backup.jhbackup")
    }

    var hasExistingBackup: Bool {
        FileManager.default.fileExists(atPath: backupFileURL.path)
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "jh_backup_settings"),
           let decoded = try? JSONDecoder().decode(BackupSettings.self, from: data) {
            settings = decoded
        }
        settings.providerName = "On-Device Vault / iCloud"

        // Probe iCloud ubiquity container off the main thread (never block UI launch)
        Task.detached(priority: .utility) { [weak self] in
            if let ubiq = FileManager.default.url(forUbiquityContainerIdentifier: nil)?
                .appendingPathComponent("Documents", isDirectory: true) {
                try? FileManager.default.createDirectory(at: ubiq, withIntermediateDirectories: true)
                await MainActor.run {
                    self?.cachedUbiquityDirectory = ubiq
                    self?.settings.providerName = "iCloud Drive"
                }
            }
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: "jh_backup_settings")
        }
    }

    func connectAccount() {
        settings.isConnected = true
        statusMessage = "Connected to \(settings.providerName)"
        Haptics.success()
    }

    func checkReinstallRestorePrompt(modelContext: ModelContext) {
        let favCount = (try? modelContext.fetchCount(FetchDescriptor<FavoriteTrackEntity>())) ?? 0
        let plCount = (try? modelContext.fetchCount(FetchDescriptor<PlaylistEntity>())) ?? 0
        if favCount == 0 && plCount == 0 && hasExistingBackup {
            shouldPromptReinstallRestore = true
        }
    }

    func backupNow(modelContext: ModelContext) async {
        isWorking = true
        statusMessage = "Creating library backup..."
        defer { isWorking = false }

        var favTracks: [Track] = []
        var playlistDTOs: [LibraryBackupPayload.PlaylistDTO] = []
        var queries: [String] = []

        if settings.includePlaylistsAndFavorites {
            let favs = (try? modelContext.fetch(FetchDescriptor<FavoriteTrackEntity>())) ?? []
            favTracks = favs.map { $0.toTrack() }

            let playlists = (try? modelContext.fetch(FetchDescriptor<PlaylistEntity>())) ?? []
            playlistDTOs = playlists.map {
                LibraryBackupPayload.PlaylistDTO(
                    playlistId: $0.playlistId,
                    name: $0.name,
                    details: $0.details,
                    isPublic: $0.isPublic,
                    tracks: $0.sortedTracks
                )
            }
        }

        if settings.includeSearchHistory {
            let history = (try? modelContext.fetch(FetchDescriptor<SearchHistoryEntity>())) ?? []
            queries = history.map(\.query)
        }

        let payload = LibraryBackupPayload(
            version: 2,
            createdAt: Date(),
            favorites: favTracks,
            playlists: playlistDTOs,
            searchHistory: queries
        )

        do {
            let data = try JSONEncoder().encode(payload)
            try data.write(to: backupFileURL, options: [.atomic])
            settings.isConnected = true
            settings.lastBackupDate = Date()
            settings.lastBackupSizeBytes = Int64(data.count)
            statusMessage = "Backed up \(favTracks.count) favorites & \(playlistDTOs.count) playlists."
            Haptics.success()
        } catch {
            statusMessage = "Backup failed: \(error.localizedDescription)"
        }
    }

    func restoreNow(modelContext: ModelContext) async {
        guard hasExistingBackup else {
            statusMessage = "No backup file found."
            return
        }
        isWorking = true
        statusMessage = "Restoring library..."
        defer { isWorking = false }

        do {
            let data = try Data(contentsOf: backupFileURL)
            let payload = try JSONDecoder().decode(LibraryBackupPayload.self, from: data)

            // Restore Favorites
            let existingFavIDs = Set(((try? modelContext.fetch(FetchDescriptor<FavoriteTrackEntity>())) ?? []).map(\.trackId))
            for track in payload.favorites where !existingFavIDs.contains(track.id) {
                modelContext.insert(FavoriteTrackEntity(track: track))
            }

            // Restore Playlists
            let existingPlIDs = Set(((try? modelContext.fetch(FetchDescriptor<PlaylistEntity>())) ?? []).map(\.playlistId))
            for dto in payload.playlists where !existingPlIDs.contains(dto.playlistId) {
                let pl = PlaylistEntity(
                    playlistId: dto.playlistId,
                    name: dto.name,
                    details: dto.details,
                    isPublic: dto.isPublic
                )
                modelContext.insert(pl)
                for (idx, t) in dto.tracks.enumerated() {
                    modelContext.insert(PlaylistTrackEntry(track: t, orderIndex: idx, playlist: pl))
                }
            }

            // Restore Search History
            let existingQueries = Set(((try? modelContext.fetch(FetchDescriptor<SearchHistoryEntity>())) ?? []).map(\.query))
            for q in payload.searchHistory where !existingQueries.contains(q) {
                modelContext.insert(SearchHistoryEntity(query: q))
            }

            try? modelContext.save()
            shouldPromptReinstallRestore = false
            statusMessage = "Restored \(payload.favorites.count) favorites & \(payload.playlists.count) playlists."
            Haptics.success()
        } catch {
            statusMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    func deleteBackup() {
        try? FileManager.default.removeItem(at: backupFileURL)
        settings.lastBackupDate = nil
        settings.lastBackupSizeBytes = 0
        statusMessage = "Cloud backup deleted."
        Haptics.light()
    }
}
