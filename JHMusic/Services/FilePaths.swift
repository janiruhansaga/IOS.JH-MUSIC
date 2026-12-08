import Foundation

enum FilePaths {
    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// True offline downloads — preserved when clearing streaming cache.
    static var offlineAudioDirectory: URL {
        ensureDirectory(documentsDirectory.appendingPathComponent("OfflineAudio", isDirectory: true))
    }

    static var offlineArtworkDirectory: URL {
        ensureDirectory(documentsDirectory.appendingPathComponent("OfflineArtwork", isDirectory: true))
    }

    /// Imported local device audio files (MP3/M4A/WAV).
    static var localAudioDirectory: URL {
        ensureDirectory(documentsDirectory.appendingPathComponent("LocalAudio", isDirectory: true))
    }

    /// Imported local .lrc files keyed by trackId.
    static var localLyricsDirectory: URL {
        ensureDirectory(documentsDirectory.appendingPathComponent("LocalLyrics", isDirectory: true))
    }

    /// Ephemeral streaming cache — cleared by "Clear Streaming Cache" in Settings.
    static var streamCacheDirectory: URL {
        ensureDirectory(cachesDirectory.appendingPathComponent("StreamCache", isDirectory: true))
    }

    private static func ensureDirectory(_ url: URL) -> URL {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }
}
