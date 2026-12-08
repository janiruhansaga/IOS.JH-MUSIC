import SwiftUI
import SwiftData
import AuthenticationServices

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @State private var showClearCacheConfirm = false
    @State private var isEditingUpdateURL = false
    @State private var draftUpdateURL = ""

    private let appState = AppState.shared
    private let auth = AuthService.shared
    private let cloudSync = CloudSyncService.shared
    private let player = AudioPlayerEngine.shared
    private let commute = CommuteAlarmService.shared
    private let cache = CacheManager.shared
    private let updater = UpdateCheckerService.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.25
                )

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Settings")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        accountAndSyncCard
                        appearanceCard
                        playbackCard
                        commuteQuickCard
                        storageAndCacheCard
                        updatesCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, player.currentTrack == nil ? 96 : 168)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                cache.refreshSizes()
            }
            .confirmationDialog(
                "Clear Streaming Cache?",
                isPresented: $showClearCacheConfirm,
                titleVisibility: .visible
            ) {
                Button("Clear Streaming Cache (\(cache.formattedStreamingCacheSize))", role: .destructive) {
                    cache.clearStreamingCache()
                    Haptics.success()
                    appState.showToast("Streaming cache cleared. Offline downloads preserved.")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This clears temporary cached stream files only. Your Offline Downloads and Local Audio files will NOT be deleted.")
            }
            .alert("Remote Update Manifest URL", isPresented: $isEditingUpdateURL) {
                TextField("https://.../version.json", text: $draftUpdateURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save") {
                    let trimmed = draftUpdateURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        updater.versionCheckURLString = trimmed
                        appState.showToast("Updated manifest URL")
                    }
                }
                Button("Reset Default") {
                    updater.versionCheckURLString = UpdateCheckerService.defaultVersionURL
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enter the URL of a JSON file containing version, release_notes, and download_url.")
            }
        }
    }

    // MARK: - 1. Account & Cloud Sync Card

    private var accountAndSyncCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Account & Cloud Sync", icon: "person.crop.circle.fill")

            if let user = auth.currentUser, !auth.isGuestMode {
                HStack(spacing: 14) {
                    if let photoStr = user.photoURLString, let url = URL(string: photoStr) {
                        ArtworkImageView(url: url, cornerRadius: 28)
                            .frame(width: 56, height: 56)
                            .clipShape(Circle())
                    } else {
                        ZStack {
                            Circle().fill(JHColors.accentGradient)
                            Text(String(user.displayName.prefix(1)).uppercased())
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 56, height: 56)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.displayName)
                            .font(.headline)
                            .foregroundStyle(.white)
                        if let email = user.email {
                            Text(email)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        Label(cloudSync.syncState.label, systemImage: "icloud.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(JHColors.accentSecondary)
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await cloudSync.syncNow(modelContext: modelContext)
                            appState.showToast("Cloud sync complete")
                        }
                    } label: {
                        Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button(role: .destructive) {
                        auth.signOut()
                        appState.showToast("Signed out to Guest Mode")
                    } label: {
                        Text("Sign Out")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            } else {
                // Guest Mode Banner with inline Sign in with Google
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "person.fill.checkmark")
                            .font(.title2)
                            .foregroundStyle(JHColors.accentSecondary)
                            .frame(width: 44, height: 44)
                            .background(JHColors.accent.opacity(0.22), in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Guest Mode Active")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text("All favorites, playlists, history & downloads stay privately on-device with zero cloud calls.")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.68))
                        }
                    }

                    if let err = auth.authError {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }

                    Button {
                        Task {
                            await auth.signInWithGoogle()
                            if auth.isSignedIn {
                                await cloudSync.syncNow(modelContext: modelContext)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if auth.isAuthenticating {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: "g.circle.fill")
                            }
                            Text("Sign in with Google to Cloud Sync")
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .disabled(auth.isAuthenticating)

                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.fullName, .email]
                    } onCompletion: { result in
                        auth.handleAppleSignInResult(result)
                        if auth.isSignedIn {
                            Task { await cloudSync.syncNow(modelContext: modelContext) }
                        }
                    }
                    .signInWithAppleButtonStyle(.whiteOutline)
                    .frame(height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 2. Appearance Toggle (Apple Liquid Glass UI vs Standard Dark UI)

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Appearance", icon: "sparkles.rectangle.stack.fill")

            ForEach(UIThemeStyle.allCases) { style in
                let isSelected = appState.uiThemeStyle == style
                Button {
                    Haptics.selection()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        appState.uiThemeStyle = style
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: style == .liquidGlass ? "drop.halffull" : "moon.fill")
                            .font(.title3)
                            .foregroundStyle(isSelected ? JHColors.accentSecondary : .white.opacity(0.6))
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(style.rawValue)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                            Text(style.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.62))
                                .multilineTextAlignment(.leading)
                        }

                        Spacer()

                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? JHColors.accentSecondary : .white.opacity(0.35))
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(isSelected ? JHColors.accent.opacity(0.18) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isSelected ? JHColors.accentSecondary.opacity(0.6) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 3. Playback Settings (Quality, Autoplay, Equalizer)

    private var playbackCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Playback & Audio", icon: "hifispeaker.2.fill")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Audio Quality")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text(player.audioQuality.description)
                        .font(.caption)
                        .foregroundStyle(JHColors.accentSecondary)
                }

                Picker("Audio Quality", selection: Binding(
                    get: { player.audioQuality },
                    set: {
                        Haptics.selection()
                        player.audioQuality = $0
                    }
                )) {
                    ForEach(AudioQuality.allCases) { quality in
                        Text(quality.rawValue).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().background(Color.white.opacity(0.12))

            Toggle(isOn: Binding(
                get: { player.autoplayEnabled },
                set: { player.autoplayEnabled = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Endless Autoplay Radio")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Automatically append similar tracks from YouTube Music when your queue ends")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .tint(JHColors.accent)

            Divider().background(Color.white.opacity(0.12))

            Button {
                Haptics.light()
                appState.isEqualizerPresented = true
            } label: {
                HStack {
                    Label("5-Band Equalizer & Bass Boost", systemImage: "slider.vertical.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text(player.equalizerSettings.isEnabled ? player.equalizerSettings.preset.rawValue : "Off")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(player.equalizerSettings.isEnabled ? JHColors.accentSecondary : .white.opacity(0.5))
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .buttonStyle(.plain)
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 4. Bus & Train Stop Alarm Quick Configuration

    private var commuteQuickCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Bus & Train Stop Alarm", icon: "bus.fill")

            Button {
                Haptics.light()
                appState.isCommuteAlarmPresented = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(commute.isTracking ? "Active: \(commute.activeDestination?.name ?? "Tracking")" : "Configure Destination Stop Alarm")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(commute.isTracking ? .green : .white)
                        Text("Default radius: \(Int(commute.triggerRadiusMeters))m  •  Voice: \(commute.announcementLanguage.rawValue)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .buttonStyle(.plain)
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 5. Storage & Cache Manager

    private var storageAndCacheCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Storage & Cache", icon: "internaldrive.fill")

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Streaming Cache")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Temporary audio buffers & thumbnails")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Text(cache.formattedStreamingCacheSize)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(JHColors.accentSecondary)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Offline Downloads (Protected)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Saved permanently for offline listening")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Text(cache.formattedOfflineDownloadsSize)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.green)
            }

            Button(role: .destructive) {
                showClearCacheConfirm = true
            } label: {
                Label("Clear Streaming Cache", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 6. Automatic In-App Update Checker

    private var updatesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("App Updates", icon: "arrow.down.app.fill")

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("JH Music v\(updater.currentAppVersion) (Build \(updater.currentBuildNumber))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    if let status = updater.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(updater.availableUpdate != nil ? .green : .white.opacity(0.68))
                    } else {
                        Text("Automatically checks remote version.json on launch")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
            }

            if let update = updater.availableUpdate {
                VStack(alignment: .leading, spacing: 8) {
                    Text("New Version \(update.version) Available!")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.green)
                    Text(update.releaseNotes)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                    if let url = URL(string: update.downloadURL) {
                        Button {
                            openURL(url)
                        } label: {
                            Label("Download Update", systemImage: "arrow.up.right.square.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(12)
                .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    Task { await updater.checkForUpdates(isManual: true) }
                } label: {
                    HStack(spacing: 8) {
                        if updater.isChecking {
                            ProgressView().tint(.black).scaleEffect(0.85)
                        }
                        Text(updater.isChecking ? "Checking..." : "Check for Updates")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(updater.isChecking)

                Button {
                    draftUpdateURL = updater.versionCheckURLString
                    isEditingUpdateURL = true
                } label: {
                    Image(systemName: "link")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityLabel("Configure remote version.json URL")
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .foregroundStyle(.white)
    }
}
