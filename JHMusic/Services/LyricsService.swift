import Foundation

actor LyricsService {
    static let shared = LyricsService()

    private let session: URLSession
    private var memoryCache: [String: LyricsResult] = [:]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)
    }

    /// Fetches local imported `.lrc` first, then LRCLIB exact match, then LRCLIB search fallback.
    func fetchLyrics(for track: Track) async -> LyricsResult? {
        if let cached = memoryCache[track.id] {
            return cached
        }

        // 1. Check locally imported .lrc file
        let localURL = FilePaths.localLyricsDirectory.appendingPathComponent("\(track.id).lrc")
        if let content = try? String(contentsOf: localURL, encoding: .utf8) {
            let parsed = parseLRC(content: content)
            let result = LyricsResult(
                syncedLines: parsed,
                plainLyrics: parsed.isEmpty ? content : nil,
                source: .localLRC
            )
            memoryCache[track.id] = result
            return result
        }

        let cleanTitle = sanitizeQueryTitle(track.title)
        let cleanArtist = sanitizeArtist(track.artist)

        // 2. LRCLIB exact match endpoint
        if let exact = await fetchLRCLIBGet(title: cleanTitle, artist: cleanArtist, duration: track.duration) {
            memoryCache[track.id] = exact
            return exact
        }

        // 3. LRCLIB search fallback
        if let searched = await fetchLRCLIBSearch(query: "\(cleanTitle) \(cleanArtist)", targetDuration: track.duration) {
            memoryCache[track.id] = searched
            return searched
        }

        // 4. Title-only search fallback (helpful for remixes/YouTube channel uploads)
        if let titleOnly = await fetchLRCLIBSearch(query: cleanTitle, targetDuration: track.duration) {
            memoryCache[track.id] = titleOnly
            return titleOnly
        }

        return nil
    }

    /// Imports a local `.lrc` file, persists it for the track, and returns parsed LyricsResult.
    func importLocalLRC(from fileURL: URL, for trackId: String) throws -> LyricsResult {
        let didStartScope = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartScope {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let destURL = FilePaths.localLyricsDirectory.appendingPathComponent("\(trackId).lrc")
        try content.write(to: destURL, atomically: true, encoding: .utf8)

        let synced = parseLRC(content: content)
        let result = LyricsResult(
            syncedLines: synced,
            plainLyrics: synced.isEmpty ? content : nil,
            source: .localLRC
        )
        memoryCache[trackId] = result
        return result
    }

    func clearCache(for trackId: String) {
        memoryCache.removeValue(forKey: trackId)
    }

    /// Manual Lyrics Search with user-edited title & artist query.
    func manualSearchLyrics(title: String, artist: String, for trackId: String) async -> LyricsResult? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

        if let exact = await fetchLRCLIBGet(title: cleanTitle, artist: cleanArtist, duration: 0) {
            memoryCache[trackId] = exact
            return exact
        }
        let query = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
        if let searched = await fetchLRCLIBSearch(query: query, targetDuration: 0) {
            memoryCache[trackId] = searched
            return searched
        }
        return nil
    }

    /// Saves user-pasted or edited lyrics (plain or LRC format) locally for a track.
    func saveCustomLyrics(content: String, for trackId: String) throws -> LyricsResult {
        let destURL = FilePaths.localLyricsDirectory.appendingPathComponent("\(trackId).lrc")
        try content.write(to: destURL, atomically: true, encoding: .utf8)
        let synced = parseLRC(content: content)
        let result = LyricsResult(
            syncedLines: synced,
            plainLyrics: synced.isEmpty ? content : nil,
            source: .localLRC
        )
        memoryCache[trackId] = result
        return result
    }

    // MARK: - LRCLIB API

    private struct LRCLIBRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    private func fetchLRCLIBGet(title: String, artist: String, duration: TimeInterval) async -> LyricsResult? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if duration > 10 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration))))
        }
        components?.queryItems = items
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue("JHMusic-iOS/1.0 (https://jhmusic.app)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let record = try? JSONDecoder().decode(LRCLIBRecord.self, from: data) else {
            return nil
        }
        return buildResult(from: record)
    }

    private func fetchLRCLIBSearch(query: String, targetDuration: TimeInterval) async -> LyricsResult? {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue("JHMusic-iOS/1.0 (https://jhmusic.app)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let records = try? JSONDecoder().decode([LRCLIBRecord].self, from: data),
              !records.isEmpty else {
            return nil
        }

        // Prefer synced lyrics closest to track duration
        let syncedRecords = records.filter { ($0.syncedLyrics ?? "").isEmpty == false }
        let pool = syncedRecords.isEmpty ? records : syncedRecords

        let best: LRCLIBRecord
        if targetDuration > 10 {
            best = pool.min(by: {
                abs(($0.duration ?? targetDuration) - targetDuration) < abs(($1.duration ?? targetDuration) - targetDuration)
            }) ?? pool[0]
        } else {
            best = pool[0]
        }
        return buildResult(from: best)
    }

    private func buildResult(from record: LRCLIBRecord) -> LyricsResult? {
        if let synced = record.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = parseLRC(content: synced)
            if !lines.isEmpty {
                return LyricsResult(syncedLines: lines, plainLyrics: record.plainLyrics, source: .lrclibSynced)
            }
        }
        if let plain = record.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LyricsResult(syncedLines: [], plainLyrics: plain, source: .lrclibPlain)
        }
        return nil
    }

    // MARK: - LRC Parser

    nonisolated func parseLRC(content: String) -> [LyricLine] {
        let pattern = #"\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var lines: [LyricLine] = []
        let rawLines = content.components(separatedBy: .newlines)

        for rawLine in rawLines {
            let nsLine = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            guard let lastMatch = matches.last else { continue }
            let textStart = lastMatch.range.location + lastMatch.range.length
            let lyricText = nsLine.substring(from: textStart).trimmingCharacters(in: .whitespacesAndNewlines)

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                var fracSeconds: Double = 0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    if let fracVal = Double(fracStr) {
                        let divisor = pow(10.0, Double(fracStr.count))
                        fracSeconds = fracVal / divisor
                    }
                }
                let minutes = Double(minStr) ?? 0
                let seconds = Double(secStr) ?? 0
                let timestamp = minutes * 60.0 + seconds + fracSeconds

                if !lyricText.isEmpty {
                    lines.append(LyricLine(timestamp: timestamp, text: lyricText))
                }
            }
        }

        return lines.sorted { $0.timestamp < $1.timestamp }
    }

    private func sanitizeQueryTitle(_ title: String) -> String {
        var result = title
        let patterns = [
            #"\(Official.*?\)"#,
            #"\[Official.*?\]"#,
            #"\(Lyric.*?\)"#,
            #"\[Lyric.*?\]"#,
            #"\(Audio.*?\)"#,
            #"\(Music Video\)"#,
            #"\(HD\)"#,
            #"\(4K\)"#,
            #"\|.*$"#
        ]
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p, options: .caseInsensitive) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sanitizeArtist(_ artist: String) -> String {
        artist
            .replacingOccurrences(of: "VEVO", with: "")
            .replacingOccurrences(of: "Official", with: "")
            .replacingOccurrences(of: " - Topic", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
