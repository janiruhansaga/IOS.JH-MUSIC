import SwiftUI
import SwiftData
import CoreLocation

struct CommuteStopAlarmView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RecentStopEntity.lastUsedAt, order: .reverse)
    private var recentStops: [RecentStopEntity]

    @State private var searchQuery = ""
    @State private var selectedDestination: CommuteDestination?
    @State private var pulseRadar = false
    @State private var showMapPicker = false

    private let commute = CommuteAlarmService.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: AudioPlayerEngine.shared.currentTrack?.artworkURL,
                    trackId: AudioPlayerEngine.shared.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.28
                )

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        if commute.isTracking, let active = commute.activeDestination {
                            liveRadarCard(destination: active)
                        }

                        destinationPickerCard
                        if !recentStops.isEmpty {
                            recentStopsCard
                        }
                        alertRadiusCard
                        voiceSettingsCard
                        permissionHintCard
                        primaryActionButton
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Bus & Train Stop Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if let pendingLink = appState.pendingExternalMapsURL {
                appState.pendingExternalMapsURL = nil
                if let parsed = commute.parseCoordinatesOrMapsLink(pendingLink) {
                    selectedDestination = parsed
                } else {
                    searchQuery = pendingLink
                    commute.searchPlaces(query: pendingLink)
                }
            }
            if selectedDestination == nil {
                selectedDestination = commute.activeDestination
            }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: false)) {
                pulseRadar = true
            }
        }
        .sheet(isPresented: $showMapPicker) {
            let startCoord = selectedDestination?.coordinate
                ?? commute.currentLocation?.coordinate
                ?? CLLocationCoordinate2D(latitude: 6.9271, longitude: 79.8612)
            CommuteMapPickerView(
                initialCoordinate: startCoord,
                alertRadiusMeters: commute.triggerRadiusMeters
            ) { picked in
                selectedDestination = picked
            }
        }
    }

    // MARK: - Live Animated GPS Radar Card

    private func liveRadarCard(destination: CommuteDestination) -> some View {
        VStack(spacing: 16) {
            ZStack {
                ForEach(0..<3, id: \.self) { ring in
                    Circle()
                        .stroke(Color.green.opacity(pulseRadar ? 0.0 : 0.45), lineWidth: 2)
                        .frame(
                            width: pulseRadar ? CGFloat(130 + ring * 26) : 44,
                            height: pulseRadar ? CGFloat(130 + ring * 26) : 44
                        )
                        .animation(
                            .easeOut(duration: 2.1)
                            .repeatForever(autoreverses: false)
                            .delay(Double(ring) * 0.55),
                            value: pulseRadar
                        )
                }

                Circle()
                    .fill(Color.green.opacity(0.22))
                    .frame(width: 68, height: 68)

                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(.green)
            }
            .frame(height: 140)

            VStack(spacing: 4) {
                Text("TRACKING LIVE IN BACKGROUND")
                    .font(.caption2.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(.green)

                Text(destination.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                if !destination.subtitle.isEmpty {
                    Text(destination.subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }

            HStack(spacing: 14) {
                metricBox(title: "Distance", value: commute.formattedDistance, icon: "point.topleft.down.curvedto.point.bottomright.up")
                metricBox(title: "Est. ETA", value: commute.formattedETA, icon: "clock.fill")
                metricBox(title: "Alert Radius", value: "\(Int(commute.triggerRadiusMeters))m", icon: "bell.badge.fill")
            }

            Button(role: .destructive) {
                Haptics.medium()
                commute.stopAlarm()
                appState.showToast("Stop Alarm stopped")
            } label: {
                Label("Stop Tracking", systemImage: "stop.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Color.red.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .jhSurface(cornerRadius: 24, style: appState.uiThemeStyle, padding: 18)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.green.opacity(0.42), lineWidth: 1.2)
        )
    }

    private func metricBox(title: String, value: String, icon: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.green)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Destination Picker

    private var destinationPickerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Destination Stop", systemImage: "mappin.and.ellipse")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Haptics.light()
                    showMapPicker = true
                } label: {
                    Label("Pick on Map", systemImage: "map.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(JHColors.accentSecondary, in: Capsule())
                }
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.6))
                TextField("Search bus stop, railway station, or paste Maps link...", text: $searchQuery)
                    .foregroundStyle(.white)
                    .tint(JHColors.accentSecondary)
                    .onChange(of: searchQuery) { _, newValue in
                        commute.searchPlaces(query: newValue)
                    }
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        commute.searchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if let selected = selectedDestination {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(JHColors.accentSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text(selected.subtitle.isEmpty ? String(format: "%.4f, %.4f", selected.latitude, selected.longitude) : selected.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(10)
                .background(JHColors.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if commute.isSearchingPlaces {
                HStack(spacing: 8) {
                    ProgressView().tint(.white).scaleEffect(0.8)
                    Text("Searching Apple Maps & OpenStreetMap...")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
                .padding(.vertical, 4)
            } else if let err = commute.searchError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if !commute.searchResults.isEmpty {
                VStack(spacing: 4) {
                    ForEach(commute.searchResults.prefix(6)) { place in
                        Button {
                            Haptics.selection()
                            selectedDestination = place
                            searchQuery = ""
                            commute.searchResults = []
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "tram.fill")
                                    .font(.caption)
                                    .foregroundStyle(JHColors.accentSecondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if !place.subtitle.isEmpty {
                                        Text(place.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.6))
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - Recent Stops

    private var recentStopsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent Stops")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(recentStops.prefix(8)) { stop in
                        let dest = stop.toDestination()
                        let isSelected = selectedDestination?.id == dest.id
                        Button {
                            Haptics.selection()
                            selectedDestination = dest
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.fill")
                                    .font(.caption2)
                                Text(dest.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSelected ? .black : .white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? AnyShapeStyle(JHColors.accentGradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - Alert Radius (Default 100m + Presets + Slider)

    private var alertRadiusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Alert Radius", systemImage: "dot.radiowaves.left.and.right")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Text(commute.triggerRadiusMeters >= 1000
                     ? String(format: "%.1f km", commute.triggerRadiusMeters / 1000.0)
                     : "\(Int(commute.triggerRadiusMeters)) m")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(JHColors.accentSecondary)
            }

            HStack(spacing: 8) {
                ForEach(CommuteRadiusPreset.presets) { preset in
                    let isSelected = Int(commute.triggerRadiusMeters) == Int(preset.id)
                    Button {
                        Haptics.selection()
                        commute.triggerRadiusMeters = preset.id
                    } label: {
                        Text(preset.label)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isSelected ? .black : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                isSelected ? AnyShapeStyle(JHColors.accentGradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Slider(
                value: Binding(
                    get: { commute.triggerRadiusMeters },
                    set: { commute.triggerRadiusMeters = $0 }
                ),
                in: 50...2000,
                step: 25
            )
            .tint(JHColors.accentSecondary)
        }
        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - Voice Announcement Settings (Sinhala, English, Both + Test Voice)

    private var voiceSettingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Voice Announcement", systemImage: "waveform.and.mic")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Haptics.light()
                    commute.testVoice()
                } label: {
                    Label("Test Voice", systemImage: "play.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(JHColors.accentSecondary, in: Capsule())
                }
            }

            Picker("Language", selection: Binding(
                get: { commute.announcementLanguage },
                set: {
                    Haptics.selection()
                    commute.announcementLanguage = $0
                }
            )) {
                ForEach(AnnouncementLanguage.allCases) { lang in
                    Text(lang.rawValue).tag(lang)
                }
            }
            .pickerStyle(.segmented)

            Text("When you enter the alert radius, JH Music automatically pauses playback, vibrates strongly, fires a notification, and announces your stop offline via iOS speech synthesis.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))
        }
        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
    }

    // MARK: - Location Permission Guidance

    @ViewBuilder
    private var permissionHintCard: some View {
        if commute.authorizationStatus == .denied || commute.authorizationStatus == .restricted {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Location permission is disabled. Enable \"Always\" location access in iOS Settings for background stop alerts.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle, padding: 12)
        }
    }

    // MARK: - Primary Start Alarm CTA

    private var primaryActionButton: some View {
        Button {
            guard let destination = selectedDestination else {
                appState.showToast("Select a destination stop first")
                return
            }
            LibraryRepository.saveRecentStop(destination, in: modelContext)
            commute.startAlarm(for: destination)
            appState.showToast("Stop Alarm armed for \(destination.name)")
        } label: {
            HStack(spacing: 10) {
                Image(systemName: commute.isTracking ? "arrow.clockwise.circle.fill" : "bell.badge.waveform.fill")
                    .font(.title3)
                Text(commute.isTracking ? "Update Active Stop Alarm" : "Start Commute Stop Alarm")
                    .font(.headline)
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                selectedDestination == nil ? AnyShapeStyle(Color.white.opacity(0.25)) : AnyShapeStyle(JHColors.accentGradient),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
        }
        .disabled(selectedDestination == nil)
    }
}
