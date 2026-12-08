import Foundation

@MainActor
@Observable
final class CacheManager {
    static let shared = CacheManager()

    var streamingCacheSizeBytes: Int64 = 0
    var offlineDownloadsSizeBytes: Int64 = 0

    private init() {
        refreshSizes()
    }

    nonisolated func cachedAudioURL(for trackId: String) -> URL {
        FilePaths.streamCacheDirectory.appendingPathComponent("\(trackId).m4a")
    }

    var formattedStreamingCacheSize: String {
        formatMB(streamingCacheSizeBytes)
    }

    var formattedOfflineDownloadsSize: String {
        formatMB(offlineDownloadsSizeBytes)
    }

    func refreshSizes() {
        let streamDir = FilePaths.streamCacheDirectory
        let offlineAudioDir = FilePaths.offlineAudioDirectory
        let offlineArtDir = FilePaths.offlineArtworkDirectory

        Task.detached(priority: .utility) {
            let streamBytes = Self.directorySize(at: streamDir) + Int64(URLCache.shared.currentDiskUsage)
            let offlineBytes = Self.directorySize(at: offlineAudioDir) + Self.directorySize(at: offlineArtDir)
            await MainActor.run {
                self.streamingCacheSizeBytes = streamBytes
                self.offlineDownloadsSizeBytes = offlineBytes
            }
        }
    }

    /// Clears only ephemeral streaming cache & URLCache while strictly preserving Offline Downloads and Local Audio.
    func clearStreamingCache() {
        let fm = FileManager.default
        let streamDir = FilePaths.streamCacheDirectory
        if let files = try? fm.contentsOfDirectory(at: streamDir, includingPropertiesForKeys: nil) {
            for file in files {
                try? fm.removeItem(at: file)
            }
        }
        URLCache.shared.removeAllCachedResponses()
        refreshSizes()
    }

    private func formatMB(_ bytes: Int64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    nonisolated private static func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }
}
