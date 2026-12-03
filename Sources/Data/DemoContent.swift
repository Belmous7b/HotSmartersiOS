import Foundation

/// Built-in demo data, used in two places:
///
///  1. **The computed "Demo" playlist** shown when the user has *no* real
///     playlists (Part 1). It loads the hosted sample M3U below.
///  2. **The bundled fallback** that mirrors that hosted list (same structure)
///     so the Demo is *never blank* even offline — and so a dead/empty real line
///     still has playable sample content (Part 2).
///
/// Streams are deliberately **VLC-friendly** (standard faststart MP4 + HLS) so
/// they start instantly in MobileVLCKit. (A fragmented MP4 can stall VLC even
/// though AVPlayer-based apps play it — that caused the earlier black demo.)
enum DemoContent {

    // MARK: - The built-in Demo playlist (computed, never saved/synced)

    static let demoPlaylistId = "__demo_playlist__"
    /// Hosted sample M3U this bundled list mirrors — kept for reference. The app
    /// doesn't fetch it at runtime (the arrays below are the source of truth), so
    /// the Demo is instant and works even if the host is down.
    static let demoM3uUrl = "https://pomf2.lain.la/f/qyspxa33.m3u"

    // MARK: - Demo stream

    /// The single sample MP4 every demo entry plays (the same clip the hosted
    /// `demoM3uUrl` points to). A standard faststart MP4 served with byte-range
    /// support, so it starts quickly and seeks. `.mp4` routes to AVPlayer, which
    /// plays it reliably.
    static let demoMp4 = "https://pomf2.lain.la/f/3wjql1ce.mp4"

    static var playlist: Playlist {
        Playlist(id: demoPlaylistId, name: "Demo", type: .m3u, url: demoM3uUrl)
    }

    // MARK: - Bundled copy of the hosted list (fallback, used offline)

    private static func liveGroup(_ i: Int) -> String   { "Demo Category \((i - 1) / 5 + 1)" }
    private static func movieGroup(_ i: Int) -> String  { "Demo Movie Category \((i - 1) / 5 + 1)" }
    private static func seriesGroup(_ i: Int) -> String { "Demo Series Category \((i - 1) / 5 + 1)" }

    static let liveCategories   = (1...3).map { Category(id: "Demo Category \($0)", name: "Demo Category \($0)") }
    static let movieCategories  = (1...3).map { Category(id: "Demo Movie Category \($0)", name: "Demo Movie Category \($0)") }
    static let seriesCategories = (1...3).map { Category(id: "Demo Series Category \($0)", name: "Demo Series Category \($0)") }

    /// Fast, reliable placeholder artwork. picsum.photos/seed redirects and
    /// rate-limits hard when a whole grid loads at once (that was the slow demo
    /// covers); placehold.co answers in one hop with no rate limit, so the grid
    /// fills instantly and the tiny images cache to disk after first view.
    private static let artColors = ["E50914", "1E88E5", "8E24AA", "00897B", "F4511E", "3949AB", "00ACC1", "6D4C41"]
    private static func art(_ i: Int, _ size: String) -> String {
        let bg = artColors[(i - 1) % artColors.count]
        return "https://placehold.co/\(size)/\(bg)/ffffff.png?text=\(i)"
    }

    /// Each live channel gets a UNIQUE url (same clip, distinct `?ch=`) so that
    /// zapping between demo channels actually reloads the player — otherwise the
    /// identical-URL guard in LivePlayer makes every channel a no-op. The live
    /// engine loops this finite clip so it behaves like a continuous channel.
    static let live: [LiveChannel] = (1...15).map { i in
        LiveChannel(id: "demo_live_\(i)", name: "Demo Channel \(i)",
                    logo: art(i, "300x300"),
                    group: liveGroup(i), url: "\(demoMp4)?ch=\(i)")
    }

    static let movies: [VodItem] = (1...15).map { i in
        VodItem(id: "demo_movie_\(i)", name: "Demo Movie \(i)",
                poster: art(i, "300x450"),
                group: movieGroup(i), url: demoMp4, type: .movie)
    }

    /// Demo "series" are single-file samples that play directly (a non-empty url
    /// routes straight to the player, bypassing the Xtream episode lookup).
    static let series: [VodItem] = (1...15).map { i in
        VodItem(id: "demo_series_\(i)", name: "Demo Series \(i)",
                poster: art(i, "300x450"),
                group: seriesGroup(i), url: demoMp4, type: .series)
    }
}
