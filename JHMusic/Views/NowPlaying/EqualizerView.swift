import SwiftUI

struct EqualizerView: View {
    @Environment(\.dismiss) private var dismiss
    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.25
                )

                ScrollView {
                    VStack(spacing: 20) {
                        // Master Toggle & DSP Status Card
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("5-Band Equalizer")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(player.isUsingEQEngine ? "AVAudioUnitEQ DSP Active" : "Applies automatically once stream buffers")
                                    .font(.caption)
                                    .foregroundStyle(player.isUsingEQEngine ? .green : .white.opacity(0.65))
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { player.equalizerSettings.isEnabled },
                                set: { enabled in
                                    Haptics.selection()
                                    player.equalizerSettings.isEnabled = enabled
                                }
                            ))
                            .labelsHidden()
                            .tint(JHColors.accent)
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)

                        // Preset Chips
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Presets")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.8))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(EQPreset.allCases) { preset in
                                        let isSelected = player.equalizerSettings.preset == preset
                                        Button {
                                            Haptics.selection()
                                            player.applyPreset(preset)
                                        } label: {
                                            Text(preset.rawValue)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(isSelected ? .black : .white)
                                                .padding(.horizontal, 14)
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

                        // 5-Band Frequency Faders
                        VStack(spacing: 16) {
                            HStack(spacing: 8) {
                                ForEach(0..<5, id: \.self) { index in
                                    let gain = player.equalizerSettings.bandGains[index]
                                    VStack(spacing: 10) {
                                        Text(String(format: "%+.0f dB", gain))
                                            .font(.caption2.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(JHColors.accentSecondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)

                                        VerticalEQSlider(
                                            value: Binding(
                                                get: { Double(player.equalizerSettings.bandGains[index]) },
                                                set: { player.setBandGain(index: index, gain: Float($0)) }
                                            ),
                                            range: -12...12,
                                            isEnabled: player.equalizerSettings.isEnabled
                                        )
                                        .frame(height: 180)

                                        Text(EqualizerSettings.bandLabels[index])
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.white.opacity(0.8))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }

                            Divider().background(Color.white.opacity(0.15))

                            // Bass Boost Low-Shelf Slider
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Label("Bass Boost (80Hz Low-Shelf)", systemImage: "speaker.wave.3.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Text(String(format: "+%.1f dB", player.equalizerSettings.bassBoost))
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(JHColors.accentWarm)
                                }

                                Slider(
                                    value: Binding(
                                        get: { Double(player.equalizerSettings.bassBoost) },
                                        set: {
                                            player.equalizerSettings.bassBoost = Float($0)
                                            player.equalizerSettings.preset = .custom
                                        }
                                    ),
                                    in: 0...12,
                                    step: 0.5
                                )
                                .tint(JHColors.accentWarm)
                                .disabled(!player.equalizerSettings.isEnabled)
                            }
                        }
                        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 18)
                        .opacity(player.equalizerSettings.isEnabled ? 1.0 : 0.55)

                        // Audio Quality Setting
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Streaming Audio Quality")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)

                            Picker("Audio Quality", selection: Binding(
                                get: { player.audioQuality },
                                set: { player.audioQuality = $0 }
                            )) {
                                ForEach(AudioQuality.allCases) { quality in
                                    Text(quality.rawValue).tag(quality)
                                }
                            }
                            .pickerStyle(.segmented)

                            Text(player.audioQuality.description)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)

                        Button(role: .destructive) {
                            Haptics.light()
                            player.resetEqualizer()
                        } label: {
                            Text("Reset Equalizer to Flat")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Equalizer & Audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Native vertical touch-draggable fader for 5-band Equalizer controls.
private struct VerticalEQSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let isEnabled: Bool

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 1)
            let span = range.upperBound - range.lowerBound
            let normalized = (value - range.lowerBound) / span
            let yPos = height * (1.0 - normalized)

            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 6)

                // Zero-line tick
                Rectangle()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 16, height: 1)
                    .position(x: geo.size.width / 2, y: height / 2)

                // Active fill bar from center
                let midY = height / 2
                let barHeight = abs(midY - yPos)
                let barTop = min(midY, yPos)
                Capsule()
                    .fill(JHColors.accentGradient)
                    .frame(width: 6, height: barHeight)
                    .position(x: geo.size.width / 2, y: barTop + barHeight / 2)

                Circle()
                    .fill(.white)
                    .frame(width: 22, height: 22)
                    .shadow(color: JHColors.accent.opacity(0.5), radius: 6)
                    .position(x: geo.size.width / 2, y: min(max(11, yPos), height - 11))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isEnabled else { return }
                        let clampedY = min(max(0, gesture.location.y), height)
                        let pct = 1.0 - (clampedY / height)
                        let newValue = range.lowerBound + (pct * span)
                        value = (newValue * 2).rounded() / 2 // 0.5 dB steps
                    }
            )
        }
    }
}
