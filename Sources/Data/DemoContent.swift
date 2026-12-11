import Foundation

/// Built-in demo data shown when the user has no real playlist, and as a safe
/// fallback for an empty line. Everything here is **bundled inside the app**:
///
///  - The video is three small, royalty-free animated-gradient clips (sky,
///    water, sunset) shipped in `Sources/Resources`. Because they play from a
///    LOCAL file, a demo channel / movie / series starts **instantly** — no
///    network, no buffering, nothing to freeze or go blank.
///  - Posters use the same picsum seeds as the APK's demo playlist.
///
/// A short finite clip is fine for "live": the live engine loops it so it
/// behaves like a continuous channel.
enum DemoContent {

    // MARK: - The built-in Demo playlist (computed, never saved/synced)

    static let demoPlaylistId = "__demo_playlist__"
    /// Kept only so the Demo card has a stable identity; not fetched at runtime.
    static let demoM3uUrl = "https://pomf2.lain.la/f/qyspxa33.m3u"

    static var playlist: Playlist {
        Playlist(id: demoPlaylistId, name: "Demo", type: .m3u, url: demoM3uUrl)
    }

    // MARK: - Bundled video clips (local = instant)

    /// Last-resort remote clip, used only if a bundled file is somehow missing
    /// so the demo still plays rather than breaking.
    private static let fallbackClip = "https://pomf2.lain.la/f/3wjql1ce.mp4"

    private static func bundled(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "mp4")?.absoluteString ?? fallbackClip
    }

    static let clipSky    = bundled("demo_sky")
    static let clipWater  = bundled("demo_water")
    static let clipSunset = bundled("demo_sunset")
    private static var clips: [String] { [clipSky, clipWater, clipSunset] }
    private static func clip(_ i: Int) -> String { clips[(i - 1) % clips.count] }

    // MARK: - Artwork (same picsum seeds as the APK's demo playlist)

    private static func art(_ seed: String, _ w: Int, _ h: Int) -> String {
        "https://picsum.photos/seed/\(seed)/\(w)/\(h)"
    }

    // MARK: - Categories (three per section, five items each — matches the APK)

    private static func groupIndex(_ i: Int) -> Int { (i - 1) / 5 + 1 }
    private static func liveGroup(_ i: Int) -> String   { "Demo Category \(groupIndex(i))" }
    private static func movieGroup(_ i: Int) -> String  { "Demo Movie Category \(groupIndex(i))" }
    private static func seriesGroup(_ i: Int) -> String { "Demo Series Category \(groupIndex(i))" }

    static let liveCategories   = (1...3).map { Category(id: "Demo Category \($0)", name: "Demo Category \($0)") }
    static let movieCategories  = (1...3).map { Category(id: "Demo Movie Category \($0)", name: "Demo Movie Category \($0)") }
    static let seriesCategories = (1...3).map { Category(id: "Demo Series Category \($0)", name: "Demo Series Category \($0)") }

    // MARK: - Content (15 of each, cycling the bundled clips)

    static let live: [LiveChannel] = (1...15).map { i in
        LiveChannel(id: "demo_live_\(i)", name: "Demo Channel \(i)",
                    logo: art("ch\(i)", 300, 300), group: liveGroup(i), url: clip(i))
    }

    static let movies: [VodItem] = (1...15).map { i in
        VodItem(id: "demo_movie_\(i)", name: "Demo Movie \(i)",
                poster: art("mv\(i)", 300, 450), group: movieGroup(i), url: clip(i), type: .movie)
    }

    /// Demo "series" play directly (a non-empty url bypasses the Xtream episode
    /// lookup and routes straight to the player).
    static let series: [VodItem] = (1...15).map { i in
        VodItem(id: "demo_series_\(i)", name: "Demo Series \(i)",
                poster: art("sr\(i)", 300, 450), group: seriesGroup(i), url: clip(i), type: .series)
    }
}
