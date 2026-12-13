import Foundation

enum AudioQuality: String, Codable, CaseIterable, Identifiable, Sendable {
    case low = "Data Saver"
    case normal = "Normal"
    case high = "High"
    case best = "Best"

    var id: String { rawValue }

    var description: String {
        switch self {
        case .low: return "Data Saver (~64 kbps)"
        case .normal: return "Balanced (~128 kbps)"
        case .high: return "High Quality (Best Available)"
        case .best: return "Maximum Available Bitrate"
        }
    }

    var targetBitrate: Int {
        switch self {
        case .low: return 64_000
        case .normal: return 128_000
        case .high: return 256_000
        case .best: return 512_000
        }
    }
}

enum EQPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case flat = "Flat"
    case bassBoost = "Bass Boost"
    case pop = "Pop"
    case rock = "Rock"
    case classical = "Classical"
    case jazz = "Jazz"
    case vocal = "Vocal"
    case custom = "Custom"

    var id: String { rawValue }

    /// 5-band gains in dB for [60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz]
    var defaultGains: [Float] {
        switch self {
        case .flat:      return [0.0, 0.0, 0.0, 0.0, 0.0]
        case .bassBoost: return [6.5, 4.0, 0.0, -1.0, 1.0]
        case .pop:       return [-1.5, 2.5, 4.0, 2.0, -1.0]
        case .rock:      return [5.0, 2.5, -1.5, 3.0, 4.5]
        case .classical: return [4.0, 2.0, -1.0, 2.5, 3.5]
        case .jazz:      return [3.0, 1.5, -2.0, 2.0, 3.5]
        case .vocal:     return [-2.0, 1.0, 4.5, 3.5, 0.5]
        case .custom:    return [0.0, 0.0, 0.0, 0.0, 0.0]
        }
    }

    var defaultBassBoost: Float {
        switch self {
        case .bassBoost: return 6.0
        case .rock: return 2.5
        default: return 0.0
        }
    }
}

struct EqualizerSettings: Codable, Equatable, Sendable {
    static let bandFrequencies: [Float] = [60, 230, 910, 3600, 14000]
    static let bandLabels: [String] = ["60Hz", "230Hz", "910Hz", "3.6kHz", "14kHz"]

    var isEnabled: Bool = false
    var preset: EQPreset = .flat
    var bandGains: [Float] = [0, 0, 0, 0, 0] // -12.0 to +12.0 dB
    var bassBoost: Float = 0.0 // 0.0 to +12.0 dB

    // Slowed + Reverb DSP
    var slowedReverbEnabled: Bool = false
    var slowedRate: Float = 0.84 // 0.72...0.96
    var reverbWetMix: Float = 42.0 // 0...100%

    // 8D Spatial Audio DSP
    var spatial8DEnabled: Bool = false
    var spatial8DSpeedHz: Double = 0.18 // 0.08...0.36 Hz

    var requiresAudioEngineDSP: Bool {
        isEnabled || slowedReverbEnabled || spatial8DEnabled
    }
}
