import SwiftUI
import SwiftData
import AuthenticationServices
import UIKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @State private var showClearCacheConfirm = false
    @State private var showDeleteBackupConfirm = false
    @State private var isEditingUpdateURL = false
    @State private var draftUpdateURL = ""
    @State private var showDeveloperBroadcast = false
    @State private var broadcastVersion = "2.1.0"
    @State private var broadcastNotes = ""
    @State private var broadcastDownloadURL = "https://github.com/janiruhansaga/IOS.JH-MUSIC/releases/latest"

    private let appState = AppState.shared
    private let auth = AuthService.shared
    private let cloudSync = CloudSyncService.shared
    private let player = AudioPlayerEngine.shared
    private let commute = CommuteAlarmService.shared
    private let cache = CacheManager.shared
    private let updater = UpdateCheckerService.shared
    private let security = SecurityService.shared
    private let shake = ShakeDetectorService.shared
    private let backup = BackupService.shared
    private let crashDiag = CrashDiagnosticsService.shared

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
                    ScrollDockCollapseObserver(coordinateSpaceName: "settingsScroll")

                    VStack(alignment: .leading, spacing: 20) {
                        Text("Settings")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        accountAndSyncCard
                        cloudBackupCard
                        appearanceAndPalettesCard
                        christmasSnowfallCard
                        audioAndPlaybackCard
                        privacyAndSecurityCard
                        storageAndCacheCard
                        updatesAndDeveloperCard

                        // Shown ONLY if a local crash log was captured
                        if let crashLog = crashDiag.lastCrashLog {
                            crashDiagnosticsCard(log: crashLog)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, player.currentTrack == nil ? 104 : 176)
                }
                .coordinateSpace(name: "settingsScroll")
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                cache.refreshSizes()
                crashDiag.loadLastCrash()
            }
            .confirmationDialog("Clear Streaming Cache?", isPresented: $showClearCacheConfirm, titleVisibility: .visible) {
                Button("Clear Streaming Cache (\(cache.formattedStreamingCacheSize))", role: .destructive) {
                    cache.clearStreamingCache()
                    Haptics.success()
                    appState.showToast("Streaming cache cleared. Offline downloads preserved.")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears temporary stream buffers only. Offline Downloads & Local Audio are preserved.")
            }
            .confirmationDialog("Delete Cloud Backup?", isPresented: $showDeleteBackupConfirm, titleVisibility: .visible) {
                Button("Delete Backup", role: .destructive) {
                    backup.deleteBackup()
                    appState.showToast("Backup deleted")
                }
                Button("Cancel", role: .cancel) {}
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
            }
            .sheet(isPresented: $showDeveloperBroadcast) {
                developerBroadcastSheet
            }
        }
    }

    // MARK: - 1. Account & Cloud Sync

    private var accountAndSyncCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Account & Cloud Sync", icon: "person.crop.circle.fill")

            if let user = auth.currentUser, !auth.isGuestMode {
                HStack(spacing: 14) {
                    if let photoStr = user.photoURLString, let url = URL(string: photoStr) {
                        ArtworkImageView(url: url, cornerRadius: 28)
                            .frame(width: 54, height: 54)
                            .clipShape(Circle())
                    } else {
                        ZStack {
                            Circle().fill(JHColors.accentGradient)
                            Text(String(user.displayName.prefix(1)).uppercased())
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 54, height: 54)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.displayName).font(.headline).foregroundStyle(.white)
                        if let email = user.email {
                            Text(email).font(.caption).foregroundStyle(.white.opacity(0.68))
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
                            .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 12))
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
                            .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "person.fill.checkmark")
                            .font(.title2)
                            .foregroundStyle(JHColors.accentSecondary)
                            .frame(width: 44, height: 44)
                            .background(JHColors.accent.opacity(0.22), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Guest Mode Active").font(.headline).foregroundStyle(.white)
                            Text("Private on-device library with zero Firestore calls.")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.68))
                        }
                    }

                    if let err = auth.authError {
                        Text(err).font(.caption2).foregroundStyle(.orange)
                    }

                    Button {
                        Task {
                            await auth.signInWithGoogle()
                            if auth.isSignedIn { await cloudSync.syncNow(modelContext: modelContext) }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if auth.isAuthenticating { ProgressView().tint(.black) }
                            else { Image(systemName: "g.circle.fill") }
                            Text("Sign in with Google to Cloud Sync")
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13))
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
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                }
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 2. Cloud Library Backup (iCloud / Google Drive)

    private var cloudBackupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Cloud Music Library Backup", icon: "icloud.and.arrow.up.fill")

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(backup.settings.isConnected ? "Connected • \(backup.settings.providerName)" : "Not Connected")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(backup.settings.isConnected ? .green : .white)
                    if let date = backup.settings.lastBackupDate {
                        Text("Last backup: \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                    } else if let msg = backup.statusMessage {
                        Text(msg).font(.caption2).foregroundStyle(JHColors.accentSecondary)
                    }
                }
                Spacer()
                if !backup.settings.isConnected {
                    Button("Connect") { backup.connectAccount() }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(JHColors.accentGradient, in: Capsule())
                }
            }

            HStack(spacing: 8) {
                Button {
                    Task {
                        await backup.backupNow(modelContext: modelContext)
                        appState.showToast(backup.statusMessage ?? "Backup finished")
                    }
                } label: {
                    Label("Backup Now", systemImage: "arrow.up.doc.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(backup.isWorking)

                Button {
                    Task {
                        await backup.restoreNow(modelContext: modelContext)
                        appState.showToast(backup.statusMessage ?? "Restore finished")
                    }
                } label: {
                    Label("Restore", systemImage: "arrow.down.doc.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(backup.isWorking || !backup.hasExistingBackup)

                if backup.hasExistingBackup {
                    Button(role: .destructive) {
                        showDeleteBackupConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.red)
                            .frame(width: 40, height: 40)
                            .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }

            Picker("Auto-Backup Frequency", selection: Binding(
                get: { backup.settings.autoFrequency },
                set: { backup.settings.autoFrequency = $0 }
            )) {
                ForEach(BackupFrequency.allCases) { freq in
                    Text(freq.rawValue).tag(freq)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Wi-Fi Only Backup", isOn: Binding(
                get: { backup.settings.wifiOnly },
                set: { backup.settings.wifiOnly = $0 }
            ))
            .font(.subheadline)
            .foregroundStyle(.white)
            .tint(JHColors.accent)

            Toggle("Include Playlists & Favorites", isOn: Binding(
                get: { backup.settings.includePlaylistsAndFavorites },
                set: { backup.settings.includePlaylistsAndFavorites = $0 }
            ))
            .font(.subheadline)
            .foregroundStyle(.white)
            .tint(JHColors.accent)

            Toggle("Include Search History", isOn: Binding(
                get: { backup.settings.includeSearchHistory },
                set: { backup.settings.includeSearchHistory = $0 }
            ))
            .font(.subheadline)
            .foregroundStyle(.white)
            .tint(JHColors.accent)
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 3. Appearance & 7 Selectable Color Palettes

    private var appearanceAndPalettesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Appearance & Color Palettes", icon: "paintpalette.fill")

            Toggle(isOn: Binding(
                get: { appState.isLiquidGlass },
                set: { isGlass in
                    Haptics.selection()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        appState.uiThemeStyle = isGlass ? .liquidGlass : .standardDark
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Liquid Glass UI")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Frosted translucent glass surfaces & dynamic album-art ambient glow")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .tint(JHColors.accent)

            Divider().background(Color.white.opacity(0.12))

            Text("Theme Color Palette (7 Palettes)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.8))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AppColorPalette.allCases) { pal in
                        let isSelected = appState.colorPalette == pal
                        Button {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.25)) {
                                appState.colorPalette = pal
                            }
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(pal.gradient)
                                        .frame(width: 42, height: 42)
                                        .overlay(
                                            Circle().strokeBorder(isSelected ? Color.white : Color.clear, lineWidth: 2.5)
                                        )
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.black))
                                            .foregroundStyle(.black)
                                    }
                                }
                                Text(pal.rawValue)
                                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? .white : .white.opacity(0.68))
                                    .lineLimit(1)
                            }
                            .frame(width: 74)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 4. Seasonal Christmas / Snowfall Mode

    private var christmasSnowfallCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Christmas & Snowfall Mode", icon: "snowflake")

            Toggle("Enable Live Snowfall Overlay", isOn: Binding(
                get: { appState.snowfallSettings.isEnabled },
                set: { appState.snowfallSettings.isEnabled = $0 }
            ))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(JHColors.accent)

            if appState.snowfallSettings.isEnabled {
                Picker("Snowfall Mode", selection: Binding(
                    get: { appState.snowfallSettings.mode },
                    set: { appState.snowfallSettings.mode = $0 }
                )) {
                    ForEach(SnowfallMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if appState.snowfallSettings.mode == .periodic {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Periodic Interval")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.8))
                            Spacer()
                            Text("\(Int(appState.snowfallSettings.periodicIntervalSeconds))s")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(JHColors.accentSecondary)
                        }
                        Slider(
                            value: Binding(
                                get: { appState.snowfallSettings.periodicIntervalSeconds },
                                set: { appState.snowfallSettings.periodicIntervalSeconds = $0 }
                            ),
                            in: 10...600,
                            step: 10
                        )
                        .tint(JHColors.accentSecondary)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Snowflake Size / Scale")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer()
                        Text(String(format: "%.1fx", appState.snowfallSettings.snowflakeScale))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(JHColors.accentSecondary)
                    }
                    Slider(
                        value: Binding(
                            get: { appState.snowfallSettings.snowflakeScale },
                            set: { appState.snowfallSettings.snowflakeScale = $0 }
                        ),
                        in: 0.5...2.2,
                        step: 0.1
                    )
                    .tint(JHColors.accent)
                }

                Toggle("Festive Home Hero Banner", isOn: Binding(
                    get: { appState.snowfallSettings.showFestiveBanner },
                    set: { appState.snowfallSettings.showFestiveBanner = $0 }
                ))
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(JHColors.accent)

                Toggle("Santa Sleigh Launch Intro", isOn: Binding(
                    get: { appState.snowfallSettings.showSantaSleighIntro },
                    set: { appState.snowfallSettings.showSantaSleighIntro = $0 }
                ))
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(JHColors.accent)
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 5. Audio, Pro DSP, Shake-to-Skip, Dual Earbud & Stop Alarm

    private var audioAndPlaybackCard: some View {
        VStack(alignment: .leading, spacing: 15) {
            sectionTitle("Audio & Playback", icon: "hifispeaker.2.fill")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Audio Quality").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Text(player.audioQuality.description).font(.caption).foregroundStyle(JHColors.accentSecondary)
                }
                Picker("Audio Quality", selection: Binding(
                    get: { player.audioQuality },
                    set: { player.audioQuality = $0 }
                )) {
                    ForEach([AudioQuality.low, .normal, .high]) { q in
                        Text(q.rawValue).tag(q)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().background(Color.white.opacity(0.12))

            // Crossfade 0–12s
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Crossfade").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Text(player.crossfadeSeconds < 0.5 ? "Off" : "\(Int(player.crossfadeSeconds))s")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(JHColors.accentSecondary)
                }
                Slider(
                    value: Binding(
                        get: { player.crossfadeSeconds },
                        set: { player.crossfadeSeconds = $0 }
                    ),
                    in: 0...12,
                    step: 1
                )
                .tint(JHColors.accent)
            }

            Toggle("Gapless Playback", isOn: Binding(
                get: { player.gaplessEnabled },
                set: { player.gaplessEnabled = $0 }
            ))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(JHColors.accent)

            Toggle("Smart Autoplay (Duplicate-Free Radio)", isOn: Binding(
                get: { player.autoplayEnabled },
                set: { player.autoplayEnabled = $0 }
            ))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(JHColors.accent)

            Divider().background(Color.white.opacity(0.12))

            // Shake-to-Skip
            Toggle("Shake-to-Skip (CoreMotion)", isOn: Binding(
                get: { shake.isEnabled },
                set: { shake.isEnabled = $0 }
            ))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(JHColors.accent)

            if shake.isEnabled {
                Picker("Shake Sensitivity", selection: Binding(
                    get: { shake.sensitivity },
                    set: { shake.sensitivity = $0 }
                )) {
                    ForEach(ShakeSensitivity.allCases) { sens in
                        Text(sens.rawValue).tag(sens)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().background(Color.white.opacity(0.12))

            settingsNavRow(
                title: "Pro Audio DSP (EQ, Slowed+Reverb, 8D)",
                value: player.equalizerSettings.requiresAudioEngineDSP ? "Active" : "Off",
                icon: "slider.vertical.3"
            ) {
                appState.isEqualizerPresented = true
            }

            settingsNavRow(
                title: "Dual Earbud Split Stereo Studio",
                value: DualEarbudEngine.shared.isStereoEarbudsConnected ? "Connected" : "Studio",
                icon: "airpodspro"
            ) {
                appState.isDualEarbudPresented = true
            }

            settingsNavRow(
                title: "Bus & Train Stop Alarm",
                value: commute.isTracking ? "Active" : "\(Int(commute.triggerRadiusMeters))m",
                icon: "bus.fill"
            ) {
                appState.isCommuteAlarmPresented = true
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 6. Privacy & Security

    private var privacyAndSecurityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Privacy & Security", icon: "lock.shield.fill")

            Toggle(isOn: Binding(
                get: { security.isBiometricChatLockEnabled },
                set: { security.isBiometricChatLockEnabled = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Biometric Chat Vault Lock (\(security.biometricTypeName))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Require \(security.biometricTypeName) to open the Chat tab")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .tint(JHColors.accent)

            Toggle(isOn: Binding(
                get: { appState.appPrivacyShieldEnabled },
                set: { appState.appPrivacyShieldEnabled = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("App-Wide Privacy & Screen Protection")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Blur app preview in App Switcher & guard against screen capture")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .tint(JHColors.accent)

            Toggle(isOn: Binding(
                get: { appState.shareListeningActivity },
                set: { appState.shareListeningActivity = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Share Live Listening Activity")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Let accepted friends see what song you are currently playing")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .tint(JHColors.accent)
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 7. Storage & Cache

    private var storageAndCacheCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Storage & Cache", icon: "internaldrive.fill")

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Streaming Cache").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text("Temporary audio buffers & thumbnails").font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Text(cache.formattedStreamingCacheSize)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(JHColors.accentSecondary)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Offline Downloads (Protected)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text("Preserved when clearing cache").font(.caption2).foregroundStyle(.white.opacity(0.6))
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
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - 8. In-App Update Checker & Developer Live Update Broadcast

    private var updatesAndDeveloperCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("App Updates & Broadcast", icon: "arrow.down.app.fill")

            VStack(alignment: .leading, spacing: 2) {
                Text("JH Music v\(updater.currentAppVersion) (Build \(updater.currentBuildNumber))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(updater.statusMessage ?? "Automatically checks remote version.json on launch")
                    .font(.caption2)
                    .foregroundStyle(updater.availableUpdate != nil ? .green : .white.opacity(0.65))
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
                        Button { openURL(url) } label: {
                            Label("Download Update", systemImage: "arrow.up.right.square.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .padding(12)
                .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
            }

            HStack(spacing: 10) {
                Button {
                    Task { await updater.checkForUpdates(isManual: true) }
                } label: {
                    HStack(spacing: 8) {
                        if updater.isChecking { ProgressView().tint(.black).scaleEffect(0.85) }
                        Text(updater.isChecking ? "Checking..." : "Check for Updates")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 14))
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
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                }
            }

            Button {
                showDeveloperBroadcast = true
            } label: {
                HStack {
                    Label("Developer Live Update Broadcast Panel", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JHColors.accentSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(.top, 4)
            }
            .buttonStyle(.plain)
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    private var developerBroadcastSheet: some View {
        NavigationStack {
            Form {
                Section("Compose Remote version.json Broadcast") {
                    TextField("Target Version (e.g. 2.1.0)", text: $broadcastVersion)
                    TextField("Download URL", text: $broadcastDownloadURL)
                    TextField("Release Notes", text: $broadcastNotes, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section("Actions") {
                    Button("Copy version.json Payload") {
                        let json = """
                        {
                          "version": "\(broadcastVersion)",
                          "build_number": 3,
                          "release_notes": "\(broadcastNotes.replacingOccurrences(of: "\"", with: "'"))",
                          "download_url": "\(broadcastDownloadURL)",
                          "is_mandatory": false
                        }
                        """
                        UIPasteboard.general.string = json
                        Haptics.success()
                        appState.showToast("Copied version.json to clipboard")
                    }
                    Button("Preview Update Popup Live") {
                        updater.availableUpdate = AppUpdateInfo(
                            version: broadcastVersion,
                            buildNumber: 3,
                            releaseNotes: broadcastNotes.isEmpty ? "Live developer broadcast preview." : broadcastNotes,
                            downloadURL: broadcastDownloadURL,
                            isMandatory: false
                        )
                        showDeveloperBroadcast = false
                        updater.showUpdateAlert = true
                    }
                }
            }
            .navigationTitle("Live Update Broadcast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showDeveloperBroadcast = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 9. Crash Diagnostics (Visible ONLY if a Crash Occurred)

    private func crashDiagnosticsCard(log: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Crash Diagnostics", icon: "exclamationmark.triangle.fill")
            Text("A previous crash report was captured locally:")
                .font(.caption)
                .foregroundStyle(.orange)

            ScrollView {
                Text(log)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 130)
            .padding(10)
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 10) {
                Button {
                    crashDiag.copyCrashLog()
                    appState.showToast("Crash log copied")
                } label: {
                    Label("Copy Log", systemImage: "doc.on.doc")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 12))
                }

                Button(role: .destructive) {
                    crashDiag.clearCrashLog()
                    appState.showToast("Crash log cleared")
                } label: {
                    Label("Clear", systemImage: "trash")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - Helpers

    private func settingsNavRow(title: String, value: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Text(value)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(JHColors.accentSecondary)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .foregroundStyle(.white)
    }
}
