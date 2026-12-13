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
    private let appState = AppState.shared

    let modelContainer: ModelContainer

    init() {
        UNUserNotificationCenter.current().delegate = notificationDelegate
        CrashDiagnosticsService.shared.installHandlers()
        _ = ShakeDetectorService.shared

        let schema = Schema([
            FavoriteTrackEntity.self,
            PlayHistoryEntity.self,
            DownloadedTrackEntity.self,
            LocalAudioTrackEntity.self,
            PlaylistEntity.self,
            PlaylistTrackEntry.self,
            SearchHistoryEntity.self,
            RecentStopEntity.self,
            ListeningStatEntity.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }

        let container = self.modelContainer

        // Track start -> record local Play History & JH Wrapped play count
        AudioPlayerEngine.shared.onTrackStarted = { track in
            Task { @MainActor in
                LibraryRepository.recordPlayHistory(track: track, in: container.mainContext)
                LibraryRepository.incrementPlayCount(track: track, in: container.mainContext)
            }
        }

        // Real listening time ticks -> JH Wrapped analytics
        AudioPlayerEngine.shared.onListeningSecondsLogged = { track, seconds in
            Task { @MainActor in
                LibraryRepository.recordListeningSeconds(track: track, seconds: seconds, in: container.mainContext)
            }
        }

        // Commute stop alarm arrival -> pause playback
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
            .onOpenURL { url in
                // Open shared Google Maps / Apple Maps links or jhmusic://stop?... directly in Commute Stop Alarm
                let str = url.absoluteString
                if str.contains("maps") || str.contains("goo.gl") || url.scheme == "jhmusic" {
                    appState.pendingExternalMapsURL = str
                    appState.isCommuteAlarmPresented = true
                }
            }
            .task {
                await updater.checkForUpdates(isManual: false)
                if auth.isSignedIn {
                    await CloudSyncService.shared.syncNow(modelContext: modelContainer.mainContext)
                }
            }
        }
        .modelContainer(modelContainer)
    }
}
