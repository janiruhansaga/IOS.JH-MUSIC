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

        // Use a dedicated v2 store name + resilient recovery so upgrading over v1.0 NEVER crashes on launch.
        self.modelContainer = Self.makeResilientModelContainer(schema: schema)
    }

    private static func makeResilientModelContainer(schema: Schema) -> ModelContainer {
        let persistentConfig = ModelConfiguration(
            "JHMusic_v2",
            schema: schema,
            isStoredInMemoryOnly: false
        )
        if let container = try? ModelContainer(for: schema, configurations: [persistentConfig]) {
            return container
        }

        // If the existing store is corrupted or incompatible, remove store files and recreate cleanly.
        let storeURL = persistentConfig.url
        let fm = FileManager.default
        for suffix in ["", "-shm", "-wal"] {
            let candidate = URL(fileURLWithPath: storeURL.path + suffix)
            try? fm.removeItem(at: candidate)
        }
        if let recreated = try? ModelContainer(for: schema, configurations: [persistentConfig]) {
            return recreated
        }

        // Final guaranteed fallback: in-memory SwiftData container so the app NEVER crashes on launch.
        let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: [memoryConfig])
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
                let str = url.absoluteString
                if str.contains("maps") || str.contains("goo.gl") || url.scheme == "jhmusic" {
                    appState.pendingExternalMapsURL = str
                    appState.isCommuteAlarmPresented = true
                }
            }
            .task {
                // Wire background services safely after UI is live
                CrashDiagnosticsService.shared.installHandlers()
                _ = ShakeDetectorService.shared

                let container = modelContainer
                AudioPlayerEngine.shared.onTrackStarted = { track in
                    Task { @MainActor in
                        LibraryRepository.recordPlayHistory(track: track, in: container.mainContext)
                        LibraryRepository.incrementPlayCount(track: track, in: container.mainContext)
                    }
                }
                AudioPlayerEngine.shared.onListeningSecondsLogged = { track, seconds in
                    Task { @MainActor in
                        LibraryRepository.recordListeningSeconds(track: track, seconds: seconds, in: container.mainContext)
                    }
                }
                CommuteAlarmService.shared.onArrivalPauseMusic = {
                    AudioPlayerEngine.shared.pause()
                }

                await updater.checkForUpdates(isManual: false)
                if auth.isSignedIn {
                    await CloudSyncService.shared.syncNow(modelContext: modelContainer.mainContext)
                }
            }
        }
        .modelContainer(modelContainer)
    }
}
