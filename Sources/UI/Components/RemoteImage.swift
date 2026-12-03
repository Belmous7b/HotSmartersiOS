import SwiftUI
import ImageIO
import UIKit

/// Shared decoded-image cache. AsyncImage keeps no persistent memory cache, so it
/// re-downloads + re-decodes posters on every scroll. This keeps decoded, already
/// down-sampled images in memory (plus the on-disk URLCache) so covers that were
/// seen once snap back instantly.
final class ImageMemoryCache {
    static let shared = ImageMemoryCache()
    let cache = NSCache<NSString, UIImage>()
    private init() {
        // Covers are decoded at display size (small), so a high count fits easily
        // within the byte budget and keeps already-seen covers resident — scrolling
        // back up is then instant instead of re-downloading/re-decoding.
        cache.countLimit = 2000
        cache.totalCostLimit = 192 * 1024 * 1024   // ~192 MB of decoded pixels
    }
}

/// Image-only URLSession: more parallel connections (load many covers at once) and
/// cache-first so already-fetched covers come back instantly.
private let imageSession: URLSession = {
    let cfg = URLSessionConfiguration.default
    cfg.httpMaximumConnectionsPerHost = 12
    cfg.requestCachePolicy = .returnCacheDataElseLoad
    cfg.urlCache = URLCache.shared
    return URLSession(configuration: cfg)
}()

@MainActor
final class RemoteImageModel: ObservableObject {
    @Published var image: UIImage?
    private var loadingKey: String?

    func load(_ urlString: String?, maxPixel: CGFloat) {
        guard let s = urlString?.nonBlank, let url = URL(string: s) else { image = nil; loadingKey = nil; return }
        if loadingKey == s && image != nil { return }
        loadingKey = s

        if let cached = ImageMemoryCache.shared.cache.object(forKey: s as NSString) {
            image = cached
            return
        }
        let targetPixels = maxPixel * UIScreen.main.scale   // main actor — safe here
        Task { [weak self] in
            let img = await RemoteImageModel.fetch(url: url, targetPixels: targetPixels)
            guard let self, self.loadingKey == s else { return }   // ignore if reused for another url
            if let img { ImageMemoryCache.shared.cache.setObject(img, forKey: s as NSString, cost: img.estimatedCost) }
            self.image = img
        }
    }

    /// Warm the cache for covers that are about to scroll into view, so they're
    /// already downloaded + decoded by the time the cell appears — scrolling then
    /// feels instant. Skips anything already cached; runs at low priority.
    nonisolated static func prefetch(urls: [String], targetPixels: CGFloat) {
        for s in urls {
            guard let url = URL(string: s) else { continue }
            if ImageMemoryCache.shared.cache.object(forKey: s as NSString) != nil { continue }
            Task.detached(priority: .utility) {
                guard let img = await fetch(url: url, targetPixels: targetPixels) else { return }
                ImageMemoryCache.shared.cache.setObject(img, forKey: s as NSString, cost: img.estimatedCost)
            }
        }
    }

    nonisolated static func fetch(url: URL, targetPixels: CGFloat) async -> UIImage? {
        var req = URLRequest(url: url)
        req.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await imageSession.data(for: req) else { return nil }
        return downsample(data, maxDim: targetPixels) ?? UIImage(data: data)
    }

    nonisolated static func downsample(_ data: Data, maxDim: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let maxDim = max(maxDim, 64)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDim
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private extension UIImage {
    var estimatedCost: Int { Int(size.width * size.height * scale * scale * 4) }
}

/// Thin wrapper with the same API as before (poster/thumbnail with placeholder),
/// now backed by the fast cached loader instead of AsyncImage.
struct RemoteImage<Placeholder: View>: View {
    let url: String?
    var contentMode: ContentMode = .fill
    var maxPixel: CGFloat = 500
    let placeholder: () -> Placeholder

    @StateObject private var model = RemoteImageModel()

    init(url: String?, contentMode: ContentMode = .fill, maxPixel: CGFloat = 500,
         @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.contentMode = contentMode
        self.maxPixel = maxPixel
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let img = model.image {
                Image(uiImage: img).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .onAppear { model.load(url, maxPixel: maxPixel) }
        .onChange(of: url) { model.load($0, maxPixel: maxPixel) }
    }
}

extension RemoteImage where Placeholder == Color {
    init(url: String?, contentMode: ContentMode = .fill, maxPixel: CGFloat = 500) {
        self.init(url: url, contentMode: contentMode, maxPixel: maxPixel, placeholder: { Color.darkSurface2 })
    }
}
