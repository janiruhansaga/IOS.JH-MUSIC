import Foundation
import AuthenticationServices
import UIKit
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

@MainActor
@Observable
final class AuthService {
    static let shared = AuthService()

    var hasCompletedOnboarding: Bool = false {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "jh_onboarding_done") }
    }
    var isGuestMode: Bool = true {
        didSet { UserDefaults.standard.set(isGuestMode, forKey: "jh_is_guest_mode") }
    }
    var currentUser: UserProfile?
    var isAuthenticating: Bool = false
    var authError: String?

    var isSignedIn: Bool {
        !isGuestMode && currentUser != nil
    }

    var isFirebaseConfigured: Bool {
        Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    }

    private init() {
        configureFirebaseIfAvailable()
        restoreSession()
    }

    private func configureFirebaseIfAvailable() {
        #if canImport(FirebaseCore)
        if isFirebaseConfigured && FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        #endif
    }

    private func restoreSession() {
        hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "jh_onboarding_done")
        if UserDefaults.standard.object(forKey: "jh_is_guest_mode") != nil {
            isGuestMode = UserDefaults.standard.bool(forKey: "jh_is_guest_mode")
        }

        if let data = UserDefaults.standard.data(forKey: "jh_user_profile"),
           let profile = try? JSONDecoder().decode(UserProfile.self, from: data) {
            currentUser = profile
            isGuestMode = false
        }

        #if canImport(FirebaseAuth)
        if isFirebaseConfigured, let fbUser = Auth.auth().currentUser {
            currentUser = UserProfile(
                uid: fbUser.uid,
                displayName: fbUser.displayName ?? "JH Music Listener",
                email: fbUser.email,
                photoURLString: fbUser.photoURL?.absoluteString,
                provider: "google"
            )
            isGuestMode = false
            hasCompletedOnboarding = true
        }
        #endif
    }

    private func persistProfile(_ profile: UserProfile?) {
        if let profile, let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: "jh_user_profile")
        } else {
            UserDefaults.standard.removeObject(forKey: "jh_user_profile")
        }
    }

    // MARK: - Guest Mode

    func continueAsGuest() {
        authError = nil
        currentUser = nil
        persistProfile(nil)
        isGuestMode = true
        hasCompletedOnboarding = true
        Haptics.selection()
    }

    // MARK: - Google Sign-In (Firebase Auth + GoogleSignIn-iOS)

    func signInWithGoogle() async {
        authError = nil
        isAuthenticating = true
        defer { isAuthenticating = false }

        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(GoogleSignIn)
        guard isFirebaseConfigured, let clientID = FirebaseApp.app()?.options.clientID else {
            authError = "Add GoogleService-Info.plist from Firebase Console to enable Google Sign-In & Cloud Firestore sync."
            return
        }
        guard let rootVC = topViewController() else {
            authError = "Unable to present Google Sign-In window."
            return
        }

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: rootVC)
            guard let idToken = result.user.idToken?.tokenString else {
                authError = "Google Sign-In did not return an ID token."
                return
            }
            let credential = GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: result.user.accessToken.tokenString
            )
            let authResult = try await Auth.auth().signIn(with: credential)
            let user = authResult.user
            let profile = UserProfile(
                uid: user.uid,
                displayName: user.displayName ?? result.user.profile?.name ?? "JH Music User",
                email: user.email ?? result.user.profile?.email,
                photoURLString: user.photoURL?.absoluteString ?? result.user.profile?.imageURL(withDimension: 200)?.absoluteString,
                provider: "google"
            )
            currentUser = profile
            persistProfile(profile)
            isGuestMode = false
            hasCompletedOnboarding = true
            Haptics.success()
        } catch {
            authError = error.localizedDescription
        }
        #else
        authError = "Google Sign-In requires linking FirebaseAuth & GoogleSignIn Swift Packages and adding GoogleService-Info.plist (see README.md). You can use Sign in with Apple or Guest Mode right now."
        #endif
    }

    // MARK: - Sign in with Apple (Native AuthenticationServices)

    func handleAppleSignInResult(_ result: Result<ASAuthorization, Error>) {
        authError = nil
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                authError = "Invalid Apple ID credential."
                return
            }
            let fullName = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }
                .joined(separator: " ")
            let displayName = fullName.isEmpty ? (currentUser?.displayName ?? "Apple Music Listener") : fullName
            let profile = UserProfile(
                uid: credential.user,
                displayName: displayName,
                email: credential.email ?? currentUser?.email,
                photoURLString: nil,
                provider: "apple"
            )
            currentUser = profile
            persistProfile(profile)
            isGuestMode = false
            hasCompletedOnboarding = true
            Haptics.success()

        case .failure(let error):
            if (error as NSError).code != ASAuthorizationError.canceled.rawValue {
                authError = error.localizedDescription
            }
        }
    }

    // MARK: - Sign Out

    func signOut() {
        #if canImport(FirebaseAuth)
        if isFirebaseConfigured {
            try? Auth.auth().signOut()
        }
        #endif
        #if canImport(GoogleSignIn)
        GIDSignIn.sharedInstance.signOut()
        #endif

        currentUser = nil
        persistProfile(nil)
        isGuestMode = true
        CloudSyncService.shared.syncState = .guestLocalOnly
        Haptics.selection()
    }

    private func topViewController() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
    }
}
