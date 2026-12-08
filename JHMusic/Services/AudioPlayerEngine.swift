import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
@Observable
final class AudioPlayerEngine {
    static let shared = AudioPlayerEngine()

    // MARK: - Published Playback State
    var currentTrack: Track?
    var queue: [Track] = []
    var currentIndex: Int = -1
    var isPlaying: Bool = false
    var isLoading: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var playbackError: String?
    var isUsingEQEngine: Bool = false

    // MARK: - Playback Preferences
    var shuffleEnabled: Bool = false
    var repeatMode: RepeatMode = .off
    var autoplayEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoplayEnabled, forKey: "jh_autoplay_enabled") }
    }
    var audioQuality: AudioQuality = .high {
        didSet { UserDefaults.standard.set(audioQuality.rawValue, forKey: "jh_audio_quality") }
    }
    var equalizerSettings: EqualizerSettings = EqualizerSettings() {
        didSet {
            saveEQSettings()
            applyEQToEngine()
            // If user turns EQ ON while currently streaming via AVPlayer and cached file is available, switch seamlessly
            if equalizerSettings.isEnabled && !isUsingEQEngine, let cachedURL = currentCachedFileURL {
                switchToAudioEngine(fileURL: cachedURL, seekTo: currentTime, shouldPlay: isPlaying)
            }
        }
    }

    // Callback invoked when a track starts playing (used for Play History & "Because You Listened")
    var onTrackStarted: ((Track) -> Void)?

    // MARK: - Hybrid Playback Backends
    private var avPlayer: AVPlayer?
    private var timeObserverToken: Any?
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailedObserver: NSObjectProtocol?

    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 6) // Band 0: Low-Shelf Bass Boost + Bands 1..5: 5-Band EQ
    private var audioFile: AVAudioFile?
    private var engineStartFrame: AVAudioFramePosition = 0
    private var engineProgressTimer: Timer?
    private var enginePlaybackToken = UUID()
    private var isEngineConfigured = false

    private var currentStreamTask: Task<Void, Never>?
    private var backgroundCacheTask: Task<Void, Never>?
    private var autoplayFetchTask: Task<Void, Never>?
    private var currentCachedFileURL: URL?
    private var cachedArtworkImage: UIImage?

    private init() {
        loadPersistedSettings()
        configureAudioSession()
        configureAudioEngineGraph()
        setupRemoteCommands()
        observeAudioSessionNotifications()
    }

    // MARK: - Persistence

    private func loadPersistedSettings() {
        if UserDefaults.standard.object(forKey: "jh_autoplay_enabled") != nil {
            autoplayEnabled = UserDefaults.standard.bool(forKey: "jh_autoplay_enabled")
        }
        if let qualityRaw = UserDefaults.standard.string(forKey: "jh_audio_quality"),
           let q = AudioQuality(rawValue: qualityRaw) {
            audioQuality = q
        }
        if let data = UserDefaults.standard.data(forKey: "jh_eq_settings"),
           let decoded = try? JSONDecoder().decode(EqualizerSettings.self, from: data) {
            equalizerSettings = decoded
        }
    }

    private func saveEQSettings() {
        if let data = try? JSONEncoder().encode(equalizerSettings) {
            UserDefaults.standard.set(data, forKey: "jh_eq_settings")
        }
    }

    // MARK: - Audio Session & AVAudioEngine Graph

    func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("[AudioPlayerEngine] AudioSession setup error: \(error)")
        }
    }

    private func configureAudioEngineGraph() {
        guard !isEngineConfigured else { return }
        audioEngine.attach(playerNode)
        audioEngine.attach(eqNode)

        // Band 0: Dedicated Low-Shelf Bass Boost at 80 Hz
        let bassBand = eqNode.bands[0]
        bassBand.filterType = .lowShelf
        bassBand.frequency = 80
        bassBand.bandwidth = 1.0
        bassBand.gain = 0
        bassBand.bypass = false

        // Bands 1..5: 5-Band Parametric EQ (60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz)
        let freqs = EqualizerSettings.bandFrequencies
        for idx in 0..<5 {
            let band = eqNode.bands[idx + 1]
            band.filterType = .parametric
            band.frequency = freqs[idx]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }

        audioEngine.connect(playerNode, to: eqNode, format: nil)
        audioEngine.connect(eqNode, to: audioEngine.mainMixerNode, format: nil)
        isEngineConfigured = true
        applyEQToEngine()
    }

    func applyEQToEngine() {
        eqNode.bypass = !equalizerSettings.isEnabled
        eqNode.bands[0].gain = equalizerSettings.isEnabled ? equalizerSettings.bassBoost : 0
        for idx in 0..<min(5, equalizerSettings.bandGains.count) {
            eqNode.bands[idx + 1].gain = equalizerSettings.isEnabled ? equalizerSettings.bandGains[idx] : 0
        }
    }

    func applyPreset(_ preset: EQPreset) {
        equalizerSettings.preset = preset
        if preset != .custom {
            equalizerSettings.bandGains = preset.defaultGains
            equalizerSettings.bassBoost = preset.defaultBassBoost
        }
    }

    func setBandGain(index: Int, gain: Float) {
        guard index >= 0 && index < 5 else { return }
        var gains = equalizerSettings.bandGains
        gains[index] = max(-12, min(12, gain))
        equalizerSettings.bandGains = gains
        equalizerSettings.preset = .custom
    }

    func resetEqualizer() {
        equalizerSettings.preset = .flat
        equalizerSettings.bandGains = [0, 0, 0, 0, 0]
        equalizerSettings.bassBoost = 0
    }

    // MARK: - Queue & Playback API

    func play(track: Track, in contextQueue: [Track]? = nil) {
        if let contextQueue, !contextQueue.isEmpty {
            queue = contextQueue
            if let idx = queue.firstIndex(where: { $0.id == track.id }) {
                currentIndex = idx
            } else {
                queue.insert(track, at: 0)
                currentIndex = 0
            }
        } else if let idx = queue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = idx
        } else {
            queue = [track]
            currentIndex = 0
        }
        startTrack(track)
    }

    func playQueue(_ tracks: [Track], startIndex: Int = 0, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        if shuffled {
            shuffleEnabled = true
            queue = tracks.shuffled()
            currentIndex = 0
        } else {
            queue = tracks
            currentIndex = max(0, min(startIndex, tracks.count - 1))
        }
        startTrack(queue[currentIndex])
    }

    func playNext(_ track: Track) {
        if queue.isEmpty || currentIndex < 0 {
            play(track: track)
            return
        }
        let insertIndex = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIndex)
    }

    func addToQueue(_ track: Track) {
        if queue.isEmpty {
            play(track: track)
            return
        }
        queue.append(track)
    }

    func moveQueueItem(from source: IndexSet, to destination: Int) {
        let currentID = currentTrack?.id
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentID, let newIndex = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIndex
        }
    }

    func removeQueueItem(at offsets: IndexSet) {
        let currentID = currentTrack?.id
        queue.remove(atOffsets: offsets)
        if queue.isEmpty {
            stop()
            return
        }
        if let currentID, let newIndex = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIndex
        } else {
            currentIndex = min(max(0, currentIndex), queue.count - 1)
        }
    }

    func clearUpNext() {
        guard let current = currentTrack else {
            queue = []
            currentIndex = -1
            return
        }
        queue = [current]
        currentIndex = 0
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        if isUsingEQEngine {
            if playerNode.isPlaying {
                currentTime = computeEngineCurrentTime()
                playerNode.pause()
            }
            stopEngineTimer()
        } else {
            avPlayer?.pause()
        }
        isPlaying = false
        updateNowPlayingInfo()
    }

    func resume() {
        guard currentTrack != nil else { return }
        configureAudioSession()
        if isUsingEQEngine {
            do {
                if !audioEngine.isRunning {
                    try audioEngine.start()
                }
                playerNode.play()
                isPlaying = true
                startEngineTimer()
            } catch {
                playbackError = "Unable to resume audio engine: \(error.localizedDescription)"
            }
        } else {
            avPlayer?.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    func stop() {
        teardownBackends()
        currentTrack = nil
        isPlaying = false
        isLoading = false
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func nextTrack(userInitiated: Bool = true) {
        guard !queue.isEmpty else { return }

        if repeatMode == .one && !userInitiated, currentTrack != nil {
            seek(to: 0)
            resume()
            return
        }

        if shuffleEnabled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == currentIndex {
                nextIdx = (currentIndex + 1) % queue.count
            }
            currentIndex = nextIdx
            startTrack(queue[currentIndex])
            return
        }

        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startTrack(queue[currentIndex])
            maybePrefetchAutoplayIfNearEnd()
        } else if repeatMode == .all {
            currentIndex = 0
            startTrack(queue[currentIndex])
        } else if autoplayEnabled, let lastTrack = currentTrack, !lastTrack.isLocal {
            // Fetch related songs via youtubei/v1/next and continue endless radio
            isLoading = true
            Task { [weak self] in
                guard let self else { return }
                let related = await InnerTubeClient.shared.fetchRelatedTracks(videoId: lastTrack.id, limit: 15)
                let existingIDs = Set(self.queue.map(\.id))
                let fresh = related.filter { !existingIDs.contains($0.id) }
                if !fresh.isEmpty {
                    self.queue.append(contentsOf: fresh)
                    self.currentIndex += 1
                    self.startTrack(self.queue[self.currentIndex])
                } else {
                    self.isLoading = false
                    self.pause()
                }
            }
        } else {
            pause()
            seek(to: 0)
        }
    }

    func previousTrack() {
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        if currentIndex > 0 {
            currentIndex -= 1
            startTrack(queue[currentIndex])
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            startTrack(queue[currentIndex])
        } else {
            seek(to: 0)
        }
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, duration > 0 ? duration : time))
        currentTime = clamped

        if isUsingEQEngine {
            scheduleEnginePlayback(from: clamped, autoPlay: isPlaying)
        } else if let player = avPlayer {
            let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
            player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        updateNowPlayingInfo()
    }

    // MARK: - Track Start & Resolution

    private func startTrack(_ track: Track) {
        currentStreamTask?.cancel()
        backgroundCacheTask?.cancel()
        teardownBackends()

        currentTrack = track
        currentTime = 0
        duration = track.duration
        playbackError = nil
        isLoading = true
        currentCachedFileURL = nil
        cachedArtworkImage = nil

        configureAudioSession()
        onTrackStarted?(track)
        loadNowPlayingArtwork(for: track)
        updateNowPlayingInfo()
        maybePrefetchAutoplayIfNearEnd()

        // 1. Check Offline Download or Local Device Audio first (instant, works offline with full 5-band EQ)
        if let localURL = resolveLocalFileURL(for: track) {
            currentCachedFileURL = localURL
            playViaAudioEngine(fileURL: localURL, startTime: 0, autoPlay: true)
            return
        }

        // 2. Check Streaming Cache for already-cached online track (instant + full 5-band EQ)
        let streamCacheURL = CacheManager.shared.cachedAudioURL(for: track.id)
        if FileManager.default.fileExists(atPath: streamCacheURL.path) {
            currentCachedFileURL = streamCacheURL
            playViaAudioEngine(fileURL: streamCacheURL, startTime: 0, autoPlay: true)
            return
        }

        // 3. Resolve Live YouTube Audio Stream via InnerTubeClient
        currentStreamTask = Task { [weak self] in
            guard let self else { return }
            do {
                let resolved = try await InnerTubeClient.shared.resolveAudioStream(
                    videoId: track.id,
                    quality: self.audioQuality
                )
                guard !Task.isCancelled else { return }
                if resolved.duration > 0 {
                    self.duration = resolved.duration
                }
                self.playViaAVPlayer(stream: resolved, track: track)

                // Concurrently cache non-HLS audio streams to StreamCache for EQ DSP & instant replay
                if !resolved.isHLS {
                    self.cacheStreamInBackground(stream: resolved, trackId: track.id)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoading = false
                self.isPlaying = false
                self.playbackError = error.localizedDescription
            }
        }
    }

    private func resolveLocalFileURL(for track: Track) -> URL? {
        if track.isLocal, let fileName = track.localFileName {
            let localURL = FilePaths.localAudioDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: localURL.path) {
                return localURL
            }
        }
        // Check offline downloads folder by trackId or localFileName
        let offlineDir = FilePaths.offlineAudioDirectory
        if let fileName = track.localFileName {
            let candidate = offlineDir.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        let defaultOffline = offlineDir.appendingPathComponent("\(track.id).m4a")
        if FileManager.default.fileExists(atPath: defaultOffline.path) {
            return defaultOffline
        }
        return nil
    }

    // MARK: - AVAudioEngine Playback (Local / Offline / Cached + 5-Band EQ & Bass Boost)

    private func playViaAudioEngine(fileURL: URL, startTime: TimeInterval, autoPlay: Bool) {
        do {
            let file = try AVAudioFile(forReading: fileURL)
            audioFile = file
            let sampleRate = file.processingFormat.sampleRate
            if sampleRate > 0 {
                duration = Double(file.length) / sampleRate
            }

            audioEngine.stop()
            playerNode.stop()
            audioEngine.disconnectNodeOutput(playerNode)
            audioEngine.disconnectNodeOutput(eqNode)

            audioEngine.connect(playerNode, to: eqNode, format: file.processingFormat)
            audioEngine.connect(eqNode, to: audioEngine.mainMixerNode, format: file.processingFormat)
            applyEQToEngine()

            audioEngine.prepare()
            try audioEngine.start()

            isUsingEQEngine = true
            isLoading = false
            scheduleEnginePlayback(from: startTime, autoPlay: autoPlay)
            updateNowPlayingInfo()
        } catch {
            // Fallback to AVPlayer if AVAudioFile cannot decode format
            isUsingEQEngine = false
            let item = AVPlayerItem(url: fileURL)
            setupAVPlayer(with: item, startTime: startTime, autoPlay: autoPlay)
        }
    }

    private func scheduleEnginePlayback(from startTime: TimeInterval, autoPlay: Bool) {
        guard let file = audioFile else { return }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return }

        let token = UUID()
        enginePlaybackToken = token

        playerNode.stop()
        let startFrame = AVAudioFramePosition(max(0, startTime) * sampleRate)
        let remainingFrames = file.length - startFrame
        guard remainingFrames > 0 else {
            nextTrack(userInitiated: false)
            return
        }

        engineStartFrame = startFrame
        let frameCount = AVAudioFrameCount(remainingFrames)

        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.enginePlaybackToken == token, self.isUsingEQEngine else { return }
                self.nextTrack(userInitiated: false)
            }
        }

        if autoPlay {
            if !audioEngine.isRunning {
                try? audioEngine.start()
            }
            playerNode.play()
            isPlaying = true
            startEngineTimer()
        } else {
            isPlaying = false
            stopEngineTimer()
        }
    }

    private func computeEngineCurrentTime() -> TimeInterval {
        guard let file = audioFile,
              let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime),
              file.processingFormat.sampleRate > 0 else {
            return currentTime
        }
        let playedSeconds = Double(engineStartFrame + playerTime.sampleTime) / file.processingFormat.sampleRate
        return max(0, min(playedSeconds, duration))
    }

    private func startEngineTimer() {
        stopEngineTimer()
        engineProgressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isUsingEQEngine, self.isPlaying else { return }
                self.currentTime = self.computeEngineCurrentTime()
            }
        }
    }

    private func stopEngineTimer() {
        engineProgressTimer?.invalidate()
        engineProgressTimer = nil
    }

    private func switchToAudioEngine(fileURL: URL, seekTo time: TimeInterval, shouldPlay: Bool) {
        teardownAVPlayer()
        playViaAudioEngine(fileURL: fileURL, startTime: time, autoPlay: shouldPlay)
    }

    // MARK: - AVPlayer Streaming Backend

    private func playViaAVPlayer(stream: ResolvedAudioStream, track: Track) {
        var headers: [String: String] = [:]
        if let ua = stream.userAgent {
            headers["User-Agent"] = ua
        }
        let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        setupAVPlayer(with: item, startTime: 0, autoPlay: true)
    }

    private func setupAVPlayer(with item: AVPlayerItem, startTime: TimeInterval, autoPlay: Bool) {
        teardownAVPlayer()
        isUsingEQEngine = false

        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        avPlayer = player

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isUsingEQEngine else { return }
                let secs = time.seconds
                if secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                }
                if let itemDur = self.avPlayer?.currentItem?.duration.seconds,
                   itemDur.isFinite && itemDur > 0 {
                    self.duration = itemDur
                }
                if self.isLoading && player.timeControlStatus == .playing {
                    self.isLoading = false
                    self.updateNowPlayingInfo()
                }
            }
        }

        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.nextTrack(userInitiated: false)
            }
        }

        itemFailedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor [weak self] in
                let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self?.playbackError = err?.localizedDescription ?? "Playback failed."
                self?.isPlaying = false
                self?.isLoading = false
            }
        }

        if startTime > 0 {
            player.seek(to: CMTime(seconds: startTime, preferredTimescale: 600))
        }
        if autoPlay {
            player.play()
            isPlaying = true
        }
        isLoading = false
        updateNowPlayingInfo()
    }

    private func cacheStreamInBackground(stream: ResolvedAudioStream, trackId: String) {
        backgroundCacheTask = Task.detached(priority: .utility) { [weak self] in
            var request = URLRequest(url: stream.url)
            if let ua = stream.userAgent {
                request.setValue(ua, forHTTPHeaderField: "User-Agent")
            }
            do {
                let (tempURL, response) = try await URLSession.shared.download(for: request)
                guard !Task.isCancelled else { return }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return
                }
                let destURL = CacheManager.shared.cachedAudioURL(for: trackId)
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                await MainActor.run {
                    guard let self, self.currentTrack?.id == trackId else { return }
                    self.currentCachedFileURL = destURL
                    // If EQ is enabled, seamlessly switch to AVAudioEngine + AVAudioUnitEQ at exact timestamp
                    if self.equalizerSettings.isEnabled && !self.isUsingEQEngine {
                        self.switchToAudioEngine(fileURL: destURL, seekTo: self.currentTime, shouldPlay: self.isPlaying)
                    }
                }
            } catch {
                // Non-fatal: AVPlayer streaming continues uninterrupted
            }
        }
    }

    private func maybePrefetchAutoplayIfNearEnd() {
        guard autoplayEnabled,
              currentIndex >= queue.count - 2,
              let track = currentTrack,
              !track.isLocal else { return }

        autoplayFetchTask?.cancel()
        autoplayFetchTask = Task { [weak self] in
            guard let self else { return }
            let related = await InnerTubeClient.shared.fetchRelatedTracks(videoId: track.id, limit: 12)
            guard !Task.isCancelled else { return }
            let existingIDs = Set(self.queue.map(\.id))
            let fresh = related.filter { !existingIDs.contains($0.id) }
            if !fresh.isEmpty {
                self.queue.append(contentsOf: fresh)
            }
        }
    }

    private func teardownBackends() {
        teardownAVPlayer()
        teardownAudioEngine()
    }

    private func teardownAVPlayer() {
        if let token = timeObserverToken, let player = avPlayer {
            player.removeTimeObserver(token)
        }
        timeObserverToken = nil
        if let obs = itemEndObserver {
            NotificationCenter.default.removeObserver(obs)
            itemEndObserver = nil
        }
        if let obs = itemFailedObserver {
            NotificationCenter.default.removeObserver(obs)
            itemFailedObserver = nil
        }
        avPlayer?.pause()
        avPlayer = nil
    }

    private func teardownAudioEngine() {
        enginePlaybackToken = UUID()
        stopEngineTimer()
        playerNode.stop()
        if audioEngine.isRunning {
            audioEngine.pause()
        }
        audioFile = nil
        isUsingEQEngine = false
    }

    // MARK: - Lock Screen / Control Center / Dynamic Island (MediaPlayer)

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack(userInitiated: true) }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let image = cachedArtworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadNowPlayingArtwork(for track: Track) {
        // Check offline artwork first
        let offlineArt = FilePaths.offlineArtworkDirectory.appendingPathComponent("\(track.id).jpg")
        if let data = try? Data(contentsOf: offlineArt), let image = UIImage(data: data) {
            cachedArtworkImage = image
            updateNowPlayingInfo()
            return
        }

        guard let url = track.highResArtworkURL ?? track.artworkURL else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            await MainActor.run {
                guard let self, self.currentTrack?.id == track.id else { return }
                self.cachedArtworkImage = image
                self.updateNowPlayingInfo()
            }
        }
    }

    // MARK: - Audio Session Interruption & Route Change Handling

    private func observeAudioSessionNotifications() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeVal = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }

            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if let optsVal = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let options = AVAudioSession.InterruptionOptions(rawValue: optsVal)
                        if options.contains(.shouldResume) {
                            self.resume()
                        }
                    }
                @unknown default:
                    break
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonVal = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal) else { return }

            if reason == .oldDeviceUnavailable {
                Task { @MainActor [weak self] in
                    self?.pause()
                }
            }
        }
    }
}
