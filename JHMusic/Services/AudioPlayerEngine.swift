import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum SleepTimerMode: Equatable {
    case off
    case countdown(endDate: Date)
    case endOfTrack
}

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

    // Real-time 16-Band Spectrum Visualizer & Beat Pulse + Extracted Album Colors
    var spectrumBands: [Float] = Array(repeating: 0.08, count: 16)
    var beatEnergy: Float = 0.0
    var albumColors: ExtractedAlbumColors = .fallback
    var currentActiveLyricLine: String? = nil

    // MARK: - Playback & DSP Preferences
    var shuffleEnabled: Bool = false
    var repeatMode: RepeatMode = .off
    var playbackSpeed: Float = 1.0 {
        didSet {
            playbackSpeed = max(0.5, min(2.0, playbackSpeed))
            applyDSPSettings()
            if !isUsingEQEngine, isPlaying {
                avPlayer?.rate = playbackSpeed
            }
            updateNowPlayingInfo()
        }
    }
    var crossfadeSeconds: Double = 0.0 {
        didSet {
            crossfadeSeconds = max(0, min(12, crossfadeSeconds))
            UserDefaults.standard.set(crossfadeSeconds, forKey: "jh_crossfade_seconds")
        }
    }
    var gaplessEnabled: Bool = true {
        didSet { UserDefaults.standard.set(gaplessEnabled, forKey: "jh_gapless_enabled") }
    }
    var autoplayEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoplayEnabled, forKey: "jh_autoplay_enabled") }
    }
    var audioQuality: AudioQuality = .high {
        didSet { UserDefaults.standard.set(audioQuality.rawValue, forKey: "jh_audio_quality") }
    }
    var equalizerSettings: EqualizerSettings = EqualizerSettings() {
        didSet {
            saveEQSettings()
            applyDSPSettings()
            if equalizerSettings.requiresAudioEngineDSP && !isUsingEQEngine, let cachedURL = currentCachedFileURL {
                switchToAudioEngine(fileURL: cachedURL, seekTo: currentTime, shouldPlay: isPlaying)
            }
        }
    }

    // Sleep Timer
    var sleepTimerMode: SleepTimerMode = .off
    var sleepTimerRemainingSeconds: TimeInterval = 0

    // Callbacks
    var onTrackStarted: ((Track) -> Void)?
    var onListeningSecondsLogged: ((Track, TimeInterval) -> Void)?

    // MARK: - Hybrid Playback Backends
    private var avPlayer: AVPlayer?
    private var timeObserverToken: Any?
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailedObserver: NSObjectProtocol?

    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitchNode = AVAudioUnitTimePitch()
    private let reverbNode = AVAudioUnitReverb()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 7) // 0: BassBoost, 1..5: 5-Band EQ, 6: 8D Head-Shadow
    private var audioFile: AVAudioFile?
    private var engineStartFrame: AVAudioFramePosition = 0
    private var engineProgressTimer: Timer?
    private var spatial8DTimer: Timer?
    private var spatial8DPhase: Double = 0
    private var sleepCheckTimer: Timer?
    private var fallbackVisualizerTimer: Timer?
    private var enginePlaybackToken = UUID()
    private var isEngineConfigured = false
    private var isTapInstalled = false

    private var currentStreamTask: Task<Void, Never>?
    private var backgroundCacheTask: Task<Void, Never>?
    private var autoplayFetchTask: Task<Void, Never>?
    private var currentCachedFileURL: URL?
    private var cachedArtworkImage: UIImage?
    private var crossfadeTriggeredForTrackId: String?
    private var listeningAccumulator: TimeInterval = 0

    private init() {
        loadPersistedSettings()
        configureAudioEngineGraph()
        setupRemoteCommands()
        observeAudioSessionNotifications()
        startSleepAndVisualizerTimers()
    }

    // MARK: - Persistence

    private func loadPersistedSettings() {
        if UserDefaults.standard.object(forKey: "jh_autoplay_enabled") != nil {
            autoplayEnabled = UserDefaults.standard.bool(forKey: "jh_autoplay_enabled")
        }
        if UserDefaults.standard.object(forKey: "jh_gapless_enabled") != nil {
            gaplessEnabled = UserDefaults.standard.bool(forKey: "jh_gapless_enabled")
        }
        crossfadeSeconds = UserDefaults.standard.double(forKey: "jh_crossfade_seconds")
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

    // MARK: - Audio Session & AVAudioEngine DSP Graph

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
        audioEngine.attach(timePitchNode)
        audioEngine.attach(reverbNode)
        audioEngine.attach(eqNode)

        reverbNode.loadFactoryPreset(.largeHall2)
        reverbNode.wetDryMix = 0

        // Band 0: Low-Shelf Bass Boost at 80 Hz
        let bassBand = eqNode.bands[0]
        bassBand.filterType = .lowShelf
        bassBand.frequency = 80
        bassBand.bandwidth = 1.0
        bassBand.gain = 0
        bassBand.bypass = false

        // Bands 1..5: 5-Band Parametric EQ
        let freqs = EqualizerSettings.bandFrequencies
        for idx in 0..<5 {
            let band = eqNode.bands[idx + 1]
            band.filterType = .parametric
            band.frequency = freqs[idx]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }

        // Band 6: 8D Spatial Head-Shadow High-Shelf Filter
        let shadowBand = eqNode.bands[6]
        shadowBand.filterType = .highShelf
        shadowBand.frequency = 4200
        shadowBand.gain = 0
        shadowBand.bypass = true

        // Nodes are connected with the exact AVAudioFile.processingFormat when playViaAudioEngine starts
        // (avoids AVAudioEngine nil-format connection issues on launch on real iOS hardware).
        isEngineConfigured = true
        applyDSPSettings()
    }

    private func connectEngineNodes(format: AVAudioFormat?) {
        audioEngine.connect(playerNode, to: timePitchNode, format: format)
        audioEngine.connect(timePitchNode, to: eqNode, format: format)
        audioEngine.connect(eqNode, to: reverbNode, format: format)
        audioEngine.connect(reverbNode, to: audioEngine.mainMixerNode, format: format)
    }

    func applyDSPSettings() {
        // 1. Multi-band EQ & Bass Boost
        let eqActive = equalizerSettings.isEnabled
        eqNode.bypass = !(eqActive || equalizerSettings.spatial8DEnabled)
        eqNode.bands[0].gain = eqActive ? equalizerSettings.bassBoost : 0
        for idx in 0..<min(5, equalizerSettings.bandGains.count) {
            eqNode.bands[idx + 1].gain = eqActive ? equalizerSettings.bandGains[idx] : 0
        }

        // 2. Slowed + Reverb & Playback Speed
        if equalizerSettings.slowedReverbEnabled {
            let rate = max(0.72, min(0.96, equalizerSettings.slowedRate))
            timePitchNode.rate = rate
            // Subtle vinyl tape pitch drop proportional to slowdown
            let ratio = Double(rate)
            timePitchNode.pitch = Float(1200.0 * log2(ratio) * 0.45)
            reverbNode.wetDryMix = max(0, min(100, equalizerSettings.reverbWetMix))
        } else {
            timePitchNode.rate = playbackSpeed
            timePitchNode.pitch = 0
            reverbNode.wetDryMix = 0
        }

        // 3. 8D Spatial Audio Orbit Panning & Head Shadow
        eqNode.bands[6].bypass = !equalizerSettings.spatial8DEnabled
        if equalizerSettings.spatial8DEnabled {
            startSpatial8DOrbit()
        } else {
            stopSpatial8DOrbit()
            playerNode.pan = 0
            eqNode.bands[6].gain = 0
        }
    }

    private func startSpatial8DOrbit() {
        guard spatial8DTimer == nil else { return }
        spatial8DTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.equalizerSettings.spatial8DEnabled else { return }
                guard self.isPlaying else { return }
                let freq = max(0.08, min(0.36, self.equalizerSettings.spatial8DSpeedHz))
                self.spatial8DPhase += (2.0 * .pi * freq) / 30.0
                if self.spatial8DPhase > 2.0 * .pi {
                    self.spatial8DPhase -= 2.0 * .pi
                }
                let panVal = Float(sin(self.spatial8DPhase)) * 0.92
                self.playerNode.pan = panVal
                // Head-shadow subtle high-frequency dip when passing "behind" the listener
                let rearFactor = max(0.0, -cos(self.spatial8DPhase))
                self.eqNode.bands[6].gain = Float(-4.5 * rearFactor)
            }
        }
    }

    private func stopSpatial8DOrbit() {
        spatial8DTimer?.invalidate()
        spatial8DTimer = nil
    }

    private func installSpectrumTapIfNeeded() {
        guard !isTapInstalled else { return }
        let mixer = audioEngine.mainMixerNode
        let format = mixer.outputFormat(forBus: 0)
        guard format.sampleRate > 0 && format.channelCount > 0 else { return }

        mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameLength = Int(buffer.frameLength)
            guard frameLength >= 32 else { return }

            let bandCount = 16
            let strideSize = max(1, frameLength / bandCount)
            var bands = [Float](repeating: 0, count: bandCount)
            var bassSum: Float = 0

            for b in 0..<bandCount {
                let start = b * strideSize
                let end = min(frameLength, start + strideSize)
                var energy: Float = 0
                for i in start..<end {
                    let s = abs(channelData[i])
                    energy += s
                }
                let avg = energy / Float(max(1, end - start))
                // Shape curve so visual spectrum looks lively and balanced
                let shaped = min(Float(1.0), powf(avg * 3.8, 0.72))
                bands[b] = max(0.06, shaped)
                if b < 4 { bassSum += shaped }
            }
            let beat = min(Float(1.0), bassSum / 4.0)
            let snapshotBands = bands

            Task { @MainActor [weak self] in
                guard let self, self.isUsingEQEngine, self.isPlaying else { return }
                for i in 0..<16 {
                    self.spectrumBands[i] = self.spectrumBands[i] * 0.55 + snapshotBands[i] * 0.45
                }
                self.beatEnergy = self.beatEnergy * 0.6 + beat * 0.4
            }
        }
        isTapInstalled = true
    }

    private func removeSpectrumTapIfNeeded() {
        guard isTapInstalled else { return }
        audioEngine.mainMixerNode.removeTap(onBus: 0)
        isTapInstalled = false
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
        equalizerSettings.slowedReverbEnabled = false
        equalizerSettings.spatial8DEnabled = false
    }

    // MARK: - Sleep Timer API

    func setSleepTimer(minutes: Int) {
        let endDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerMode = .countdown(endDate: endDate)
        sleepTimerRemainingSeconds = TimeInterval(minutes * 60)
        Haptics.success()
    }

    func setSleepTimerEndOfTrack() {
        sleepTimerMode = .endOfTrack
        sleepTimerRemainingSeconds = max(0, duration - currentTime)
        Haptics.success()
    }

    func cancelSleepTimer() {
        sleepTimerMode = .off
        sleepTimerRemainingSeconds = 0
        Haptics.light()
    }

    var sleepTimerBadgeText: String? {
        switch sleepTimerMode {
        case .off:
            return nil
        case .endOfTrack:
            return "End of Track"
        case .countdown:
            let mins = Int(ceil(sleepTimerRemainingSeconds / 60.0))
            return "\(max(1, mins))m"
        }
    }

    private func startSleepAndVisualizerTimers() {
        sleepCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Track real listening analytics seconds for JH Wrapped
                if self.isPlaying, let track = self.currentTrack {
                    self.listeningAccumulator += 1.0
                    if self.listeningAccumulator >= 10.0 {
                        let logged = self.listeningAccumulator
                        self.listeningAccumulator = 0
                        self.onListeningSecondsLogged?(track, logged)
                    }
                }
                // Check sleep countdown
                if case .countdown(let endDate) = self.sleepTimerMode {
                    let rem = endDate.timeIntervalSinceNow
                    if rem <= 0 {
                        self.sleepTimerMode = .off
                        self.sleepTimerRemainingSeconds = 0
                        self.pause()
                        AppState.shared.showToast("Sleep timer finished — playback paused")
                    } else {
                        self.sleepTimerRemainingSeconds = rem
                    }
                }
            }
        }

        // Smooth organic spectrum motion when streaming via AVPlayer (before AVAudioEngine handoff)
        fallbackVisualizerTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stepFallbackVisualizer()
            }
        }
    }

    private func stepFallbackVisualizer() {
        if !isPlaying {
            for i in 0..<16 {
                spectrumBands[i] = max(0.06, spectrumBands[i] * 0.82)
            }
            beatEnergy *= 0.82
            return
        }
        guard !isUsingEQEngine else { return }
        let t = Date().timeIntervalSinceReferenceDate
        let beat = Float(0.45 + 0.40 * abs(sin(t * 3.1)))
        beatEnergy = beatEnergy * 0.5 + beat * 0.5
        for i in 0..<16 {
            let idxD = Double(i)
            let wave = abs(sin(t * (2.6 + idxD * 0.35) + idxD * 0.7))
            let weight: Float = i < 5 ? 1.05 : 0.85
            let target = Float(0.14 + wave * 0.72) * weight
            let blended = spectrumBands[i] * 0.55 + target * 0.45
            spectrumBands[i] = min(1.0, blended)
        }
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
        syncWidgetAndPresence()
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
            avPlayer?.rate = playbackSpeed
            isPlaying = true
        }
        updateNowPlayingInfo()
        syncWidgetAndPresence()
    }

    func stop() {
        teardownBackends()
        currentTrack = nil
        isPlaying = false
        isLoading = false
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        syncWidgetAndPresence()
    }

    func nextTrack(userInitiated: Bool = true) {
        guard !queue.isEmpty else { return }

        // Check End-of-Track Sleep Timer
        if !userInitiated && sleepTimerMode == .endOfTrack {
            sleepTimerMode = .off
            sleepTimerRemainingSeconds = 0
            pause()
            seek(to: 0)
            AppState.shared.showToast("Sleep timer paused playback at end of track")
            return
        }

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
            isLoading = true
            Task { [weak self] in
                guard let self else { return }
                let related = await InnerTubeClient.shared.fetchRelatedTracks(videoId: lastTrack.id, limit: 18)
                let fresh = self.filterSmartAutoplayDuplicates(candidates: related)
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

    // MARK: - Smart Autoplay Duplicate Deduplication

    private func normalizedSongFingerprint(_ track: Track) -> String {
        let cleanedTitle = track.title
            .lowercased()
            .replacingOccurrences(of: #"\(.*?\)|\[.*?\]|\|.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^a-z0-9\u0D80-\u0DFF]"#, with: "", options: .regularExpression)
        let cleanedArtist = track.artist
            .lowercased()
            .replacingOccurrences(of: "official", with: "")
            .replacingOccurrences(of: "vevo", with: "")
            .replacingOccurrences(of: #"[^a-z0-9\u0D80-\u0DFF]"#, with: "", options: .regularExpression)
        return "\(cleanedTitle)_\(cleanedArtist.prefix(12))"
    }

    private func filterSmartAutoplayDuplicates(candidates: [Track]) -> [Track] {
        var existingIDs = Set(queue.map(\.id))
        var existingFingerprints = Set(queue.map { normalizedSongFingerprint($0) })
        var unique: [Track] = []
        for track in candidates {
            let fp = normalizedSongFingerprint(track)
            if existingIDs.insert(track.id).inserted && existingFingerprints.insert(fp).inserted {
                unique.append(track)
            }
        }
        return unique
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
        currentActiveLyricLine = nil
        crossfadeTriggeredForTrackId = nil

        configureAudioSession()
        onTrackStarted?(track)
        loadNowPlayingArtwork(for: track)
        updateNowPlayingInfo()
        syncWidgetAndPresence()
        maybePrefetchAutoplayIfNearEnd()

        // 1. Offline Download or Local Device Audio
        if let localURL = resolveLocalFileURL(for: track) {
            currentCachedFileURL = localURL
            playViaAudioEngine(fileURL: localURL, startTime: 0, autoPlay: true)
            return
        }

        // 2. Cached Online Track
        let streamCacheURL = CacheManager.shared.cachedAudioURL(for: track.id)
        if FileManager.default.fileExists(atPath: streamCacheURL.path) {
            currentCachedFileURL = streamCacheURL
            playViaAudioEngine(fileURL: streamCacheURL, startTime: 0, autoPlay: true)
            return
        }

        // 3. Live InnerTube Audio Stream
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

    // MARK: - AVAudioEngine Playback (EQ + Slowed/Reverb + 8D Spatial + Live 16-Band Spectrum)

    private func playViaAudioEngine(fileURL: URL, startTime: TimeInterval, autoPlay: Bool) {
        do {
            let file = try AVAudioFile(forReading: fileURL)
            audioFile = file
            let sampleRate = file.processingFormat.sampleRate
            if sampleRate > 0 {
                duration = Double(file.length) / sampleRate
            }

            removeSpectrumTapIfNeeded()
            audioEngine.stop()
            playerNode.stop()
            audioEngine.disconnectNodeOutput(playerNode)
            audioEngine.disconnectNodeOutput(timePitchNode)
            audioEngine.disconnectNodeOutput(eqNode)
            audioEngine.disconnectNodeOutput(reverbNode)

            connectEngineNodes(format: file.processingFormat)
            applyDSPSettings()

            audioEngine.prepare()
            try audioEngine.start()
            installSpectrumTapIfNeeded()

            isUsingEQEngine = true
            isLoading = false
            applyFadeInIfCrossfade()
            scheduleEnginePlayback(from: startTime, autoPlay: autoPlay)
            updateNowPlayingInfo()
            syncWidgetAndPresence()
        } catch {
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
        engineProgressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isUsingEQEngine, self.isPlaying else { return }
                self.currentTime = self.computeEngineCurrentTime()
                self.handleCrossfadeProgress()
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

    // MARK: - Crossfade Helpers

    private func applyFadeInIfCrossfade() {
        guard crossfadeSeconds >= 1.0 else {
            playerNode.volume = 1.0
            avPlayer?.volume = 1.0
            return
        }
        let steps = 10
        let stepDur = min(1.5, crossfadeSeconds * 0.4) / Double(steps)
        playerNode.volume = 0.15
        avPlayer?.volume = 0.15
        Task { @MainActor [weak self] in
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: UInt64(stepDur * 1_000_000_000))
                let vol = Float(i) / Float(steps)
                self?.playerNode.volume = vol
                self?.avPlayer?.volume = vol
            }
        }
    }

    private func handleCrossfadeProgress() {
        guard crossfadeSeconds >= 1.0,
              duration > crossfadeSeconds + 4.0,
              let trackId = currentTrack?.id,
              repeatMode != .one else { return }

        let remaining = duration - currentTime
        if remaining <= crossfadeSeconds && remaining > 0.25 {
            let vol = Float(max(0.08, remaining / crossfadeSeconds))
            playerNode.volume = vol
            avPlayer?.volume = vol
            if remaining <= 0.6 && crossfadeTriggeredForTrackId != trackId {
                crossfadeTriggeredForTrackId = trackId
                nextTrack(userInitiated: false)
            }
        }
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
        player.automaticallyWaitsToMinimizeStalling = !gaplessEnabled
        avPlayer = player

        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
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
                self.handleCrossfadeProgress()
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
        applyFadeInIfCrossfade()
        if autoPlay {
            player.play()
            player.rate = playbackSpeed
            isPlaying = true
        }
        isLoading = false
        updateNowPlayingInfo()
        syncWidgetAndPresence()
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
                    // Hand off seamlessly to AVAudioEngine whenever any Pro DSP (EQ, Slowed+Reverb, 8D) is active
                    if self.equalizerSettings.requiresAudioEngineDSP && !self.isUsingEQEngine {
                        self.switchToAudioEngine(fileURL: destURL, seekTo: self.currentTime, shouldPlay: self.isPlaying)
                    }
                }
            } catch {}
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
            let related = await InnerTubeClient.shared.fetchRelatedTracks(videoId: track.id, limit: 15)
            guard !Task.isCancelled else { return }
            let fresh = self.filterSmartAutoplayDuplicates(candidates: related)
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
        removeSpectrumTapIfNeeded()
        playerNode.stop()
        if audioEngine.isRunning {
            audioEngine.pause()
        }
        audioFile = nil
        isUsingEQEngine = false
    }

    // MARK: - Lock Screen / Control Center / WidgetKit / Presence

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

        let effectiveRate: Double = isPlaying ? Double(equalizerSettings.slowedReverbEnabled ? equalizerSettings.slowedRate : playbackSpeed) : 0.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: effectiveRate
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let image = cachedArtworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func updateActiveLyricLine(_ text: String?) {
        guard currentActiveLyricLine != text else { return }
        currentActiveLyricLine = text
        syncWidgetAndPresence()
    }

    private func syncWidgetAndPresence() {
        WidgetBridge.shared.updateSnapshot(
            track: currentTrack,
            isPlaying: isPlaying,
            activeLyric: currentActiveLyricLine,
            artworkImage: cachedArtworkImage
        )
        SocialChatService.shared.broadcastListeningPresence(
            track: isPlaying ? currentTrack : nil
        )
    }

    private func loadNowPlayingArtwork(for track: Track) {
        let offlineArt = FilePaths.offlineArtworkDirectory.appendingPathComponent("\(track.id).jpg")
        if let data = try? Data(contentsOf: offlineArt), let image = UIImage(data: data) {
            applyLoadedArtwork(image)
            return
        }

        guard let url = track.highResArtworkURL ?? track.artworkURL else {
            albumColors = .fallback
            return
        }
        Task.detached(priority: .utility) { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let rawImage = UIImage(data: data) else { return }
            let capped = Self.downsampleImage(rawImage, maxDimension: 512)
            let extracted = ArtworkColorExtractor.extractColors(from: capped)
            await MainActor.run {
                guard let self, self.currentTrack?.id == track.id else { return }
                self.cachedArtworkImage = capped
                self.albumColors = extracted
                self.updateNowPlayingInfo()
                self.syncWidgetAndPresence()
            }
        }
    }

    private func applyLoadedArtwork(_ image: UIImage) {
        let capped = Self.downsampleImage(image, maxDimension: 512)
        cachedArtworkImage = capped
        albumColors = ArtworkColorExtractor.extractColors(from: capped)
        updateNowPlayingInfo()
        syncWidgetAndPresence()
    }

    nonisolated private static func downsampleImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension else { return image }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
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
