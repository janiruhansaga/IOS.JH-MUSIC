import Foundation

enum InnerTubeError: LocalizedError {
    case invalidURL
    case networkError(Error)
    case httpError(Int)
    case invalidResponse
    case streamUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid endpoint URL."
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .httpError(let code):
            return "Server returned HTTP \(code)."
        case .invalidResponse:
            return "Could not parse streaming response."
        case .streamUnavailable(let reason):
            return "Audio stream unavailable: \(reason)"
        }
    }
}

struct ResolvedAudioStream: Sendable {
    let url: URL
    let mimeType: String
    let bitrate: Int
    let contentLength: Int64?
    let duration: TimeInterval
    let isHLS: Bool
    let userAgent: String?
}

final class InnerTubeClient: Sendable {
    static let shared = InnerTubeClient()

    private let session: URLSession
    private let musicBaseURL = "https://music.youtube.com/youtubei/v1"
    private let youtubeBaseURL = "https://www.youtube.com/youtubei/v1"

    private let webRemixUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private let iosClientUserAgent = "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)"
    private let androidVRUserAgent = "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 35
        config.httpMaximumConnectionsPerHost = 8
        self.session = URLSession(configuration: config)
    }

    var deviceRegion: String {
        Locale.current.region?.identifier ?? "LK"
    }

    var deviceLanguage: String {
        Locale.current.language.languageCode?.identifier ?? "en"
    }

    // MARK: - Client Context Builders

    private func webRemixContext(regionOverride: String? = nil) -> [String: Any] {
        [
            "client": [
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20250101.01.00",
                "hl": deviceLanguage,
                "gl": regionOverride ?? deviceRegion,
                "utcOffsetMinutes": TimeZone.current.secondsFromGMT() / 60
            ]
        ]
    }

    private func webContext(regionOverride: String? = nil) -> [String: Any] {
        [
            "client": [
                "clientName": "WEB",
                "clientVersion": "2.20250101.00.00",
                "hl": deviceLanguage,
                "gl": regionOverride ?? deviceRegion,
                "utcOffsetMinutes": TimeZone.current.secondsFromGMT() / 60
            ]
        ]
    }

    private func iosPlayerContext() -> [String: Any] {
        [
            "client": [
                "clientName": "IOS",
                "clientVersion": "19.45.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone",
                "osVersion": "18.1.0.22B83",
                "hl": deviceLanguage,
                "gl": deviceRegion
            ]
        ]
    }

    private func androidVRPlayerContext() -> [String: Any] {
        [
            "client": [
                "clientName": "ANDROID_VR",
                "clientVersion": "1.60.19",
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "androidSdkVersion": 32,
                "hl": deviceLanguage,
                "gl": deviceRegion
            ]
        ]
    }

    private func tvEmbeddedPlayerContext() -> [String: Any] {
        [
            "client": [
                "clientName": "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
                "clientVersion": "2.0",
                "hl": deviceLanguage,
                "gl": deviceRegion
            ],
            "thirdParty": [
                "embedUrl": "https://www.youtube.com/"
            ]
        ]
    }

    // MARK: - Core HTTP Request

    private func postJSON(
        endpoint: String,
        body: [String: Any],
        isMusic: Bool = true,
        customUserAgent: String? = nil,
        clientNameHeader: String? = nil,
        clientVersionHeader: String? = nil
    ) async throws -> [String: Any] {
        let base = isMusic ? musicBaseURL : youtubeBaseURL
        guard let url = URL(string: "\(base)/\(endpoint)?prettyPrint=false") else {
            throw InnerTubeError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(customUserAgent ?? webRemixUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(isMusic ? "https://music.youtube.com" : "https://www.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue(isMusic ? "https://music.youtube.com/" : "https://www.youtube.com/", forHTTPHeaderField: "Referer")
        request.setValue("\(deviceLanguage)-\(deviceRegion),\(deviceLanguage);q=0.9", forHTTPHeaderField: "Accept-Language")

        if let clientNameHeader {
            request.setValue(clientNameHeader, forHTTPHeaderField: "X-YouTube-Client-Name")
        } else {
            request.setValue(isMusic ? "67" : "1", forHTTPHeaderField: "X-YouTube-Client-Name")
        }
        if let clientVersionHeader {
            request.setValue(clientVersionHeader, forHTTPHeaderField: "X-YouTube-Client-Version")
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw InnerTubeError.networkError(error)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw InnerTubeError.httpError(http.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidResponse
        }
        return json
    }

    // MARK: - Home Feeds

    /// 1. New Releases: parallel fetch from FEmusic_new_releases_videos, FEmusic_new_releases, FEmusic_explore
    ///    merged with upload-date-sorted YouTube music drops (sp = CAISBAgDEAE%3D -> "CAISBAgDEAE=").
    func fetchNewReleases() async -> [Track] {
        let currentYear = Calendar.current.component(.year, from: Date())
        let browseIDs = ["FEmusic_new_releases_videos", "FEmusic_new_releases", "FEmusic_explore"]

        return await withTaskGroup(of: [Track].self) { group in
            for browseId in browseIDs {
                group.addTask {
                    do {
                        let json = try await self.postJSON(
                            endpoint: "browse",
                            body: [
                                "context": self.webRemixContext(),
                                "browseId": browseId
                            ],
                            isMusic: true
                        )
                        let shelves = self.extractMusicShelves(from: json)
                        var items: [Track] = []
                        for shelf in shelves {
                            if browseId == "FEmusic_explore" {
                                let lower = shelf.title.lowercased()
                                if lower.contains("new") || lower.contains("release") || lower.contains("trending") {
                                    items.append(contentsOf: shelf.tracks)
                                }
                            } else {
                                items.append(contentsOf: shelf.tracks)
                            }
                        }
                        if items.isEmpty {
                            items = self.extractAllTracksFallback(from: json)
                        }
                        return items
                    } catch {
                        return []
                    }
                }
            }

            // Fresh YouTube music drops sorted by upload date (this week: CAISBAgDEAE=)
            group.addTask {
                await self.searchYouTubeDrops(
                    query: "official music video OR official audio \(currentYear)",
                    params: "CAISBAgDEAE=",
                    regionOverride: nil,
                    limit: 16
                )
            }

            var combined: [Track] = []
            for await batch in group {
                combined.append(contentsOf: batch)
            }
            return self.deduplicateTracks(combined)
        }
    }

    /// 2. Just Dropped • Sinhala: newest Sinhala songs uploaded today & this week (gl = LK, upload-date sorted).
    func fetchJustDroppedSinhala() async -> [Track] {
        let currentYear = Calendar.current.component(.year, from: Date())
        async let primaryDrops = searchYouTubeDrops(
            query: "sinhala new song \(currentYear) official",
            params: "CAISBAgDEAE=",
            regionOverride: "LK",
            limit: 18
        )
        async let latestFallback = searchYouTubeDrops(
            query: "new sinhala song official music video",
            params: "CAI=",
            regionOverride: "LK",
            limit: 12
        )

        let combined = await primaryDrops + latestFallback
        let filtered = combined.filter { track in
            let titleLower = track.title.lowercased()
            // Filter out long DJ mixes or non-song podcasts (> 12 min)
            if track.duration > 720 { return false }
            if titleLower.contains("#shorts") && track.duration > 0 && track.duration < 55 { return false }
            return true
        }
        return deduplicateTracks(filtered)
    }

    /// 3. Because You Listened: related tracks seeded from most recently played online track via youtubei/v1/next.
    func fetchRelatedTracks(videoId: String, limit: Int = 20) async -> [Track] {
        guard !videoId.isEmpty else { return [] }
        do {
            let json = try await postJSON(
                endpoint: "next",
                body: [
                    "context": webRemixContext(),
                    "videoId": videoId,
                    "playlistId": "RDAMVM\(videoId)",
                    "isAudioOnly": true,
                    "enablePersistentPlaylistPanel": true
                ],
                isMusic: true
            )
            let tracks = extractNextPanelTracks(from: json)
                .filter { $0.id != videoId }
            return Array(deduplicateTracks(tracks).prefix(limit))
        } catch {
            return []
        }
    }

    /// 4. Personalized & regional shelves from FEmusic_home and FEmusic_explore.
    func fetchHomeAndExploreShelves() async -> [HomeShelf] {
        async let homeShelvesTask: [HomeShelf] = {
            do {
                let json = try await self.postJSON(
                    endpoint: "browse",
                    body: [
                        "context": self.webRemixContext(),
                        "browseId": "FEmusic_home"
                    ],
                    isMusic: true
                )
                return self.extractMusicShelves(from: json)
            } catch {
                return []
            }
        }()

        async let exploreShelvesTask: [HomeShelf] = {
            do {
                let json = try await self.postJSON(
                    endpoint: "browse",
                    body: [
                        "context": self.webRemixContext(),
                        "browseId": "FEmusic_explore"
                    ],
                    isMusic: true
                )
                return self.extractMusicShelves(from: json)
            } catch {
                return []
            }
        }()

        let merged = await homeShelvesTask + exploreShelvesTask
        var seenTitles = Set<String>()
        var uniqueShelves: [HomeShelf] = []
        for shelf in merged where !shelf.tracks.isEmpty {
            let key = shelf.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !seenTitles.contains(key) else { continue }
            seenTitles.insert(key)
            uniqueShelves.append(shelf)
        }
        return uniqueShelves
    }

    /// Live Mood / Genre Feed
    func fetchMoodShelves(for mood: MoodChip) async -> [HomeShelf] {
        switch mood {
        case .newReleases:
            async let releases = fetchNewReleases()
            async let sinhalaDrops = fetchJustDroppedSinhala()
            var shelves: [HomeShelf] = []
            let rel = await releases
            if !rel.isEmpty {
                shelves.append(HomeShelf(id: "mood_new_releases", title: "New Releases", subtitle: "Fresh drops today & this week", tracks: rel, style: .featuredDrops))
            }
            let sin = await sinhalaDrops
            if !sin.isEmpty {
                shelves.append(HomeShelf(id: "mood_sinhala_new", title: "Just Dropped • Sinhala", subtitle: "Sri Lanka's newest uploads", tracks: sin, style: .featuredDrops))
            }
            return shelves

        case .sinhala:
            async let drops = fetchJustDroppedSinhala()
            async let topSinhala = search(query: "sinhala hits songs", filter: .songs)
            var shelves: [HomeShelf] = []
            let d = await drops
            if !d.isEmpty {
                shelves.append(HomeShelf(id: "mood_sinhala_drops", title: "Just Dropped • Sinhala", subtitle: "Uploaded today & this week", tracks: d, style: .featuredDrops))
            }
            let top = await topSinhala.tracks
            if !top.isEmpty {
                shelves.append(HomeShelf(id: "mood_sinhala_hits", title: "Trending Sinhala Hits", subtitle: "Popular across Sri Lanka", tracks: top, style: .horizontalCards))
            }
            return shelves

        default:
            async let songsBundle = search(query: mood.searchQuery, filter: .songs)
            async let latestBundle = search(query: mood.searchQuery, filter: .latest)
            var shelves: [HomeShelf] = []
            let songs = await songsBundle.tracks
            if !songs.isEmpty {
                shelves.append(HomeShelf(id: "mood_\(mood.rawValue)_top", title: "Top \(mood.rawValue) Tracks", subtitle: "Curated live from YouTube Music", tracks: songs, style: .horizontalCards))
            }
            let latest = await latestBundle.tracks
            if !latest.isEmpty {
                shelves.append(HomeShelf(id: "mood_\(mood.rawValue)_latest", title: "Fresh \(mood.rawValue) Uploads", subtitle: "Recently released", tracks: latest, style: .featuredDrops))
            }
            return shelves
        }
    }

    // MARK: - Search & Suggestions

    func fetchSearchSuggestions(query: String) async -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        do {
            let json = try await postJSON(
                endpoint: "music/get_search_suggestions",
                body: [
                    "context": webRemixContext(),
                    "input": trimmed
                ],
                isMusic: true
            )
            var suggestions: [String] = []
            findDictionaries(in: json, matchingKey: "searchSuggestionRenderer") { renderer in
                if let text = self.extractText(from: renderer["suggestion"]) {
                    suggestions.append(text)
                }
            }
            return Array(NSOrderedSet(array: suggestions).compactMap { $0 as? String }.prefix(8))
        } catch {
            return []
        }
    }

    func search(query: String, filter: SearchFilter) async -> SearchResultsBundle {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SearchResultsBundle() }

        switch filter {
        case .all:
            async let songsBundle = search(query: trimmed, filter: .songs)
            async let artistsList = searchYTMusicArtists(query: trimmed)
            async let albumsList = searchYTMusicAlbums(query: trimmed)
            return SearchResultsBundle(
                tracks: await songsBundle.tracks,
                albums: await albumsList,
                artists: await artistsList
            )

        case .songs:
            // Merge YT Music Songs catalog with fresh this-week YouTube uploads
            // so brand-new songs released hours ago always show up.
            async let musicSongs = searchYTMusicTracks(
                query: trimmed,
                params: "EgWKAQIIAWoKEAkQBRAKEAMQBA=="
            )
            async let freshUploads = searchYouTubeDrops(
                query: trimmed,
                params: "CAISBAgDEAE=",
                regionOverride: nil,
                limit: 10
            )

            let catalog = await musicSongs
            let fresh = await freshUploads
            // Interleave top catalog matches with ultra-fresh drops
            var merged: [Track] = []
            let topCatalog = Array(catalog.prefix(6))
            let restCatalog = Array(catalog.dropFirst(6))
            merged.append(contentsOf: topCatalog)
            merged.append(contentsOf: fresh.prefix(6))
            merged.append(contentsOf: restCatalog)
            merged.append(contentsOf: fresh.dropFirst(6))
            return SearchResultsBundle(tracks: deduplicateTracks(merged))

        case .latest:
            // Strictly sorted by Upload Date (sp = CAI%3D -> "CAI=")
            let latest = await searchYouTubeDrops(
                query: trimmed,
                params: "CAI=",
                regionOverride: nil,
                limit: 25
            )
            return SearchResultsBundle(tracks: deduplicateTracks(latest))

        case .videos:
            async let ytMusicVideos = searchYTMusicTracks(
                query: trimmed,
                params: "EgWKAQIQAWoKEAkQBRAKEAMQBA=="
            )
            async let youtubeVideos = searchYouTubeDrops(
                query: "\(trimmed) official music video",
                params: nil,
                regionOverride: nil,
                limit: 15
            )
            let merged = await ytMusicVideos + youtubeVideos
            return SearchResultsBundle(tracks: deduplicateTracks(merged))

        case .albums:
            let albums = await searchYTMusicAlbums(query: trimmed)
            return SearchResultsBundle(albums: albums)

        case .artists:
            let artists = await searchYTMusicArtists(query: trimmed)
            return SearchResultsBundle(artists: artists)
        }
    }

    private func searchYTMusicTracks(query: String, params: String?) async -> [Track] {
        var body: [String: Any] = [
            "context": webRemixContext(),
            "query": query
        ]
        if let params {
            body["params"] = params
        }
        do {
            let json = try await postJSON(endpoint: "search", body: body, isMusic: true)
            let tracks = extractAllTracksFallback(from: json)
            return deduplicateTracks(tracks)
        } catch {
            return []
        }
    }

    private func searchYouTubeDrops(
        query: String,
        params: String?,
        regionOverride: String?,
        limit: Int
    ) async -> [Track] {
        var body: [String: Any] = [
            "context": webContext(regionOverride: regionOverride),
            "query": query
        ]
        if let params {
            body["params"] = params
        }
        do {
            let json = try await postJSON(
                endpoint: "search",
                body: body,
                isMusic: false,
                clientNameHeader: "1",
                clientVersionHeader: "2.20250101.00.00"
            )
            var results: [Track] = []
            findDictionaries(in: json, matchingKey: "videoRenderer") { renderer in
                if let track = self.parseVideoRenderer(renderer) {
                    results.append(track)
                }
            }
            return Array(deduplicateTracks(results).prefix(limit))
        } catch {
            return []
        }
    }

    private func searchYTMusicAlbums(query: String) async -> [AlbumItem] {
        do {
            let json = try await postJSON(
                endpoint: "search",
                body: [
                    "context": webRemixContext(),
                    "query": query,
                    "params": "EgWKAQIYAWoKEAkQBRAKEAMQBA=="
                ],
                isMusic: true
            )
            var albums: [AlbumItem] = []
            findDictionaries(in: json, matchingKey: "musicResponsiveListItemRenderer") { renderer in
                guard let nav = renderer["navigationEndpoint"] as? [String: Any],
                      let browse = nav["browseEndpoint"] as? [String: Any],
                      let browseId = browse["browseId"] as? String else { return }

                let columns = self.extractFlexColumnTexts(from: renderer)
                let title = columns.first ?? "Unknown Album"
                let secondaryParts = columns.dropFirst().flatMap { $0.components(separatedBy: " • ") }
                let artist = secondaryParts.first(where: { !$0.isEmpty && $0.lowercased() != "album" && $0.lowercased() != "single" && $0.lowercased() != "ep" && Int($0) == nil }) ?? "Various Artists"
                let year = secondaryParts.first(where: { $0.count == 4 && Int($0) != nil })
                let artwork = self.extractThumbnailURL(from: renderer["thumbnail"])

                albums.append(AlbumItem(id: browseId, title: title, artist: artist, year: year, artworkURL: artwork))
            }
            var seen = Set<String>()
            return albums.filter { seen.insert($0.id).inserted }
        } catch {
            return []
        }
    }

    private func searchYTMusicArtists(query: String) async -> [ArtistItem] {
        do {
            let json = try await postJSON(
                endpoint: "search",
                body: [
                    "context": webRemixContext(),
                    "query": query,
                    "params": "EgWKAQIgAWoKEAkQBRAKEAMQBA=="
                ],
                isMusic: true
            )
            var artists: [ArtistItem] = []
            findDictionaries(in: json, matchingKey: "musicResponsiveListItemRenderer") { renderer in
                guard let nav = renderer["navigationEndpoint"] as? [String: Any],
                      let browse = nav["browseEndpoint"] as? [String: Any],
                      let browseId = browse["browseId"] as? String else { return }

                let columns = self.extractFlexColumnTexts(from: renderer)
                let name = columns.first ?? "Unknown Artist"
                let subtitle = columns.dropFirst().first
                let artwork = self.extractThumbnailURL(from: renderer["thumbnail"])
                artists.append(ArtistItem(id: browseId, name: name, subscribersText: subtitle, artworkURL: artwork))
            }
            var seen = Set<String>()
            return artists.filter { seen.insert($0.id).inserted }
        } catch {
            return []
        }
    }

    // MARK: - Browse Album / Artist / Playlist (with Continuations)

    func fetchBrowseTracks(browseId: String) async -> (title: String?, tracks: [Track]) {
        do {
            let json = try await postJSON(
                endpoint: "browse",
                body: [
                    "context": webRemixContext(),
                    "browseId": browseId
                ],
                isMusic: true
            )
            let headerTitle = extractHeaderTitle(from: json)
            let tracks = deduplicateTracks(extractAllTracksFallback(from: json))
            return (headerTitle, tracks)
        } catch {
            return (nil, [])
        }
    }

    struct ArtistProfileResult: Sendable {
        let name: String
        let artworkURL: URL?
        let topSongs: [Track]
        let latestReleases: [Track]
        let allSongs: [Track]
    }

    func fetchArtistProfile(name: String, browseId: String?) async -> ArtistProfileResult {
        async let browseTask: [Track] = {
            if let bid = browseId, !bid.isEmpty {
                return await self.fetchBrowseTracks(browseId: bid).tracks
            }
            return []
        }()
        async let topSearch = searchYTMusicTracks(query: name, params: "EgWKAQIIAWoKEAkQBRAKEAMQBA==")
        async let latestSearch = searchYouTubeDrops(query: "\(name) official audio OR song", params: "CAI=", regionOverride: nil, limit: 15)

        let (browsed, top, latest) = await (browseTask, topSearch, latestSearch)
        let mergedTop = deduplicateTracks(browsed + top)
        let mergedAll = deduplicateTracks(mergedTop + latest)
        let art = mergedTop.first?.highResArtworkURL ?? mergedAll.first?.highResArtworkURL

        return ArtistProfileResult(
            name: name,
            artworkURL: art,
            topSongs: Array(mergedTop.prefix(12)),
            latestReleases: Array(latest.prefix(12)),
            allSongs: mergedAll
        )
    }

    /// Fetches all full songs from a YouTube / YouTube Music playlist ID, following continuation tokens.
    func fetchYouTubePlaylist(
        playlistId: String,
        onProgress: (@Sendable (Int, String?) -> Void)? = nil
    ) async throws -> (title: String, tracks: [Track]) {
        let normalizedBrowseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"

        // Primary: YouTube Web browse (most reliable for full public playlists + continuations)
        let firstJSON = try await postJSON(
            endpoint: "browse",
            body: [
                "context": webContext(),
                "browseId": normalizedBrowseId
            ],
            isMusic: false,
            clientNameHeader: "1",
            clientVersionHeader: "2.20250101.00.00"
        )

        var playlistTitle = extractHeaderTitle(from: firstJSON) ?? "Imported YouTube Playlist"
        var collected: [Track] = extractPlaylistVideos(from: firstJSON)
        onProgress?(collected.count, playlistTitle)

        var continuationToken = extractContinuationToken(from: firstJSON)
        var pageCount = 0

        while let token = continuationToken, pageCount < 15 {
            pageCount += 1
            let contJSON = try await postJSON(
                endpoint: "browse",
                body: [
                    "context": webContext(),
                    "continuation": token
                ],
                isMusic: false,
                clientNameHeader: "1",
                clientVersionHeader: "2.20250101.00.00"
            )
            let nextBatch = extractPlaylistVideos(from: contJSON)
            if nextBatch.isEmpty { break }
            collected.append(contentsOf: nextBatch)
            onProgress?(collected.count, playlistTitle)
            continuationToken = extractContinuationToken(from: contJSON)
        }

        // Fallback to YouTube Music browse if web returned empty
        if collected.isEmpty {
            let musicRes = await fetchBrowseTracks(browseId: normalizedBrowseId)
            if let t = musicRes.title, !t.isEmpty {
                playlistTitle = t
            }
            collected = musicRes.tracks
            onProgress?(collected.count, playlistTitle)
        }

        return (playlistTitle, deduplicateTracks(collected))
    }

    // MARK: - Direct Audio Stream Resolution

    func resolveAudioStream(videoId: String, quality: AudioQuality) async throws -> ResolvedAudioStream {
        // Multi-client strategy to obtain direct playable iOS AVFoundation-compatible streams (M4A AAC or HLS)
        let strategies: [(name: String, isMusic: Bool, body: [String: Any], ua: String, clientId: String, clientVer: String)] = [
            (
                "IOS",
                false,
                [
                    "context": iosPlayerContext(),
                    "videoId": videoId,
                    "contentCheckOk": true,
                    "racyCheckOk": true
                ],
                iosClientUserAgent,
                "5",
                "19.45.4"
            ),
            (
                "ANDROID_VR",
                false,
                [
                    "context": androidVRPlayerContext(),
                    "videoId": videoId,
                    "contentCheckOk": true,
                    "racyCheckOk": true
                ],
                androidVRUserAgent,
                "28",
                "1.60.19"
            ),
            (
                "TV_EMBEDDED",
                false,
                [
                    "context": tvEmbeddedPlayerContext(),
                    "videoId": videoId,
                    "contentCheckOk": true,
                    "racyCheckOk": true
                ],
                webRemixUserAgent,
                "85",
                "2.0"
            ),
            (
                "WEB_REMIX",
                true,
                [
                    "context": webRemixContext(),
                    "videoId": videoId,
                    "contentCheckOk": true,
                    "racyCheckOk": true
                ],
                webRemixUserAgent,
                "67",
                "1.20250101.01.00"
            )
        ]

        var lastErrorReason = "No playable audio format returned."

        for strategy in strategies {
            do {
                let json = try await postJSON(
                    endpoint: "player",
                    body: strategy.body,
                    isMusic: strategy.isMusic,
                    customUserAgent: strategy.ua,
                    clientNameHeader: strategy.clientId,
                    clientVersionHeader: strategy.clientVer
                )

                if let playability = json["playabilityStatus"] as? [String: Any],
                   let status = playability["status"] as? String,
                   status != "OK" {
                    lastErrorReason = (playability["reason"] as? String) ?? status
                    continue
                }

                guard let streamingData = json["streamingData"] as? [String: Any] else {
                    continue
                }

                let videoDetails = json["videoDetails"] as? [String: Any]
                let lengthSeconds = Double((videoDetails?["lengthSeconds"] as? String) ?? "0") ?? 0

                if let chosen = selectBestAudioFormat(
                    from: streamingData,
                    quality: quality,
                    fallbackDuration: lengthSeconds,
                    userAgent: strategy.ua
                ) {
                    return chosen
                }
            } catch {
                lastErrorReason = error.localizedDescription
                continue
            }
        }

        throw InnerTubeError.streamUnavailable(lastErrorReason)
    }

    private func selectBestAudioFormat(
        from streamingData: [String: Any],
        quality: AudioQuality,
        fallbackDuration: TimeInterval,
        userAgent: String
    ) -> ResolvedAudioStream? {
        let adaptiveFormats = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []
        let muxedFormats = streamingData["formats"] as? [[String: Any]] ?? []

        struct Candidate {
            let url: URL
            let mimeType: String
            let bitrate: Int
            let contentLength: Int64?
            let duration: TimeInterval
            let isAAC: Bool
            let isAudioOnly: Bool
        }

        func parseCandidates(_ list: [[String: Any]], isAudioOnlyList: Bool) -> [Candidate] {
            list.compactMap { fmt in
                guard let urlStr = fmt["url"] as? String,
                      let url = URL(string: urlStr),
                      let mimeType = fmt["mimeType"] as? String else { return nil }

                let lowerMime = mimeType.lowercased()
                let isAudio = lowerMime.hasPrefix("audio/")
                let isMP4Muxed = !isAudioOnlyList && lowerMime.contains("video/mp4")
                guard isAudio || isMP4Muxed else { return nil }

                // AVFoundation natively decodes audio/mp4 (AAC mp4a) smoothly on iOS
                let isAAC = lowerMime.contains("mp4a") || lowerMime.contains("audio/mp4")
                let bitrate = (fmt["averageBitrate"] as? Int) ?? (fmt["bitrate"] as? Int) ?? 128_000
                let contentLength = (fmt["contentLength"] as? String).flatMap(Int64.init)
                let durationMs = (fmt["approxDurationMs"] as? String).flatMap(Double.init) ?? (fallbackDuration * 1000)

                return Candidate(
                    url: url,
                    mimeType: mimeType,
                    bitrate: bitrate,
                    contentLength: contentLength,
                    duration: durationMs / 1000.0,
                    isAAC: isAAC,
                    isAudioOnly: isAudio
                )
            }
        }

        let audioCandidates = parseCandidates(adaptiveFormats, isAudioOnlyList: true)
        let aacAudioOnly = audioCandidates.filter { $0.isAudioOnly && $0.isAAC }
        let pool: [Candidate]

        if !aacAudioOnly.isEmpty {
            pool = aacAudioOnly
        } else {
            let muxed = parseCandidates(muxedFormats, isAudioOnlyList: false)
            if !muxed.isEmpty {
                pool = muxed
            } else {
                pool = audioCandidates
            }
        }

        if !pool.isEmpty {
            let sorted = pool.sorted { $0.bitrate < $1.bitrate }
            let picked: Candidate
            switch quality {
            case .low:
                picked = sorted.first!
            case .normal:
                picked = sorted.min(by: { abs($0.bitrate - 128_000) < abs($1.bitrate - 128_000) }) ?? sorted.last!
            case .high:
                picked = sorted.min(by: { abs($0.bitrate - 192_000) < abs($1.bitrate - 192_000) }) ?? sorted.last!
            case .best:
                picked = sorted.last!
            }
            return ResolvedAudioStream(
                url: picked.url,
                mimeType: picked.mimeType,
                bitrate: picked.bitrate,
                contentLength: picked.contentLength,
                duration: picked.duration,
                isHLS: false,
                userAgent: userAgent
            )
        }

        // Fallback to HLS manifest URL (natively supported by AVPlayer on iOS)
        if let hlsStr = streamingData["hlsManifestUrl"] as? String,
           let hlsURL = URL(string: hlsStr) {
            return ResolvedAudioStream(
                url: hlsURL,
                mimeType: "application/x-mpegURL",
                bitrate: quality.targetBitrate,
                contentLength: nil,
                duration: fallbackDuration,
                isHLS: true,
                userAgent: userAgent
            )
        }

        return nil
    }

    // MARK: - JSON Parsing Helpers (musicCarouselShelfRenderer, musicShelfRenderer, gridRenderer)

    private func extractMusicShelves(from json: [String: Any]) -> [HomeShelf] {
        var shelves: [HomeShelf] = []

        // 1. musicCarouselShelfRenderer
        findDictionaries(in: json, matchingKey: "musicCarouselShelfRenderer") { renderer in
            let header = (renderer["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
            let title = self.extractText(from: header?["title"]) ?? "Featured"
            let subtitle = self.extractText(from: header?["strapline"])
            let contents = renderer["contents"] as? [[String: Any]] ?? []
            var tracks: [Track] = []
            for item in contents {
                if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any],
                   let track = self.parseMusicTwoRowItem(twoRow) {
                    tracks.append(track)
                } else if let listItem = item["musicResponsiveListItemRenderer"] as? [String: Any],
                          let track = self.parseMusicResponsiveListItem(listItem) {
                    tracks.append(track)
                }
            }
            let deduped = self.deduplicateTracks(tracks)
            if !deduped.isEmpty {
                shelves.append(HomeShelf(
                    id: "carousel_\(title)_\(shelves.count)",
                    title: title,
                    subtitle: subtitle,
                    tracks: deduped,
                    style: .horizontalCards
                ))
            }
        }

        // 2. musicShelfRenderer
        findDictionaries(in: json, matchingKey: "musicShelfRenderer") { renderer in
            let title = self.extractText(from: renderer["title"]) ?? "Songs"
            let contents = renderer["contents"] as? [[String: Any]] ?? []
            var tracks: [Track] = []
            for item in contents {
                if let listItem = item["musicResponsiveListItemRenderer"] as? [String: Any],
                   let track = self.parseMusicResponsiveListItem(listItem) {
                    tracks.append(track)
                }
            }
            let deduped = self.deduplicateTracks(tracks)
            if !deduped.isEmpty {
                shelves.append(HomeShelf(
                    id: "shelf_\(title)_\(shelves.count)",
                    title: title,
                    subtitle: nil,
                    tracks: deduped,
                    style: .compactList
                ))
            }
        }

        // 3. gridRenderer (frequently used in FEmusic_new_releases & FEmusic_explore)
        findDictionaries(in: json, matchingKey: "gridRenderer") { renderer in
            let header = (renderer["header"] as? [String: Any])?["gridHeaderRenderer"] as? [String: Any]
            let title = self.extractText(from: header?["title"]) ?? "New Releases"
            let items = renderer["items"] as? [[String: Any]] ?? []
            var tracks: [Track] = []
            for item in items {
                if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any],
                   let track = self.parseMusicTwoRowItem(twoRow) {
                    tracks.append(track)
                } else if let listItem = item["musicResponsiveListItemRenderer"] as? [String: Any],
                          let track = self.parseMusicResponsiveListItem(listItem) {
                    tracks.append(track)
                }
            }
            let deduped = self.deduplicateTracks(tracks)
            if !deduped.isEmpty {
                shelves.append(HomeShelf(
                    id: "grid_\(title)_\(shelves.count)",
                    title: title,
                    subtitle: nil,
                    tracks: deduped,
                    style: .horizontalCards
                ))
            }
        }

        return shelves
    }

    private func extractAllTracksFallback(from json: [String: Any]) -> [Track] {
        var tracks: [Track] = []
        findDictionaries(in: json, matchingKey: "musicResponsiveListItemRenderer") { renderer in
            if let track = self.parseMusicResponsiveListItem(renderer) {
                tracks.append(track)
            }
        }
        findDictionaries(in: json, matchingKey: "musicTwoRowItemRenderer") { renderer in
            if let track = self.parseMusicTwoRowItem(renderer) {
                tracks.append(track)
            }
        }
        return tracks
    }

    private func extractNextPanelTracks(from json: [String: Any]) -> [Track] {
        var tracks: [Track] = []
        findDictionaries(in: json, matchingKey: "playlistPanelVideoRenderer") { renderer in
            guard let videoId = renderer["videoId"] as? String, !videoId.isEmpty else { return }
            let title = self.extractText(from: renderer["title"]) ?? "Unknown Track"
            let artist = self.extractText(from: renderer["shortBylineText"])
                ?? self.extractText(from: renderer["longBylineText"])
                ?? "Unknown Artist"
            let durationStr = self.extractText(from: renderer["lengthText"]) ?? ""
            let duration = self.parseDurationString(durationStr)
            let artwork = self.extractThumbnailURL(from: renderer["thumbnail"])
                ?? URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")
            tracks.append(Track(
                id: videoId,
                title: title,
                artist: self.cleanArtistString(artist),
                duration: duration,
                artworkURL: artwork,
                sourceType: .youtubeMusic
            ))
        }
        return tracks
    }

    private func extractPlaylistVideos(from json: [String: Any]) -> [Track] {
        var tracks: [Track] = []
        findDictionaries(in: json, matchingKey: "playlistVideoRenderer") { renderer in
            guard let videoId = renderer["videoId"] as? String, !videoId.isEmpty else { return }
            let title = self.extractText(from: renderer["title"]) ?? "Unknown Track"
            if title == "[Deleted video]" || title == "[Private video]" { return }
            let artist = self.extractText(from: renderer["shortBylineText"]) ?? "Unknown Artist"
            let lengthSeconds = (renderer["lengthSeconds"] as? String).flatMap(Double.init)
                ?? self.parseDurationString(self.extractText(from: renderer["lengthText"]) ?? "")
            let artwork = self.extractThumbnailURL(from: renderer["thumbnail"])
                ?? URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")

            tracks.append(Track(
                id: videoId,
                title: title,
                artist: self.cleanArtistString(artist),
                duration: lengthSeconds,
                artworkURL: artwork,
                sourceType: .youtubeMusic
            ))
        }
        return tracks
    }

    private func extractContinuationToken(from json: [String: Any]) -> String? {
        var token: String?
        findDictionaries(in: json, matchingKey: "continuationCommand") { cmd in
            if token == nil, let t = cmd["token"] as? String, !t.isEmpty {
                token = t
            }
        }
        return token
    }

    private func parseMusicResponsiveListItem(_ renderer: [String: Any]) -> Track? {
        guard let videoId = extractVideoId(from: renderer), !videoId.isEmpty else { return nil }
        let columns = extractFlexColumnTexts(from: renderer)
        let title = columns.first ?? "Unknown Track"

        var artist = "Unknown Artist"
        var album: String?
        var duration: TimeInterval = 0

        if columns.count > 1 {
            let parts = columns[1]
                .components(separatedBy: " • ")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            var meaningfulParts: [String] = []
            for part in parts {
                let lower = part.lowercased()
                if lower == "song" || lower == "video" || lower.contains("views") || lower.contains("plays") {
                    continue
                }
                let parsedDur = parseDurationString(part)
                if parsedDur > 0 {
                    duration = parsedDur
                } else {
                    meaningfulParts.append(part)
                }
            }
            if let firstArtist = meaningfulParts.first {
                artist = firstArtist
            }
            if meaningfulParts.count > 1 {
                album = meaningfulParts[1]
            }
        }

        if duration == 0, let fixedCols = renderer["fixedColumns"] as? [[String: Any]] {
            for col in fixedCols {
                if let colRenderer = col["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any],
                   let durText = extractText(from: colRenderer["text"]) {
                    let parsed = parseDurationString(durText)
                    if parsed > 0 {
                        duration = parsed
                        break
                    }
                }
            }
        }

        let artwork = extractThumbnailURL(from: renderer["thumbnail"])
            ?? URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")

        return Track(
            id: videoId,
            title: title,
            artist: cleanArtistString(artist),
            album: album,
            duration: duration,
            artworkURL: artwork,
            sourceType: .youtubeMusic
        )
    }

    private func parseMusicTwoRowItem(_ renderer: [String: Any]) -> Track? {
        guard let videoId = extractVideoId(from: renderer), !videoId.isEmpty else { return nil }
        let title = extractText(from: renderer["title"]) ?? "Unknown Track"
        let subtitle = extractText(from: renderer["subtitle"]) ?? "Unknown Artist"
        let subtitleParts = subtitle
            .components(separatedBy: " • ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { part in
                let l = part.lowercased()
                return !part.isEmpty && l != "song" && l != "video" && l != "single" && !l.contains("views") && !l.contains("plays")
            }
        let artist = subtitleParts.first ?? subtitle
        let artwork = extractThumbnailURL(from: renderer["thumbnailRenderer"])
            ?? URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")

        return Track(
            id: videoId,
            title: title,
            artist: cleanArtistString(artist),
            duration: 0,
            artworkURL: artwork,
            sourceType: .youtubeMusic
        )
    }

    private func parseVideoRenderer(_ renderer: [String: Any]) -> Track? {
        guard let videoId = renderer["videoId"] as? String, !videoId.isEmpty else { return nil }
        let title = extractText(from: renderer["title"]) ?? "Unknown Track"
        let artist = extractText(from: renderer["ownerText"])
            ?? extractText(from: renderer["shortBylineText"])
            ?? "YouTube"
        let lengthText = extractText(from: renderer["lengthText"]) ?? ""
        let duration = parseDurationString(lengthText)
        let publishedText = extractText(from: renderer["publishedTimeText"])
        let artwork = extractThumbnailURL(from: renderer["thumbnail"])
            ?? URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")

        return Track(
            id: videoId,
            title: title,
            artist: cleanArtistString(artist),
            duration: duration,
            artworkURL: artwork,
            publishedText: publishedText,
            sourceType: .youtubeVideo
        )
    }

    // MARK: - Recursive Tree Utilities

    private func findDictionaries(
        in node: Any,
        matchingKey key: String,
        handler: ([String: Any]) -> Void
    ) {
        if let dict = node as? [String: Any] {
            if let matched = dict[key] as? [String: Any] {
                handler(matched)
            }
            for (_, value) in dict {
                findDictionaries(in: value, matchingKey: key, handler: handler)
            }
        } else if let array = node as? [Any] {
            for element in array {
                findDictionaries(in: element, matchingKey: key, handler: handler)
            }
        }
    }

    private func extractVideoId(from dict: [String: Any]) -> String? {
        if let playlistItemData = dict["playlistItemData"] as? [String: Any],
           let vid = playlistItemData["videoId"] as? String, !vid.isEmpty {
            return vid
        }
        if let nav = dict["navigationEndpoint"] as? [String: Any],
           let watch = nav["watchEndpoint"] as? [String: Any],
           let vid = watch["videoId"] as? String, !vid.isEmpty {
            return vid
        }
        var found: String?
        findDictionaries(in: dict, matchingKey: "watchEndpoint") { watch in
            if found == nil, let vid = watch["videoId"] as? String, !vid.isEmpty {
                found = vid
            }
        }
        return found
    }

    private func extractFlexColumnTexts(from renderer: [String: Any]) -> [String] {
        guard let flexColumns = renderer["flexColumns"] as? [[String: Any]] else { return [] }
        return flexColumns.compactMap { col in
            guard let colRenderer = col["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] else { return nil }
            return extractText(from: colRenderer["text"])
        }
    }

    private func extractText(from node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let simpleText = dict["simpleText"] as? String, !simpleText.isEmpty {
            return simpleText
        }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    private func extractHeaderTitle(from json: [String: Any]) -> String? {
        var title: String?
        let headerKeys = [
            "playlistHeaderRenderer",
            "musicDetailHeaderRenderer",
            "musicResponsiveHeaderRenderer",
            "musicImmersiveHeaderRenderer",
            "pageHeaderViewModel"
        ]
        for key in headerKeys {
            findDictionaries(in: json, matchingKey: key) { header in
                if title == nil {
                    if let t = self.extractText(from: header["title"]) {
                        title = t
                    } else if let titleDict = header["title"] as? [String: Any],
                              let dynamicText = titleDict["dynamicTextViewModel"] as? [String: Any],
                              let textDict = dynamicText["text"] as? [String: Any],
                              let content = textDict["content"] as? String {
                        title = content
                    }
                }
            }
            if title != nil { break }
        }
        return title
    }

    private func extractThumbnailURL(from node: Any?) -> URL? {
        guard let node else { return nil }
        var bestURL: String?
        var maxWidth = -1

        func walk(_ current: Any) {
            if let dict = current as? [String: Any] {
                if let thumbnails = dict["thumbnails"] as? [[String: Any]] {
                    for thumb in thumbnails {
                        if let urlStr = thumb["url"] as? String {
                            let width = (thumb["width"] as? Int) ?? 0
                            if width >= maxWidth {
                                maxWidth = width
                                bestURL = urlStr
                            }
                        }
                    }
                }
                for (_, value) in dict {
                    walk(value)
                }
            } else if let array = current as? [Any] {
                for element in array {
                    walk(element)
                }
            }
        }
        walk(node)

        guard var urlStr = bestURL else { return nil }
        if urlStr.hasPrefix("//") {
            urlStr = "https:" + urlStr
        }
        return URL(string: urlStr)
    }

    private func parseDurationString(_ text: String) -> TimeInterval {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = trimmed.split(separator: ":").compactMap { Int($0) }
        guard !components.isEmpty else { return 0 }
        if components.count == 2 {
            return TimeInterval(components[0] * 60 + components[1])
        } else if components.count == 3 {
            return TimeInterval(components[0] * 3600 + components[1] * 60 + components[2])
        }
        return 0
    }

    private func cleanArtistString(_ artist: String) -> String {
        artist
            .replacingOccurrences(of: " - Topic", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func deduplicateTracks(_ tracks: [Track]) -> [Track] {
        var seen = Set<String>()
        var result: [Track] = []
        for track in tracks {
            if seen.insert(track.id).inserted {
                result.append(track)
            }
        }
        return result
    }
}
