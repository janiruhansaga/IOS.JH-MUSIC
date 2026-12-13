import SwiftUI

enum JHColors {
    @MainActor
    static var accent: Color { AppState.shared.colorPalette.primaryColor }

    @MainActor
    static var accentSecondary: Color { AppState.shared.colorPalette.secondaryColor }

    @MainActor
    static var accentWarm: Color { AppState.shared.colorPalette.warmColor }

    static let baseBackground = Color(red: 0.047, green: 0.055, blue: 0.086)
    static let standardCard = Color(red: 0.105, green: 0.115, blue: 0.145)
    static let standardElevated = Color(red: 0.14, green: 0.15, blue: 0.185)

    @MainActor
    static var accentGradient: LinearGradient {
        AppState.shared.colorPalette.gradient
    }

    @MainActor
    static var warmGradient: LinearGradient {
        LinearGradient(
            colors: [accentWarm, accent],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var style: UIThemeStyle
    var padding: CGFloat? = nil

    func body(content: Content) -> some View {
        let padded = Group {
            if let padding {
                content.padding(padding)
            } else {
                content
            }
        }

        if style == .liquidGlass {
            padded
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.11),
                                        Color.white.opacity(0.03),
                                        Color.black.opacity(0.12)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.38),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.22)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                )
                .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 8)
        } else {
            padded
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(JHColors.standardCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        }
    }
}

extension View {
    @MainActor
    func jhSurface(
        cornerRadius: CGFloat = 20,
        style: UIThemeStyle = .liquidGlass,
        padding: CGFloat? = nil
    ) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, style: style, padding: padding))
    }
}

/// Tracks vertical scroll offset inside ScrollViews to power the iOS 26 Collapsible Bottom Dock.
struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ScrollDockCollapseObserver: View {
    let coordinateSpaceName: String
    @State private var lastY: CGFloat? = nil

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .preference(
                    key: ScrollOffsetPreferenceKey.self,
                    value: geo.frame(in: .named(coordinateSpaceName)).minY
                )
        }
        .frame(height: 0)
        .onPreferenceChange(ScrollOffsetPreferenceKey.self) { newY in
            if let prev = lastY {
                let delta = newY - prev
                if newY >= -10 {
                    AppState.shared.expandDock()
                } else if abs(delta) > 4 {
                    AppState.shared.handleScrollDelta(delta)
                }
            }
            lastY = newY
        }
    }
}

/// Dynamic blurred artwork backdrop that adapts smoothly to the currently playing track & palette.
struct DynamicArtworkBackdrop: View {
    let artworkURL: URL?
    let trackId: String?
    var style: UIThemeStyle
    var intensity: Double = 0.52

    private let appState = AppState.shared

    var body: some View {
        ZStack {
            JHColors.baseBackground
                .ignoresSafeArea()

            if style == .liquidGlass {
                if artworkURL != nil || trackId != nil {
                    ArtworkImageView(
                        url: artworkURL,
                        trackId: trackId,
                        cornerRadius: 0
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .blur(radius: 75, opaque: false)
                    .saturation(1.45)
                    .opacity(intensity)
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.9), value: trackId)
                } else {
                    ZStack {
                        Circle()
                            .fill(appState.colorPalette.primaryColor.opacity(0.28))
                            .frame(width: 340, height: 340)
                            .blur(radius: 100)
                            .offset(x: -110, y: -220)

                        Circle()
                            .fill(appState.colorPalette.secondaryColor.opacity(0.20))
                            .frame(width: 320, height: 320)
                            .blur(radius: 100)
                            .offset(x: 130, y: 180)
                    }
                    .ignoresSafeArea()
                }

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.45),
                        Color.black.opacity(0.72),
                        JHColors.baseBackground.opacity(0.95)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
    }
}

struct ShimmerPlaceholder: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.07))
            .overlay(
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.12), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.65)
                    .offset(x: phase * geo.size.width)
                }
                .clipped()
            )
            .onAppear {
                withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                    phase = 1.5
                }
            }
    }
}
