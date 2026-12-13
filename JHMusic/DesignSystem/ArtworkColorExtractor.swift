import SwiftUI
import UIKit

struct ExtractedAlbumColors: Equatable, Sendable {
    let primary: Color
    let secondary: Color
    let accent: Color

    static let fallback = ExtractedAlbumColors(
        primary: Color(red: 0.28, green: 0.18, blue: 0.56),
        secondary: Color(red: 0.08, green: 0.20, blue: 0.36),
        accent: Color(red: 0.52, green: 0.43, blue: 0.96)
    )
}

enum ArtworkColorExtractor {
    /// Extracts multi-color dominant tones (top, middle, bottom regions) from an album cover UIImage.
    static func extractColors(from image: UIImage) -> ExtractedAlbumColors {
        guard let cgImage = image.cgImage else { return .fallback }
        let width = 18
        let height = 18
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func averageRegion(yRange: Range<Int>, boostSaturation: Bool) -> Color {
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var count: Double = 0
            for y in yRange {
                for x in 0..<width {
                    let idx = (y * width + x) * 4
                    let r = Double(pixels[idx]) / 255.0
                    let g = Double(pixels[idx + 1]) / 255.0
                    let b = Double(pixels[idx + 2]) / 255.0
                    let lum = 0.299 * r + 0.587 * g + 0.114 * b
                    if lum > 0.06 && lum < 0.92 {
                        rSum += r
                        gSum += g
                        bSum += b
                        count += 1
                    }
                }
            }
            guard count > 0 else { return Color(red: 0.22, green: 0.18, blue: 0.42) }
            let uiColor = UIColor(
                red: CGFloat(rSum / count),
                green: CGFloat(gSum / count),
                blue: CGFloat(bSum / count),
                alpha: 1.0
            )
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            uiColor.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let finalS = boostSaturation ? min(1.0, max(0.45, s * 1.35)) : min(0.9, max(0.32, s * 1.15))
            let finalB = boostSaturation ? min(0.85, max(0.38, b * 1.1)) : min(0.55, max(0.22, b * 0.85))
            return Color(UIColor(hue: h, saturation: finalS, brightness: finalB, alpha: 1.0))
        }

        let top = averageRegion(yRange: 0..<6, boostSaturation: true)
        let mid = averageRegion(yRange: 6..<12, boostSaturation: false)
        let bot = averageRegion(yRange: 12..<18, boostSaturation: true)
        return ExtractedAlbumColors(primary: top, secondary: mid, accent: bot)
    }
}
