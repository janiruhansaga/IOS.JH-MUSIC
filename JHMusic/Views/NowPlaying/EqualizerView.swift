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

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        // 1. Multi-Band EQ Master Card
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("5-Band Equalizer & Bass Boost")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(player.isUsingEQEngine ? "AVAudioEngine Pro DSP Active" : "Activates automatically once stream buffers")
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

                        // 5-Band Frequency Faders + Bass Boost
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
                                        .frame(height: 170)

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
                        .jhSurface(cornerRadius: 22, style: appState.uiThemeStyle, padding: 16)
                        .opacity(player.equalizerSettings.isEnabled ? 1.0 : 0.55)

                        // 2. Slowed + Reverb Studio DSP
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: Binding(
                                get: { player.equalizerSettings.slowedReverbEnabled },
                                set: {
                                    Haptics.selection()
                                    player.equalizerSettings.slowedReverbEnabled = $0
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label("Slowed + Reverb", systemImage: "moon.stars.fill")
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                    Text("Analog tape slowdown with atmospheric hall reverb")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                            }
                            .tint(JHColors.accent)

                            if player.equalizerSettings.slowedReverbEnabled {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("Tape Speed & Pitch")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white.opacity(0.85))
                                        Spacer()
                                        Text(String(format: "%.2fx", player.equalizerSettings.slowedRate))
                                            .font(.caption.monospacedDigit().weight(.bold))
                                            .foregroundStyle(JHColors.accentSecondary)
                                    }
                                    Slider(
                                        value: Binding(
                                            get: { Double(player.equalizerSettings.slowedRate) },
                                            set: { player.equalizerSettings.slowedRate = Float($0) }
                                        ),
                                        in: 0.72...0.96,
                                        step: 0.01
                                    )
                                    .tint(JHColors.accentSecondary)

                                    HStack {
                                        Text("Hall Reverb Wet Mix")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white.opacity(0.85))
                                        Spacer()
                                        Text("\(Int(player.equalizerSettings.reverbWetMix))%")
                                            .font(.caption.monospacedDigit().weight(.bold))
                                            .foregroundStyle(JHColors.accentSecondary)
                                    }
                                    Slider(
                                        value: Binding(
                                            get: { Double(player.equalizerSettings.reverbWetMix) },
                                            set: { player.equalizerSettings.reverbWetMix = Float($0) }
                                        ),
                                        in: 0...100,
                                        step: 1
                                    )
                                    .tint(JHColors.accent)
                                }
                            }
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)

                        // 3. 8D Spatial Audio Orbit DSP
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: Binding(
                                get: { player.equalizerSettings.spatial8DEnabled },
                                set: {
                                    Haptics.selection()
                                    player.equalizerSettings.spatial8DEnabled = $0
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label("8D Spatial Audio", systemImage: "headphones")
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                    Text("360° stereo orbit panning + head-shadow effect (best on headphones)")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                            }
                            .tint(JHColors.accent)

                            if player.equalizerSettings.spatial8DEnabled {
                                HStack {
                                    Text("Orbit Rotation Speed")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.85))
                                    Spacer()
                                    Text(String(format: "%.2f Hz", player.equalizerSettings.spatial8DSpeedHz))
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(JHColors.accentSecondary)
                                }
                                Slider(
                                    value: Binding(
                                        get: { player.equalizerSettings.spatial8DSpeedHz },
                                        set: { player.equalizerSettings.spatial8DSpeedHz = $0 }
                                    ),
                                    in: 0.08...0.36,
                                    step: 0.01
                                )
                                .tint(JHColors.accentSecondary)
                            }
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)

                        // 4. Crossfade, Gapless & Audio Quality
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Label("DJ Crossfade", systemImage: "waveform.path")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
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

                            Toggle("Gapless Playback", isOn: Binding(
                                get: { player.gaplessEnabled },
                                set: { player.gaplessEnabled = $0 }
                            ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .tint(JHColors.accent)

                            Divider().background(Color.white.opacity(0.12))

                            Text("Streaming Audio Quality")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Picker("Audio Quality", selection: Binding(
                                get: { player.audioQuality },
                                set: { player.audioQuality = $0 }
                            )) {
                                ForEach([AudioQuality.low, .normal, .high]) { quality in
                                    Text(quality.rawValue).tag(quality)
                                }
                            }
                            .pickerStyle(.segmented)
                            Text(player.audioQuality.description)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)

                        Button(role: .destructive) {
                            Haptics.light()
                            player.resetEqualizer()
                        } label: {
                            Text("Reset All Audio Effects")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .jhSurface(cornerRadius: 16, style: appState.uiThemeStyle)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Pro Audio DSP & EQ")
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

                Rectangle()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 16, height: 1)
                    .position(x: geo.size.width / 2, y: height / 2)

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
                        value = (newValue * 2).rounded() / 2
                    }
            )
        }
    }
}
