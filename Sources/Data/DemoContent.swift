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
    /// Hosted sample M3U — edit this file on the host to change the Demo content.
    /// Upload `demo-playlist.m3u` (in the repo root) here to keep it VLC-friendly.
    static let demoM3uUrl = "https://pomf2.lain.la/f/qyspxa33.m3u"

    // MARK: - Stream pools (public, royalty-free, play instantly in VLC)

    /// HLS live samples (VLC decodes HLS natively).
    private static let liveStreams = [
        "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8",
        "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
        "https://test-streams.mux.dev/tos_ismc/main.m3u8",
    ]

    /// Faststart MP4 samples (moov at front → instant start in VLC).
    private static let vodStreams = [
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoyrides.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerMeltdowns.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/SubaruOutbackOnStreetAndDirt.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/VolkswagenGTIReview.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/WeAreGoingOnBullrun.mp4",
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/WhatCarCanYouGetForAGrand.mp4",
    ]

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

    static let live: [LiveChannel] = (1...15).map { i in
        LiveChannel(id: "demo_live_\(i)", name: "Demo Channel \(i)",
                    logo: "https://picsum.photos/seed/ch\(i)/300/300",
                    group: liveGroup(i), url: liveStreams[(i - 1) % liveStreams.count])
    }

    static let movies: [VodItem] = (1...15).map { i in
        VodItem(id: "demo_movie_\(i)", name: "Demo Movie \(i)",
                poster: "https://picsum.photos/seed/mv\(i)/300/450",
                group: movieGroup(i), url: vodStreams[(i - 1) % vodStreams.count], type: .movie)
    }

    /// Demo "series" are single-file samples that play directly (a non-empty url
    /// routes straight to the player, bypassing the Xtream episode lookup).
    static let series: [VodItem] = (1...15).map { i in
        VodItem(id: "demo_series_\(i)", name: "Demo Series \(i)",
                poster: "https://picsum.photos/seed/sr\(i)/300/450",
                group: seriesGroup(i), url: vodStreams[(i + 4) % vodStreams.count], type: .series)
    }
}
