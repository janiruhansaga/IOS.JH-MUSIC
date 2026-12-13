import SwiftUI
import SwiftData

struct MainTabView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext

    @State private var showSantaIntro = false

    private let appState = AppState.shared
    private let player = AudioPlayerEngine.shared
    private let commute = CommuteAlarmService.shared
    private let updater = UpdateCheckerService.shared
    private let security = SecurityService.shared
    private let backup = BackupService.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            // 5-Tab Content Container
            Group {
                switch appState.selectedTab {
                case .home:
                    HomeView()
                case .search:
                    SearchView()
                case .library:
                    LibraryView()
                case .chat:
                    ChatView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Apple iOS 26 Collapsible Bottom Dock + Floating Mini Player
            dockAndMiniPlayerContainer

            // Seasonal Live Snowfall Overlay
            SnowfallOverlay()

            // Optional Santa Sleigh Launch Intro Animation
            if showSantaIntro {
                SantaSleighIntroOverlay(isPresented: $showSantaIntro)
            }

            // Transient Top Toast Notification
            if let toast = appState.toastMessage {
                VStack {
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .jhSurface(cornerRadius: 20, style: .liquidGlass)
                        .padding(.top, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }

            // App-Wide Privacy Shield (App Switcher Blur / Screen Recording Protection)
            if appState.appPrivacyShieldEnabled && (security.isAppSwitcherBlurActive || security.isScreenBeingCaptured) {
                privacyShieldOverlay
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if appState.snowfallSettings.isEnabled && appState.snowfallSettings.showSantaSleighIntro {
                showSantaIntro = true
            }
            backup.checkReinstallRestorePrompt(modelContext: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            security.isAppSwitcherBlurActive = (phase != .active)
            if phase == .background {
                security.lockChatVault()
            }
        }
        // Expandable Full-Screen Artwork-Only Now Playing Sheet
        .fullScreenCover(isPresented: Binding(
            get: { appState.isNowPlayingPresented },
            set: { appState.isNowPlayingPresented = $0 }
        )) {
            NowPlayingView()
        }
        // Bus & Train Stop Alarm Sheet
        .sheet(isPresented: Binding(
            get: { appState.isCommuteAlarmPresented },
            set: { appState.isCommuteAlarmPresented = $0 }
        )) {
            CommuteStopAlarmView()
                .presentationDragIndicator(.visible)
        }
        // Pro Audio Equalizer, Slowed+Reverb & 8D Sheet
        .sheet(isPresented: Binding(
            get: { appState.isEqualizerPresented },
            set: { appState.isEqualizerPresented = $0 }
        )) {
            EqualizerView()
                .presentationDragIndicator(.visible)
        }
        // Dual Earbud Split Stereo Studio Sheet
        .sheet(isPresented: Binding(
            get: { appState.isDualEarbudPresented },
            set: { appState.isDualEarbudPresented = $0 }
        )) {
            DualEarbudStudioView()
                .presentationDragIndicator(.visible)
        }
        // Mic Song Finder Sheet
        .sheet(isPresented: Binding(
            get: { appState.isMicFinderPresented },
            set: { appState.isMicFinderPresented = $0 }
        )) {
            MicSongFinderSheet()
                .presentationDragIndicator(.visible)
        }
        // JH Wrapped Analytics Sheet
        .sheet(isPresented: Binding(
            get: { appState.isWrappedPresented },
            set: { appState.isWrappedPresented = $0 }
        )) {
            JHWrappedView()
                .presentationDragIndicator(.visible)
        }
        // Sleep Timer Sheet
        .sheet(isPresented: Binding(
            get: { appState.isSleepTimerPresented },
            set: { appState.isSleepTimerPresented = $0 }
        )) {
            SleepTimerSheet()
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        // Artist Profile Sheet
        .sheet(item: Binding(
            get: { appState.selectedArtistTarget },
            set: { appState.selectedArtistTarget = $0 }
        )) { target in
            ArtistDetailSheet(target: target)
        }
        // Add to Playlist Sheet
        .sheet(item: Binding(
            get: { appState.trackToAddToPlaylist },
            set: { appState.trackToAddToPlaylist = $0 }
        )) { track in
            AddToPlaylistSheet(track: track)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        // Global Commute Arrival Alert Dialog
        .alert(
            "Approaching Your Stop!",
            isPresented: Binding(
                get: { commute.hasArrived },
                set: { commute.hasArrived = $0 }
            )
        ) {
            Button("Resume Music") {
                commute.dismissArrivalAlert(resumeMusic: true)
            }
            Button("Dismiss", role: .cancel) {
                commute.dismissArrivalAlert(resumeMusic: false)
            }
        } message: {
            Text("You have arrived near \(commute.arrivedDestinationName). Playback was automatically paused so you don't miss your stop.")
        }
        // Global In-App Update Available Alert Popup
        .alert(
            "Update Available (v\(updater.availableUpdate?.version ?? ""))",
            isPresented: Binding(
                get: { updater.showUpdateAlert },
                set: { updater.showUpdateAlert = $0 }
            )
        ) {
            if let urlStr = updater.availableUpdate?.downloadURL, let url = URL(string: urlStr) {
                Button("Download Update") {
                    openURL(url)
                }
            }
            Button("Later", role: .cancel) {}
        } message: {
            Text(updater.availableUpdate?.releaseNotes ?? "A newer version of JH Music is ready to install.")
        }
        // Automatic Reinstall Cloud Backup Restore Prompt
        .alert(
            "Restore JH Music Backup?",
            isPresented: Binding(
                get: { backup.shouldPromptReinstallRestore },
                set: { backup.shouldPromptReinstallRestore = $0 }
            )
        ) {
            Button("Restore Now") {
                Task {
                    await backup.restoreNow(modelContext: modelContext)
                    appState.showToast("Library restored from backup!")
                }
            }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("We detected an existing JH Music library backup. Would you like to restore your Favorites, Playlists, and Search History?")
        }
    }

    // MARK: - Apple iOS 26 Collapsible Dock & Mini Player Morphing

    private var dockAndMiniPlayerContainer: some View {
        Group {
            if appState.isDockCollapsed {
                HStack(spacing: 10) {
                    // Circular Home/Expand Dock Pill on the left
                    Button {
                        Haptics.medium()
                        appState.expandDock()
                    } label: {
                        Image(systemName: appState.selectedTab.systemImage)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(JHColors.accentSecondary)
                            .frame(width: 54, height: 54)
                            .jhSurface(cornerRadius: 27, style: appState.uiThemeStyle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Expand navigation dock")

                    if player.currentTrack != nil {
                        MiniPlayerBar(isCompactInline: true)
                    } else {
                        Spacer()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .transition(.scale(scale: 0.94).combined(with: .opacity))
            } else {
                VStack(spacing: 8) {
                    MiniPlayerBar(isCompactInline: false)
                    bottomTabBar
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: appState.isDockCollapsed)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: player.currentTrack?.id)
    }

    // MARK: - 5-Tab Bottom Floating Pill (Home, Search, Library, Chat, Settings)

    private var bottomTabBar: some View {
        HStack(spacing: 2) {
            ForEach(MainTab.allCases) { tab in
                let isSelected = appState.selectedTab == tab
                Button {
                    Haptics.selection()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                        appState.selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                            .scaleEffect(isSelected ? 1.08 : 1.0)

                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? JHColors.accentSecondary : .white.opacity(0.62))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(JHColors.accent.opacity(0.22))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .jhSurface(cornerRadius: 24, style: appState.uiThemeStyle)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    private var privacyShieldOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: security.isScreenBeingCaptured ? "eye.trianglebadge.exclamationmark.fill" : "lock.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(JHColors.accentSecondary)
                Text(security.isScreenBeingCaptured ? "Screen Capture Detected" : "JH Music Privacy Shield")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text("App-Wide Privacy Protection is enabled in Settings.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(24)
            .jhSurface(cornerRadius: 24, style: .liquidGlass)
        }
        .transition(.opacity)
    }
}
