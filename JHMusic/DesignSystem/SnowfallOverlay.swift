import SwiftUI

struct SnowflakeParticle {
    let seedX: Double
    let seedY: Double
    let speed: Double
    let radius: Double
    let driftFreq: Double
    let driftAmp: Double
    let opacity: Double
}

/// Live animated Snowfall Overlay supporting On App Open, Always On, and Periodic modes with custom size & interval.
struct SnowfallOverlay: View {
    private let appState = AppState.shared

    @State private var isBurstActive: Bool = true
    @State private var periodicTask: Task<Void, Never>?

    private let particles: [SnowflakeParticle] = (0..<58).map { i in
        let s = Double(i + 1)
        return SnowflakeParticle(
            seedX: ((s * 73.13).truncatingRemainder(dividingBy: 100.0)) / 100.0,
            seedY: ((s * 41.77).truncatingRemainder(dividingBy: 100.0)) / 100.0,
            speed: 22.0 + ((s * 19.3).truncatingRemainder(dividingBy: 34.0)),
            radius: 1.8 + ((s * 7.9).truncatingRemainder(dividingBy: 3.4)),
            driftFreq: 0.45 + ((s * 1.37).truncatingRemainder(dividingBy: 0.9)),
            driftAmp: 12.0 + ((s * 9.1).truncatingRemainder(dividingBy: 20.0)),
            opacity: 0.35 + ((s * 13.7).truncatingRemainder(dividingBy: 0.55))
        )
    }

    private var shouldRenderSnow: Bool {
        let cfg = appState.snowfallSettings
        guard cfg.isEnabled else { return false }
        switch cfg.mode {
        case .alwaysOn:
            return true
        case .onAppOpen, .periodic:
            return isBurstActive
        }
    }

    var body: some View {
        Group {
            if shouldRenderSnow {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    let scale = appState.snowfallSettings.snowflakeScale

                    Canvas { context, size in
                        guard size.width > 0 && size.height > 0 else { return }
                        for p in particles {
                            let rawY = (p.seedY * size.height) + (time * p.speed)
                            let y = rawY.truncatingRemainder(dividingBy: size.height + 24) - 12
                            let baseX = p.seedX * size.width
                            let x = baseX + sin(time * p.driftFreq + p.seedX * 12.0) * p.driftAmp
                            let r = p.radius * scale

                            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                            context.fill(
                                Path(ellipseIn: rect),
                                with: .color(.white.opacity(p.opacity))
                            )
                        }
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity.animation(.easeInOut(duration: 0.8)))
            }
        }
        .onAppear {
            configureSnowSchedule()
        }
        .onChange(of: appState.snowfallSettings) { _, _ in
            configureSnowSchedule()
        }
        .onDisappear {
            periodicTask?.cancel()
        }
    }

    private func configureSnowSchedule() {
        periodicTask?.cancel()
        let cfg = appState.snowfallSettings
        guard cfg.isEnabled else {
            isBurstActive = false
            return
        }

        switch cfg.mode {
        case .alwaysOn:
            isBurstActive = true

        case .onAppOpen:
            isBurstActive = true
            periodicTask = Task {
                try? await Task.sleep(nanoseconds: 14_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    withAnimation(.easeOut(duration: 1.0)) {
                        isBurstActive = false
                    }
                }
            }

        case .periodic:
            let intervalSecs = max(10, min(600, cfg.periodicIntervalSeconds))
            isBurstActive = true
            periodicTask = Task {
                while !Task.isCancelled {
                    // Snow for 12 seconds
                    try? await Task.sleep(nanoseconds: 12_000_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        withAnimation(.easeOut(duration: 0.8)) {
                            isBurstActive = false
                        }
                    }
                    // Wait configured interval
                    try? await Task.sleep(nanoseconds: UInt64(intervalSecs * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        withAnimation(.easeIn(duration: 0.8)) {
                            isBurstActive = true
                        }
                    }
                }
            }
        }
    }
}

/// Optional festive Santa Sleigh launch intro overlay that glides smoothly across the screen on app open.
struct SantaSleighIntroOverlay: View {
    @Binding var isPresented: Bool
    @State private var xProgress: CGFloat = -0.35
    @State private var bobbing = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()

                HStack(spacing: 8) {
                    Text("✨❄️")
                        .font(.title2)
                    Text("🛷🎅")
                        .font(.system(size: 46))
                    Text("🦌🦌")
                        .font(.system(size: 36))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .white.opacity(0.3), radius: 14)
                .offset(
                    x: (xProgress - 0.5) * (geo.size.width + 260),
                    y: bobbing ? -14 : 14
                )
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                bobbing = true
            }
            withAnimation(.easeInOut(duration: 2.6)) {
                xProgress = 1.35
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.75) {
                withAnimation(.easeOut(duration: 0.35)) {
                    isPresented = false
                }
            }
        }
    }
}
