import SwiftUI
import UIKit

enum QuoteCardStyle: String, CaseIterable, Identifiable {
    case albumGlow = "Album Glow"
    case liquidGlass = "Liquid Glass"
    case midnightMinimal = "Midnight"
    case crimsonNeon = "Crimson Neon"
    case emeraldWave = "Emerald"

    var id: String { rawValue }
}

struct LyricsQuoteCardSheet: View {
    let track: Track
    let availableLines: [String]

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndices: Set<Int> = [0, 1]
    @State private var selectedStyle: QuoteCardStyle = .albumGlow
    @State private var renderedImage: UIImage?

    private let player = AudioPlayerEngine.shared

    private var chosenLines: [String] {
        selectedIndices.sorted().compactMap { idx in
            idx < availableLines.count ? availableLines[idx] : nil
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        quoteCardPreview
                            .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
                            .padding(.horizontal, 16)

                        // Card Style Selector
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(QuoteCardStyle.allCases) { style in
                                    let isSel = selectedStyle == style
                                    Button {
                                        Haptics.selection()
                                        selectedStyle = style
                                        renderImage()
                                    } label: {
                                        Text(style.rawValue)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(isSel ? .black : .white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(
                                                isSel ? AnyShapeStyle(JHColors.accentGradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }

                        // Share Button
                        if let img = renderedImage {
                            ShareLink(
                                item: Image(uiImage: img),
                                preview: SharePreview("\(track.title) — Lyrics Quote", image: Image(uiImage: img))
                            ) {
                                Label("Share Lyrics Quote Card", systemImage: "square.and.arrow.up")
                                    .font(.headline)
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 50)
                                    .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .padding(.horizontal, 16)
                        }

                        // Line Selection List (pick up to 6 lines)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Select Lyric Lines (up to 6)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)

                            ForEach(Array(availableLines.enumerated()), id: \.offset) { idx, line in
                                let isChosen = selectedIndices.contains(idx)
                                Button {
                                    Haptics.selection()
                                    if isChosen {
                                        if selectedIndices.count > 1 {
                                            selectedIndices.remove(idx)
                                        }
                                    } else if selectedIndices.count < 6 {
                                        selectedIndices.insert(idx)
                                    }
                                    renderImage()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isChosen ? JHColors.accentSecondary : .white.opacity(0.4))
                                        Text(line)
                                            .font(.subheadline)
                                            .foregroundStyle(isChosen ? .white : .white.opacity(0.68))
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                    }
                                    .padding(10)
                                    .background(
                                        isChosen ? JHColors.accent.opacity(0.22) : Color.white.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.vertical, 14)
                }
            }
            .navigationTitle("Lyrics Quote Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if availableLines.count == 1 {
                    selectedIndices = [0]
                }
                renderImage()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var quoteCardPreview: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ArtworkImageView(url: track.highResArtworkURL ?? track.artworkURL, trackId: track.id, cornerRadius: 12)
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(chosenLines, id: \.self) { line in
                    Text(line)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 6)

            HStack {
                Image(systemName: "waveform.circle.fill")
                    .foregroundStyle(.white.opacity(0.8))
                Text("JH Music")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
            }
        }
        .padding(22)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 1.1)
        )
    }

    private var cardBackground: LinearGradient {
        switch selectedStyle {
        case .albumGlow:
            return LinearGradient(
                colors: [player.albumColors.primary, player.albumColors.secondary, Color.black.opacity(0.85)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .liquidGlass:
            return LinearGradient(
                colors: [JHColors.accent.opacity(0.72), JHColors.accentSecondary.opacity(0.5), Color(red: 0.08, green: 0.09, blue: 0.16)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .midnightMinimal:
            return LinearGradient(
                colors: [Color(red: 0.09, green: 0.10, blue: 0.14), Color(red: 0.04, green: 0.04, blue: 0.07)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .crimsonNeon:
            return LinearGradient(
                colors: [Color(red: 0.78, green: 0.12, blue: 0.30), Color(red: 0.22, green: 0.04, blue: 0.18)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .emeraldWave:
            return LinearGradient(
                colors: [Color(red: 0.06, green: 0.56, blue: 0.42), Color(red: 0.05, green: 0.16, blue: 0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @MainActor
    private func renderImage() {
        let renderer = ImageRenderer(
            content: quoteCardPreview
                .frame(width: 360)
                .padding(18)
                .background(JHColors.baseBackground)
        )
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}
