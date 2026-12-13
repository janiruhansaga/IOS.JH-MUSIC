import Foundation
import LocalAuthentication
import UIKit

@MainActor
@Observable
final class SecurityService {
    static let shared = SecurityService()

    var isBiometricChatLockEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(isBiometricChatLockEnabled, forKey: "jh_chat_biometric_lock")
            if !isBiometricChatLockEnabled {
                isChatVaultUnlocked = true
            } else {
                isChatVaultUnlocked = false
            }
        }
    }

    var isChatVaultUnlocked: Bool = false
    var isScreenBeingCaptured: Bool = false
    var isAppSwitcherBlurActive: Bool = false
    var biometricError: String?

    var biometricTypeName: String {
        let context = LAContext()
        var err: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            return "Passcode"
        }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Biometrics"
        }
    }

    private init() {
        isBiometricChatLockEnabled = UserDefaults.standard.bool(forKey: "jh_chat_biometric_lock")
        isChatVaultUnlocked = !isBiometricChatLockEnabled
        isScreenBeingCaptured = UIScreen.main.isCaptured

        NotificationCenter.default.addObserver(
            forName: UIScreen.capturedDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isScreenBeingCaptured = UIScreen.main.isCaptured
            }
        }
    }

    func lockChatVault() {
        if isBiometricChatLockEnabled {
            isChatVaultUnlocked = false
        }
    }

    func authenticateChatVault() async {
        biometricError = nil
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        let reason = "Unlock JH Music Secure Chat Vault"

        var authError: NSError?
        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError)
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication

        do {
            let success = try await context.evaluatePolicy(policy, localizedReason: reason)
            if success {
                isChatVaultUnlocked = true
                Haptics.success()
            }
        } catch {
            biometricError = error.localizedDescription
        }
    }
}
