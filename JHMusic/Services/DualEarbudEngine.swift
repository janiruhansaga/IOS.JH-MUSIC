import Foundation
import AVFoundation

@MainActor
@Observable
final class DualEarbudDeckState {
    var track: Track?
    var isPlaying: Bool = false
    var isLoading: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var volume: Float = 0.85
    var isLooping: Bool = false
    var errorMessage: String?
}

/// Independent Split-Stereo Dual Earbud Studio Engine using hard-left (pan = -1.0) & hard-right (pan = +1.0) AVAudioEngine channels.
@MainActor
@Observable
final class DualEarbudEngine {
    static let shared = DualEarbudEngine()

    let deckLeft = DualEarbudDeckState()
    let deckRight = DualEarbudDeckState()

    var channelsSwapped: Bool = false {
        didSet { applyPanning() }
    }
    var connectedOutputName: String = "Checking audio output..."
    var isStereoEarbudsConnected: Bool = false

    private let engine = AVAudioEngine()
    private let leftPlayer = AVAudioPlayerNode()
    private let rightPlayer = AVAudioPlayerNode()
    private let leftMixer = AVAudioMixerNode()
    private let rightMixer = AVAudioMixerNode()

    private var leftFile: AVAudioFile?
    private var rightFile: AVAudioFile?
    private var leftStartFrame: AVAudioFramePosition = 0
    private var rightStartFrame: AVAudioFramePosition = 0
    private var leftToken = UUID()
    private var rightToken = UUID()
    private var progressTimer: Timer?
    private var isConfigured = false

    private init() {
        configureGraph()
        refreshAudioRouteStatus()
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAudioRouteStatus()
            }
        }
    }

    private func configureGraph() {
        guard !isConfigured else { return }
        engine.attach(leftPlayer)
        engine.attach(rightPlayer)
        engine.attach(leftMixer)
        engine.attach(rightMixer)

        applyPanning()
        isConfigured = true
    }

    func refreshAudioRouteStatus() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let headphone = outputs.first(where: {
            $0.portType == .bluetoothA2DP ||
            $0.portType == .headphones ||
            $0.portType == .bluetoothLE ||
            $0.portType == .usbAudio
        }) {
            isStereoEarbudsConnected = true
            connectedOutputName = headphone.portName
        } else {
            isStereoEarbudsConnected = false
            connectedOutputName = outputs.first?.portName ?? "iPhone Speaker"
        }
    }

    private func applyPanning() {
        leftPlayer.pan = channelsSwapped ? 1.0 : -1.0
        rightPlayer.pan = channelsSwapped ? -1.0 : 1.0
        leftMixer.outputVolume = deckLeft.volume
        rightMixer.outputVolume = deckRight.volume
    }

    func setVolume(isLeft: Bool, volume: Float) {
        if isLeft {
            deckLeft.volume = volume
            leftMixer.outputVolume = volume
        } else {
            deckRight.volume = volume
            rightMixer.outputVolume = volume
        }
    }

    func swapChannels() {
        Haptics.medium()
        channelsSwapped.toggle()
    }

    func loadTrack(_ track: Track, isLeft: Bool) {
        // Pause main player so both decks have clean exclusive stereo output
        AudioPlayerEngine.shared.pause()
        let deck = isLeft ? deckLeft : deckRight
        deck.track = track
        deck.isLoading = true
        deck.errorMessage = nil
        deck.currentTime = 0
        deck.duration = track.duration

        Task { [weak self] in
            guard let self else { return }
            do {
                let fileURL = try await self.resolvePlayableFile(for: track)
                let audioFile = try AVAudioFile(forReading: fileURL)
                let sr = audioFile.processingFormat.sampleRate
                deck.duration = sr > 0 ? Double(audioFile.length) / sr : track.duration

                if isLeft {
                    self.leftPlayer.stop()
                    self.leftFile = audioFile
                    self.engine.disconnectNodeOutput(self.leftPlayer)
                    self.engine.disconnectNodeOutput(self.leftMixer)
                    self.engine.connect(self.leftPlayer, to: self.leftMixer, format: audioFile.processingFormat)
                    self.engine.connect(self.leftMixer, to: self.engine.mainMixerNode, format: audioFile.processingFormat)
                } else {
                    self.rightPlayer.stop()
                    self.rightFile = audioFile
                    self.engine.disconnectNodeOutput(self.rightPlayer)
                    self.engine.disconnectNodeOutput(self.rightMixer)
                    self.engine.connect(self.rightPlayer, to: self.rightMixer, format: audioFile.processingFormat)
                    self.engine.connect(self.rightMixer, to: self.engine.mainMixerNode, format: audioFile.processingFormat)
                }

                self.applyPanning()
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                if !self.engine.isRunning {
                    self.engine.prepare()
                    try self.engine.start()
                }

                deck.isLoading = false
                self.scheduleDeck(isLeft: isLeft, from: 0, autoPlay: true)
                self.startTimerIfNeeded()
            } catch {
                deck.isLoading = false
                deck.errorMessage = "Could not load audio: \(error.localizedDescription)"
            }
        }
    }

    func togglePlayPause(isLeft: Bool) {
        let deck = isLeft ? deckLeft : deckRight
        let player = isLeft ? leftPlayer : rightPlayer
        guard deck.track != nil else { return }

        if deck.isPlaying {
            deck.currentTime = currentDeckTime(isLeft: isLeft)
            player.pause()
            deck.isPlaying = false
        } else {
            if !engine.isRunning {
                try? engine.start()
            }
            player.play()
            deck.isPlaying = true
            startTimerIfNeeded()
        }
    }

    func toggleMasterPlayPauseBoth() {
        let anyPlaying = deckLeft.isPlaying || deckRight.isPlaying
        if anyPlaying {
            if deckLeft.isPlaying { togglePlayPause(isLeft: true) }
            if deckRight.isPlaying { togglePlayPause(isLeft: false) }
        } else {
            if deckLeft.track != nil && !deckLeft.isPlaying { togglePlayPause(isLeft: true) }
            if deckRight.track != nil && !deckRight.isPlaying { togglePlayPause(isLeft: false) }
        }
    }

    func seek(isLeft: Bool, to seconds: TimeInterval) {
        let deck = isLeft ? deckLeft : deckRight
        let clamped = max(0, min(seconds, deck.duration))
        deck.currentTime = clamped
        scheduleDeck(isLeft: isLeft, from: clamped, autoPlay: deck.isPlaying)
    }

    func stopAll() {
        leftToken = UUID()
        rightToken = UUID()
        leftPlayer.stop()
        rightPlayer.stop()
        deckLeft.isPlaying = false
        deckRight.isPlaying = false
        progressTimer?.invalidate()
        progressTimer = nil
        if engine.isRunning {
            engine.pause()
        }
    }

    private func scheduleDeck(isLeft: Bool, from seconds: TimeInterval, autoPlay: Bool) {
        guard let file = isLeft ? leftFile : rightFile else { return }
        let sr = file.processingFormat.sampleRate
        guard sr > 0 else { return }

        let token = UUID()
        if isLeft { leftToken = token } else { rightToken = token }

        let player = isLeft ? leftPlayer : rightPlayer
        let deck = isLeft ? deckLeft : deckRight
        player.stop()

        let startFrame = AVAudioFramePosition(max(0, seconds) * sr)
        let remaining = file.length - startFrame
        guard remaining > 0 else { return }
        if isLeft { leftStartFrame = startFrame } else { rightStartFrame = startFrame }

        player.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(remaining),
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let activeToken = isLeft ? self.leftToken : self.rightToken
                guard activeToken == token else { return }
                if deck.isLooping {
                    self.scheduleDeck(isLeft: isLeft, from: 0, autoPlay: true)
                } else {
                    deck.isPlaying = false
                    deck.currentTime = 0
                }
            }
        }

        if autoPlay {
            if !engine.isRunning { try? engine.start() }
            player.play()
            deck.isPlaying = true
        } else {
            deck.isPlaying = false
        }
    }

    private func currentDeckTime(isLeft: Bool) -> TimeInterval {
        guard let file = isLeft ? leftFile : rightFile else { return 0 }
        let player = isLeft ? leftPlayer : rightPlayer
        let startFrame = isLeft ? leftStartFrame : rightStartFrame
        let deck = isLeft ? deckLeft : deckRight
        guard let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              file.processingFormat.sampleRate > 0 else {
            return deck.currentTime
        }
        return max(0, min(Double(startFrame + playerTime.sampleTime) / file.processingFormat.sampleRate, deck.duration))
    }

    private func startTimerIfNeeded() {
        guard progressTimer == nil else { return }
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.deckLeft.isPlaying {
                    self.deckLeft.currentTime = self.currentDeckTime(isLeft: true)
                }
                if self.deckRight.isPlaying {
                    self.deckRight.currentTime = self.currentDeckTime(isLeft: false)
                }
            }
        }
    }

    private func resolvePlayableFile(for track: Track) async throws -> URL {
        if track.isLocal, let name = track.localFileName {
            let local = FilePaths.localAudioDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: local.path) { return local }
        }
        let offline = FilePaths.offlineAudioDirectory.appendingPathComponent("\(track.id).m4a")
        if FileManager.default.fileExists(atPath: offline.path) { return offline }

        let cached = CacheManager.shared.cachedAudioURL(for: track.id)
        if FileManager.default.fileExists(atPath: cached.path) { return cached }

        let stream = try await InnerTubeClient.shared.resolveAudioStream(
            videoId: track.id,
            quality: AudioPlayerEngine.shared.audioQuality
        )
        var req = URLRequest(url: stream.url)
        if let ua = stream.userAgent { req.setValue(ua, forHTTPHeaderField: "User-Agent") }
        let (tempURL, _) = try await URLSession.shared.download(for: req)
        try? FileManager.default.removeItem(at: cached)
        try FileManager.default.moveItem(at: tempURL, to: cached)
        return cached
    }
}
