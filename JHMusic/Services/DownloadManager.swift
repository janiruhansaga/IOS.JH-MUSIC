import Foundation
import SwiftData

@MainActor
@Observable
final class DownloadManager {
    static let shared = DownloadManager()

    var activeProgress: [String: Double] = [:]
    var downloadErrors: [String: String] = [:]

    private var downloadTasks: [String: Task<Void, Never>] = [:]

    private init() {}

    func isDownloading(_ trackId: String) -> Bool {
        activeProgress[trackId] != nil
    }

    func isDownloaded(_ trackId: String) -> Bool {
        let audioPath = FilePaths.offlineAudioDirectory.appendingPathComponent("\(trackId).m4a").path
        return FileManager.default.fileExists(atPath: audioPath)
    }

    func download(track: Track, modelContext: ModelContext) {
        guard !track.isLocal else { return }
        guard !isDownloading(track.id), !isDownloaded(track.id) else { return }

        activeProgress[track.id] = 0.05
        downloadErrors.removeValue(forKey: track.id)

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let quality = AudioPlayerEngine.shared.audioQuality
                let resolved = try await InnerTubeClient.shared.resolveAudioStream(
                    videoId: track.id,
                    quality: quality
                )
                guard !Task.isCancelled else { return }
                self.activeProgress[track.id] = 0.15

                // Download audio bytes using async bytes stream to track real progress
                var request = URLRequest(url: resolved.url)
                if let ua = resolved.userAgent {
                    request.setValue(ua, forHTTPHeaderField: "User-Agent")
                }

                let (asyncBytes, response) = try await URLSession.shared.bytes(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw InnerTubeError.httpError(http.statusCode)
                }

                let expectedLength = resolved.contentLength ?? response.expectedContentLength
                let audioFileName = "\(track.id).m4a"
                let destURL = FilePaths.offlineAudioDirectory.appendingPathComponent(audioFileName)
                let tempURL = FilePaths.offlineAudioDirectory.appendingPathComponent("\(track.id).part")

                try? FileManager.default.removeItem(at: tempURL)
                FileManager.default.createFile(atPath: tempURL.path, contents: nil)
                let fileHandle = try FileHandle(forWritingTo: tempURL)

                var buffer = Data()
                buffer.reserveCapacity(65_536)
                var receivedBytes: Int64 = 0
                var lastReportedProgress: Double = 0.15

                for try await byte in asyncBytes {
                    try Task.checkCancellation()
                    buffer.append(byte)
                    receivedBytes += 1

                    if buffer.count >= 65_536 {
                        try fileHandle.write(contentsOf: buffer)
                        buffer.removeAll(keepingCapacity: true)
                        if expectedLength > 0 {
                            let frac = 0.15 + (0.80 * (Double(receivedBytes) / Double(expectedLength)))
                            if frac - lastReportedProgress >= 0.03 {
                                lastReportedProgress = frac
                                self.activeProgress[track.id] = min(0.95, frac)
                            }
                        }
                    }
                }

                if !buffer.isEmpty {
                    try fileHandle.write(contentsOf: buffer)
                }
                try fileHandle.close()

                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)

                // Download artwork for true offline display
                var artFileName: String?
                if let artURL = track.highResArtworkURL ?? track.artworkURL,
                   let (artData, _) = try? await URLSession.shared.data(from: artURL) {
                    let name = "\(track.id).jpg"
                    let artDest = FilePaths.offlineArtworkDirectory.appendingPathComponent(name)
                    try? artData.write(to: artDest)
                    artFileName = name
                }

                self.activeProgress[track.id] = 1.0

                // Persist DownloadedTrackEntity in SwiftData
                let trackId = track.id
                let descriptor = FetchDescriptor<DownloadedTrackEntity>(
                    predicate: #Predicate { $0.trackId == trackId }
                )
                let existing = (try? modelContext.fetch(descriptor)) ?? []
                for old in existing {
                    modelContext.delete(old)
                }

                let entity = DownloadedTrackEntity(
                    track: track,
                    localAudioFileName: audioFileName,
                    localArtworkFileName: artFileName,
                    fileSizeBytes: receivedBytes
                )
                modelContext.insert(entity)
                try? modelContext.save()

                self.activeProgress.removeValue(forKey: track.id)
                self.downloadTasks.removeValue(forKey: track.id)
                CacheManager.shared.refreshSizes()
                Haptics.success()
            } catch {
                self.activeProgress.removeValue(forKey: track.id)
                self.downloadTasks.removeValue(forKey: track.id)
                if !(error is CancellationError) {
                    self.downloadErrors[track.id] = error.localizedDescription
                }
            }
        }
        downloadTasks[track.id] = task
    }

    func cancelDownload(trackId: String) {
        downloadTasks[trackId]?.cancel()
        downloadTasks.removeValue(forKey: trackId)
        activeProgress.removeValue(forKey: trackId)
        let tempURL = FilePaths.offlineAudioDirectory.appendingPathComponent("\(trackId).part")
        try? FileManager.default.removeItem(at: tempURL)
    }

    func deleteDownload(entity: DownloadedTrackEntity, modelContext: ModelContext) {
        let audioURL = FilePaths.offlineAudioDirectory.appendingPathComponent(entity.localAudioFileName)
        try? FileManager.default.removeItem(at: audioURL)
        if let artName = entity.localArtworkFileName {
            let artURL = FilePaths.offlineArtworkDirectory.appendingPathComponent(artName)
            try? FileManager.default.removeItem(at: artURL)
        }
        modelContext.delete(entity)
        try? modelContext.save()
        CacheManager.shared.refreshSizes()
    }
}
