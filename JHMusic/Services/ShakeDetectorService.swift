import Foundation
import CoreMotion

@MainActor
@Observable
final class ShakeDetectorService {
    static let shared = ShakeDetectorService()

    var isEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "jh_shake_skip_enabled")
            updateMonitoring()
        }
    }

    var sensitivity: ShakeSensitivity = .normal {
        didSet {
            UserDefaults.standard.set(sensitivity.rawValue, forKey: "jh_shake_skip_sensitivity")
        }
    }

    private let motionManager = CMMotionManager()
    private var lastShakeTime: Date = .distantPast

    private init() {
        isEnabled = UserDefaults.standard.bool(forKey: "jh_shake_skip_enabled")
        if let raw = UserDefaults.standard.string(forKey: "jh_shake_skip_sensitivity"),
           let s = ShakeSensitivity(rawValue: raw) {
            sensitivity = s
        }
        updateMonitoring()
    }

    func updateMonitoring() {
        if isEnabled {
            startMonitoring()
        } else {
            stopMonitoring()
        }
    }

    private func startMonitoring() {
        guard motionManager.isAccelerometerAvailable else { return }
        guard !motionManager.isAccelerometerActive else { return }

        motionManager.accelerometerUpdateInterval = 0.08
        motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let accel = data?.acceleration else { return }
            let magnitude = sqrt(accel.x * accel.x + accel.y * accel.y + accel.z * accel.z)
            if magnitude >= self.sensitivity.accelerationThreshold {
                let now = Date()
                if now.timeIntervalSince(self.lastShakeTime) > 1.35 {
                    self.lastShakeTime = now
                    Task { @MainActor in
                        guard AudioPlayerEngine.shared.currentTrack != nil else { return }
                        Haptics.medium()
                        AudioPlayerEngine.shared.nextTrack(userInitiated: true)
                        AppState.shared.showToast("Skipped track (Shake)")
                    }
                }
            }
        }
    }

    private func stopMonitoring() {
        if motionManager.isAccelerometerActive {
            motionManager.stopAccelerometerUpdates()
        }
    }
}
