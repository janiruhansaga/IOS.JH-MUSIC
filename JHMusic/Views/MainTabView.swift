import SwiftUI

struct MainTabView: View {
    @Environment(\.openURL) private var openURL

    private let appState = AppState.shared
    private let player = AudioPlayerEngine.shared
    private let commute = CommuteAlarmService.shared
    private let updater = UpdateCheckerService.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            // Tab Content Container
            Group {
                switch appState.selectedTab {
                case .home:
                    HomeView()
                case .search:
                    SearchView()
                case .library:
                    LibraryView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Persistent Floating Mini Player + Custom Liquid Glass Tab Bar
            VStack(spacing: 8) {
                MiniPlayerBar()
                bottomTabBar
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.84), value: player.currentTrack?.id)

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
        }
        .preferredColorScheme(.dark)
        // Expandable Full-Screen Now Playing Sheet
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
        // Equalizer Sheet (accessible from Settings as well as Now Playing)
        .sheet(isPresented: Binding(
            get: { appState.isEqualizerPresented },
            set: { appState.isEqualizerPresented = $0 }
        )) {
            EqualizerView()
                .presentationDragIndicator(.visible)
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
    }

    // MARK: - Bottom 4-Tab Bar (Home, Search, Library, Settings)

    private var bottomTabBar: some View {
        HStack(spacing: 4) {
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
                            .font(.system(size: 19, weight: isSelected ? .bold : .medium))
                            .scaleEffect(isSelected ? 1.08 : 1.0)

                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium))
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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .jhSurface(cornerRadius: 24, style: appState.uiThemeStyle)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}
