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

/// Image-only URLSession. IPTV poster servers are often slow and flaky, so keep the
/// per-host connection count modest and the timeouts short — a stuck request frees
/// its slot quickly instead of blocking the whole queue.
private let imageSession: URLSession = {
    let cfg = URLSessionConfiguration.default
    cfg.httpMaximumConnectionsPerHost = 6
    cfg.requestCachePolicy = .returnCacheDataElseLoad
    cfg.urlCache = URLCache.shared
    cfg.timeoutIntervalForRequest = 18
    cfg.timeoutIntervalForResource = 25
    return URLSession(configuration: cfg)
}()

/// Global throttle so at most N cover downloads run at once. Without this, a big
/// category fires hundreds of parallel requests at a slow provider and almost all of
/// them stall out (blank posters). Capping concurrency lets the VISIBLE cells —
/// whose requests are made as they appear — actually get served, in waves.
actor ImageGate {
    static let shared = ImageGate()
    private let maxConcurrent = 6
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if active < maxConcurrent { active += 1; return }
        await withCheckedContinuation { waiters.append($0) }   // slot is handed over on release
    }
    func release() {
        if !waiters.isEmpty { waiters.removeFirst().resume() }  // pass the slot to a waiter
        else { active -= 1 }
    }
}

@MainActor
final class RemoteImageModel: ObservableObject {
    @Published var image: UIImage?
    private var loadingKey: String?

    /// Driven by `.task(id: url)`, so SwiftUI automatically CANCELS this the moment
    /// the cell scrolls off (or its url changes). Cancelling a scrolled-past download
    /// frees its connection slot immediately, so the covers actually on screen get
    /// served instead of waiting behind hundreds of off-screen requests.
    func load(_ urlString: String?, maxPixel: CGFloat) async {
        guard let s = urlString?.nonBlank, let url = URL(string: s) else { image = nil; return }

        if let cached = ImageMemoryCache.shared.cache.object(forKey: s as NSString) {
            image = cached
            return
        }
        image = nil   // show the placeholder while this (possibly reused) cell loads
        let targetPixels = maxPixel * UIScreen.main.scale   // main actor — safe here
        let img = await RemoteImageModel.thumbnail(key: s, url: url, targetPixels: targetPixels)
        if Task.isCancelled { return }                       // cell scrolled away — drop it
        if let img { ImageMemoryCache.shared.cache.setObject(img, forKey: s as NSString, cost: img.estimatedCost) }
        image = img
    }

    /// Returns a display-sized cover, preferring the PERSISTENT on-disk thumbnail
    /// (a tiny, already-decoded file) so a cover seen once loads near-instantly ever
    /// after — even across app restarts. Only the first sight of a cover hits the
    /// network, through the shared ImageGate so no more than a handful download at
    /// once. One quick retry covers a flaky first attempt.
    nonisolated static func thumbnail(key: String, url: URL, targetPixels: CGFloat) async -> UIImage? {
        let diskKey = "\(key)|\(Int(targetPixels))"
        if let cached = ThumbnailDiskCache.load(diskKey) { return cached }

        await ImageGate.shared.acquire()
        defer { Task { await ImageGate.shared.release() } }

        var req = URLRequest(url: url)
        req.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        for attempt in 0..<2 {
            if Task.isCancelled { return nil }
            do {
                let (data, resp) = try await imageSession.data(for: req)
                if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    return nil   // a real HTTP error won't fix itself on retry
                }
                if let img = downsample(data, maxDim: targetPixels) ?? UIImage(data: data) {
                    ThumbnailDiskCache.save(diskKey, img)
                    return img
                }
                return nil
            } catch is CancellationError {
                return nil
            } catch {
                if attempt == 0 { try? await Task.sleep(nanoseconds: 400_000_000) }   // brief backoff, then one retry
            }
        }
        return nil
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
        // .task(id:) runs when the cell appears and is CANCELLED automatically when
        // it scrolls off or the url changes — the key to keeping on-screen covers
        // from being starved by off-screen ones.
        .task(id: url) { await model.load(url, maxPixel: maxPixel) }
    }
}

extension RemoteImage where Placeholder == Color {
    init(url: String?, contentMode: ContentMode = .fill, maxPixel: CGFloat = 500) {
        self.init(url: url, contentMode: contentMode, maxPixel: maxPixel, placeholder: { Color.darkSurface2 })
    }
}
