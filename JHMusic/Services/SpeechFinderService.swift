import Foundation
import Speech
import AVFoundation

@MainActor
@Observable
final class SpeechFinderService {
    var transcript: String = ""
    var isListening: Bool = false
    var micLevel: Float = 0
    var errorMessage: String?
    var matchedTracks: [Track] = []
    var isSearchingMatches: Bool = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    func startListening() {
        errorMessage = nil
        transcript = ""
        matchedTracks = []

        // Pause playback so mic hears clearly
        AudioPlayerEngine.shared.pause()

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .authorized:
                    self.beginRecordingSession()
                case .denied:
                    self.errorMessage = "Speech Recognition permission denied. Enable it in iOS Settings."
                case .restricted:
                    self.errorMessage = "Speech Recognition is restricted on this device."
                case .notDetermined:
                    self.errorMessage = "Speech Recognition permission not granted."
                @unknown default:
                    self.errorMessage = "Speech Recognition unavailable."
                }
            }
        }
    }

    private func beginRecordingSession() {
        stopListening(triggerSearch: false)

        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognizer is currently unavailable."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            recognitionRequest = request

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                request.append(buffer)
                if let ch = buffer.floatChannelData?[0] {
                    let frames = Int(buffer.frameLength)
                    var sum: Float = 0
                    for i in stride(from: 0, to: frames, by: 4) {
                        sum += abs(ch[i])
                    }
                    let avg = sum / Float(max(1, frames / 4))
                    let lvl = min(1.0, avg * 12.0)
                    Task { @MainActor [weak self] in
                        self?.micLevel = lvl
                    }
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            Haptics.medium()

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        if result.isFinal {
                            self.stopListening(triggerSearch: true)
                        }
                    }
                    if let error, self.isListening {
                        self.errorMessage = error.localizedDescription
                        self.stopListening(triggerSearch: !self.transcript.isEmpty)
                    }
                }
            }
        } catch {
            errorMessage = "Microphone error: \(error.localizedDescription)"
            stopListening(triggerSearch: false)
        }
    }

    func stopListening(triggerSearch: Bool = true) {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isListening = false
        micLevel = 0

        AudioPlayerEngine.shared.configureAudioSession()

        if triggerSearch {
            let query = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                searchMatchingSongs(for: query)
            }
        }
    }

    func searchMatchingSongs(for query: String) {
        isSearchingMatches = true
        Task {
            let bundle = await InnerTubeClient.shared.search(query: query, filter: .songs)
            matchedTracks = bundle.tracks
            isSearchingMatches = false
            if bundle.tracks.isEmpty {
                errorMessage = "No exact songs matched \"\(query)\". Try speaking the chorus or artist name."
            }
        }
    }
}
