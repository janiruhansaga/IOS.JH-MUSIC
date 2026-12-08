import Foundation
import AVFoundation
import SwiftData

enum LocalAudioImportService {
    @MainActor
    static func importAudioFiles(urls: [URL], modelContext: ModelContext) async -> Int {
        var importedCount = 0

        for url in urls {
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension.lowercased()
            let trackId = "local_\(UUID().uuidString)"
            let destFileName = "\(trackId).\(ext)"
            let destURL = FilePaths.localAudioDirectory.appendingPathComponent(destFileName)

            do {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: url, to: destURL)

                let asset = AVURLAsset(url: destURL)
                let durationCM = try await asset.load(.duration)
                let duration = durationCM.seconds.isFinite ? durationCM.seconds : 0
                let metadata = (try? await asset.load(.commonMetadata)) ?? []

                var title = url.deletingPathExtension().lastPathComponent
                var artist = "Local Audio"
                var album: String?
                var artFileName: String?

                for item in metadata {
                    guard let key = item.commonKey else { continue }
                    switch key {
                    case .commonKeyTitle:
                        if let val = try? await item.load(.stringValue), !val.isEmpty {
                            title = val
                        }
                    case .commonKeyArtist:
                        if let val = try? await item.load(.stringValue), !val.isEmpty {
                            artist = val
                        }
                    case .commonKeyAlbumName:
                        if let val = try? await item.load(.stringValue), !val.isEmpty {
                            album = val
                        }
                    case .commonKeyArtwork:
                        if let data = try? await item.load(.dataValue), !data.isEmpty {
                            let artName = "\(trackId).jpg"
                            let artURL = FilePaths.offlineArtworkDirectory.appendingPathComponent(artName)
                            try? data.write(to: artURL)
                            artFileName = artName
                        }
                    default:
                        break
                    }
                }

                let fileSize = (try? FileManager.default.attributesOfItem(atPath: destURL.path)[.size] as? Int64) ?? 0

                let entity = LocalAudioTrackEntity(
                    trackId: trackId,
                    title: title,
                    artist: artist,
                    album: album,
                    duration: duration,
                    localAudioFileName: destFileName,
                    localArtworkFileName: artFileName,
                    fileSizeBytes: fileSize
                )
                modelContext.insert(entity)
                importedCount += 1
            } catch {
                print("[LocalAudioImportService] Failed to import \(url.lastPathComponent): \(error)")
            }
        }

        try? modelContext.save()
        return importedCount
    }

    @MainActor
    static func deleteLocalTrack(_ entity: LocalAudioTrackEntity, modelContext: ModelContext) {
        let audioURL = FilePaths.localAudioDirectory.appendingPathComponent(entity.localAudioFileName)
        try? FileManager.default.removeItem(at: audioURL)
        if let artName = entity.localArtworkFileName {
            let artURL = FilePaths.offlineArtworkDirectory.appendingPathComponent(artName)
            try? FileManager.default.removeItem(at: artURL)
        }
        modelContext.delete(entity)
        try? modelContext.save()
    }
}
