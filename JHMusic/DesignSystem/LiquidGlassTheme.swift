import SwiftUI

enum JHColors {
    static let accent = Color(red: 0.52, green: 0.43, blue: 0.96)       // Vibrant Violet Indigo
    static let accentSecondary = Color(red: 0.22, green: 0.78, blue: 0.96) // Luminous Cyan
    static let accentWarm = Color(red: 0.98, green: 0.36, blue: 0.56)   // Coral Rose
    static let baseBackground = Color(red: 0.047, green: 0.055, blue: 0.086)
    static let standardCard = Color(red: 0.105, green: 0.115, blue: 0.145)
    static let standardElevated = Color(red: 0.14, green: 0.15, blue: 0.185)

    static let accentGradient = LinearGradient(
        colors: [accent, accentSecondary],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let warmGradient = LinearGradient(
        colors: [accentWarm, accent],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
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
        style: UIThemeStyle = AppState.shared.uiThemeStyle,
        padding: CGFloat? = nil
    ) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, style: style, padding: padding))
    }
}

/// Dynamic blurred artwork backdrop that adapts smoothly to the currently playing track in Liquid Glass mode.
struct DynamicArtworkBackdrop: View {
    let artworkURL: URL?
    let trackId: String?
    var style: UIThemeStyle
    var intensity: Double = 0.52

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
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 75, opaque: false)
                    .saturation(1.45)
                    .opacity(intensity)
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.9), value: trackId)
                } else {
                    // Ambient Liquid Glass Aurora when idle
                    ZStack {
                        Circle()
                            .fill(JHColors.accent.opacity(0.26))
                            .frame(width: 340, height: 340)
                            .blur(radius: 100)
                            .offset(x: -110, y: -220)

                        Circle()
                            .fill(JHColors.accentSecondary.opacity(0.18))
                            .frame(width: 320, height: 320)
                            .blur(radius: 100)
                            .offset(x: 130, y: 180)
                    }
                    .ignoresSafeArea()
                }

                // Readability dark gradient scrim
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
