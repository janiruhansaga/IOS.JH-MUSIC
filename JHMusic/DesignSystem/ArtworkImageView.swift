import SwiftUI
import UIKit

final class ArtworkMemoryCache: @unchecked Sendable {
    static let shared = ArtworkMemoryCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 180
        cache.totalCostLimit = 60 * 1024 * 1024
    }

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

struct ArtworkImageView: View {
    let url: URL?
    var trackId: String? = nil
    var cornerRadius: CGFloat = 12
    var contentMode: ContentMode = .fill

    @State private var loadedImage: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image = loadedImage {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity.animation(.easeIn(duration: 0.2)))
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                JHColors.accent.opacity(0.45),
                                JHColors.standardElevated
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: cacheKey) {
                await loadImage()
            }
    }

    private var cacheKey: String {
        url?.absoluteString ?? trackId ?? "empty"
    }

    private func loadImage() async {
        // 1. In-memory cache
        if let cached = ArtworkMemoryCache.shared.image(for: cacheKey) {
            loadedImage = cached
            return
        }

        // 2. Offline / Local artwork on disk
        if let trackId {
            let offlinePath = FilePaths.offlineArtworkDirectory.appendingPathComponent("\(trackId).jpg")
            if let data = try? Data(contentsOf: offlinePath), let img = UIImage(data: data) {
                ArtworkMemoryCache.shared.store(img, for: cacheKey)
                loadedImage = img
                return
            }
        }

        // 3. Remote URL fetch
        guard let url else {
            loadedImage = nil
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let img = UIImage(data: data) {
                ArtworkMemoryCache.shared.store(img, for: cacheKey)
                loadedImage = img
            }
        } catch {
            // Keep placeholder silently on offline/failed artwork fetch
        }
    }
}
