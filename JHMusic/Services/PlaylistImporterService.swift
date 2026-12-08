import Foundation

struct PlaylistImportProgress: Sendable {
    var playlistTitle: String = ""
    var totalCount: Int = 0
    var processedCount: Int = 0
    var matchedCount: Int = 0
    var failedCount: Int = 0
    var currentItemTitle: String = ""
    var isCompleted: Bool = false
    var errorMessage: String?

    var fraction: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, Double(processedCount) / Double(totalCount))
    }
}

enum PlaylistImportError: LocalizedError {
    case invalidSpotifyURL
    case invalidYouTubeURL
    case noTracksFound
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidSpotifyURL:
            return "Please paste a valid public Spotify playlist URL (e.g. https://open.spotify.com/playlist/...)."
        case .invalidYouTubeURL:
            return "Please paste a valid YouTube or YouTube Music playlist URL containing a list= parameter."
        case .noTracksFound:
            return "No public tracks could be found in that playlist. Make sure the playlist is set to Public."
        case .networkFailure(let message):
            return "Import failed: \(message)"
        }
    }
}

final class PlaylistImporterService: Sendable {
    static let shared = PlaylistImporterService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: config)
    }

    // MARK: - Public Spotify Playlist Importer

    struct SpotifyTrackStub: Sendable {
        let title: String
        let artist: String
    }

    func extractSpotifyPlaylistID(from urlString: String) -> String? {
        let pattern = #"spotify\.com/(?:embed/)?playlist/([A-Za-z0-9]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..<urlString.endIndex, in: urlString)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return (urlString as NSString).substring(with: match.range(at: 1))
    }

    func importSpotifyPlaylist(
        urlString: String,
        onProgress: @escaping @Sendable (PlaylistImportProgress) -> Void
    ) async throws -> (title: String, tracks: [Track]) {
        guard let playlistId = extractSpotifyPlaylistID(from: urlString) else {
            throw PlaylistImportError.invalidSpotifyURL
        }

        var progress = PlaylistImportProgress(playlistTitle: "Fetching Spotify playlist...")
        onProgress(progress)

        let (playlistName, stubs) = try await fetchPublicSpotifyTracks(playlistId: playlistId)
        guard !stubs.isEmpty else {
            throw PlaylistImportError.noTracksFound
        }

        progress.playlistTitle = playlistName
        progress.totalCount = stubs.count
        onProgress(progress)

        var matchedTracks: [Track] = []
        for stub in stubs {
            try Task.checkCancellation()
            progress.currentItemTitle = "\(stub.title) — \(stub.artist)"
            onProgress(progress)

            let query = "\(stub.title) \(stub.artist)"
            let searchBundle = await InnerTubeClient.shared.search(query: query, filter: .songs)
            if let bestMatch = searchBundle.tracks.first {
                matchedTracks.append(bestMatch)
                progress.matchedCount += 1
            } else {
                progress.failedCount += 1
            }
            progress.processedCount += 1
            onProgress(progress)
        }

        progress.isCompleted = true
        progress.currentItemTitle = "Done!"
        onProgress(progress)

        return (playlistName, matchedTracks)
    }

    private func fetchPublicSpotifyTracks(playlistId: String) async throws -> (String, [SpotifyTrackStub]) {
        // Spotify's public embed page includes full JSON track metadata in <script id="__NEXT_DATA__">
        guard let embedURL = URL(string: "https://open.spotify.com/embed/playlist/\(playlistId)") else {
            throw PlaylistImportError.invalidSpotifyURL
        }
        var request = URLRequest(url: embedURL)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw PlaylistImportError.networkFailure("Spotify returned HTTP \(http.statusCode)")
        }

        guard let html = String(data: data, encoding: .utf8) else {
            throw PlaylistImportError.noTracksFound
        }

        // Parse __NEXT_DATA__ JSON script tag
        if let nextDataJSON = extractNextDataJSON(from: html),
           let jsonData = nextDataJSON.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            let entity = findSpotifyEntity(in: root)
            let playlistName = (entity?["name"] as? String)
                ?? (entity?["title"] as? String)
                ?? "Imported Spotify Playlist"

            if let trackList = entity?["trackList"] as? [[String: Any]] {
                let stubs: [SpotifyTrackStub] = trackList.compactMap { item in
                    guard let title = item["title"] as? String, !title.isEmpty else { return nil }
                    let subtitle = (item["subtitle"] as? String) ?? ""
                    return SpotifyTrackStub(title: title, artist: subtitle)
                }
                if !stubs.isEmpty {
                    return (playlistName, stubs)
                }
            }
        }

        throw PlaylistImportError.noTracksFound
    }

    private func extractNextDataJSON(from html: String) -> String? {
        let pattern = #"<script id="__NEXT_DATA__" type="application/json">(.*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return (html as NSString).substring(with: match.range(at: 1))
    }

    private func findSpotifyEntity(in node: Any) -> [String: Any]? {
        if let dict = node as? [String: Any] {
            if dict["trackList"] is [[String: Any]] {
                return dict
            }
            for (_, value) in dict {
                if let found = findSpotifyEntity(in: value) {
                    return found
                }
            }
        } else if let array = node as? [Any] {
            for item in array {
                if let found = findSpotifyEntity(in: item) {
                    return found
                }
            }
        }
        return nil
    }

    // MARK: - YouTube / YouTube Music Playlist Importer

    func extractYouTubePlaylistID(from urlString: String) -> String? {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let list = components.queryItems?.first(where: { $0.name == "list" })?.value,
              !list.isEmpty else {
            return nil
        }
        return list
    }

    func importYouTubePlaylist(
        urlString: String,
        onProgress: @escaping @Sendable (PlaylistImportProgress) -> Void
    ) async throws -> (title: String, tracks: [Track]) {
        guard let playlistId = extractYouTubePlaylistID(from: urlString) else {
            throw PlaylistImportError.invalidYouTubeURL
        }

        var progress = PlaylistImportProgress(playlistTitle: "Loading YouTube playlist...")
        onProgress(progress)

        let (title, tracks) = try await InnerTubeClient.shared.fetchYouTubePlaylist(
            playlistId: playlistId,
            onProgress: { fetchedCount, detectedTitle in
                var p = PlaylistImportProgress(
                    playlistTitle: detectedTitle ?? "Loading YouTube playlist...",
                    totalCount: max(fetchedCount, 1),
                    processedCount: fetchedCount,
                    matchedCount: fetchedCount,
                    currentItemTitle: "Fetched \(fetchedCount) songs..."
                )
                p.isCompleted = false
                onProgress(p)
            }
        )

        guard !tracks.isEmpty else {
            throw PlaylistImportError.noTracksFound
        }

        progress = PlaylistImportProgress(
            playlistTitle: title,
            totalCount: tracks.count,
            processedCount: tracks.count,
            matchedCount: tracks.count,
            failedCount: 0,
            currentItemTitle: "Imported \(tracks.count) tracks!",
            isCompleted: true
        )
        onProgress(progress)

        return (title, tracks)
    }
}
