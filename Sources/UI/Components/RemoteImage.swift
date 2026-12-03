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

/// Persistent on-disk cache of the DECODED, display-sized thumbnails. The raw
/// URLCache only stores the original (large) bytes, which must be re-decoded every
/// time — the slow part. Storing the small downsampled thumbnail means a cover seen
/// once reloads near-instantly on every later view and survives app restarts.
/// Lives in Caches/ (purgeable by iOS under storage pressure).
enum ThumbnailDiskCache {
    private static let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let d = base.appendingPathComponent("img_thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func file(_ key: String) -> URL {
        var h: UInt64 = 5381                     // djb2 — stable across launches
        for b in key.utf8 { h = (h &* 33) &+ UInt64(b) }
        return dir.appendingPathComponent("t\(h).jpg")
    }

    static func load(_ key: String) -> UIImage? {
        guard let data = try? Data(contentsOf: file(key)), let img = UIImage(data: data) else { return nil }
        // Decode now (on this background thread) so the image draws with no
        // main-thread hitch when the cell appears — keeps scrolling smooth.
        return img.preparingForDisplay() ?? img
    }

    static func save(_ key: String, _ image: UIImage) {
        // JPEG keeps thumbnails tiny; covers/logos are shown on a near-black UI so
        // the lack of alpha is invisible.
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        try? data.write(to: file(key), options: .atomic)
    }

    /// Wipe all cached thumbnails (used by Settings → Clear cache).
    static func clear() {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        ImageMemoryCache.shared.cache.removeAllObjects()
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
            let img = await RemoteImageModel.thumbnail(key: s, url: url, targetPixels: targetPixels)
            guard let self, self.loadingKey == s else { return }   // ignore if reused for another url
            if let img { ImageMemoryCache.shared.cache.setObject(img, forKey: s as NSString, cost: img.estimatedCost) }
            self.image = img
        }
    }

    /// Warm the cache for covers that are about to scroll into view, so they're
    /// already decoded by the time the cell appears — scrolling then feels instant.
    /// Skips anything already in memory; runs at low priority.
    nonisolated static func prefetch(urls: [String], targetPixels: CGFloat) {
        for s in urls {
            guard let url = URL(string: s) else { continue }
            if ImageMemoryCache.shared.cache.object(forKey: s as NSString) != nil { continue }
            Task.detached(priority: .utility) {
                guard let img = await thumbnail(key: s, url: url, targetPixels: targetPixels) else { return }
                ImageMemoryCache.shared.cache.setObject(img, forKey: s as NSString, cost: img.estimatedCost)
            }
        }
    }

    /// Returns a display-sized cover, preferring the PERSISTENT on-disk thumbnail
    /// (a tiny, already-decoded file) so a cover seen once loads near-instantly ever
    /// after — even across app restarts — instead of re-downloading and re-decoding
    /// the full-size original every time. Only the first sight of a cover hits the
    /// network; after that it comes straight off disk.
    nonisolated static func thumbnail(key: String, url: URL, targetPixels: CGFloat) async -> UIImage? {
        let diskKey = "\(key)|\(Int(targetPixels))"
        if let cached = ThumbnailDiskCache.load(diskKey) { return cached }
        var req = URLRequest(url: url)
        req.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await imageSession.data(for: req) else { return nil }
        guard let img = downsample(data, maxDim: targetPixels) ?? UIImage(data: data) else { return nil }
        ThumbnailDiskCache.save(diskKey, img)   // persist the small decoded thumbnail
        return img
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
