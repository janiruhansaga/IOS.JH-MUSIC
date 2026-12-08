import SwiftUI
import SwiftData
import UserNotifications

final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

@main
struct JHMusicApp: App {
    private let notificationDelegate = AppNotificationDelegate()
    private let auth = AuthService.shared
    private let updater = UpdateCheckerService.shared

    let modelContainer: ModelContainer

    init() {
        UNUserNotificationCenter.current().delegate = notificationDelegate

        let schema = Schema([
            FavoriteTrackEntity.self,
            PlayHistoryEntity.self,
            DownloadedTrackEntity.self,
            LocalAudioTrackEntity.self,
            PlaylistEntity.self,
            PlaylistTrackEntry.self,
            SearchHistoryEntity.self,
            RecentStopEntity.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }

        // Wire audio engine track start -> record local Play History
        let container = self.modelContainer
        AudioPlayerEngine.shared.onTrackStarted = { track in
            Task { @MainActor in
                LibraryRepository.recordPlayHistory(track: track, in: container.mainContext)
            }
        }

        // Wire commute alarm arrival -> automatically pause playback
        CommuteAlarmService.shared.onArrivalPauseMusic = {
            AudioPlayerEngine.shared.pause()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if auth.hasCompletedOnboarding {
                    MainTabView()
                        .transition(.opacity)
                } else {
                    WelcomeView()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: auth.hasCompletedOnboarding)
            .preferredColorScheme(.dark)
            .task {
                // Automatic remote version.json check on launch
                await updater.checkForUpdates(isManual: false)
                // If user is signed in (not Guest Mode), sync Favorites & Playlists
                if auth.isSignedIn {
                    await CloudSyncService.shared.syncNow(modelContext: modelContainer.mainContext)
                }
            }
        }
        .modelContainer(modelContainer)
    }
}
