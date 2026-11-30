import Foundation

/// Built-in demo data, used in two places:
///
///  1. **The computed "Demo" playlist** shown when the user has *no* real
///     playlists (Part 1). It is an M3U pointing at a hosted sample list. It is
///     never saved to disk and never synced to the panel.
///  2. **The demo content fallback** for a line that authenticates but returns no
///     channels (Part 2) — a small *playable* bouquet of public / royalty-free
///     test streams so the app is never a dead end and playback can be tested.
enum DemoContent {

    // MARK: - Part 1: the built-in Demo playlist (computed, never saved/synced)

    static let demoPlaylistId = "__demo_playlist__"
    /// Hosted sample M3U. Bake a stable copy in for production.
    static let demoM3uUrl = "https://pomf2.lain.la/f/qyspxa33.m3u"

    static var playlist: Playlist {
        Playlist(id: demoPlaylistId, name: "Demo", type: .m3u, url: demoM3uUrl)
    }

    // MARK: - Part 2: demo content fallback (public test streams VLC can play)

    static let liveCatId = "demo_live"
    static let movieCatId = "demo_movies"
    static let seriesCatId = "demo_series"

    static let liveCategories = [Category(id: liveCatId, name: "Demo Live")]
    static let movieCategories = [Category(id: movieCatId, name: "Demo Movies")]
    static let seriesCategories = [Category(id: seriesCatId, name: "Demo Series")]

    static let live: [LiveChannel] = [
        LiveChannel(id: "demo_live_1", name: "Demo · Mux Test", logo: nil, group: liveCatId,
                    url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8"),
        LiveChannel(id: "demo_live_2", name: "Demo · Apple Sample", logo: nil, group: liveCatId,
                    url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"),
        LiveChannel(id: "demo_live_3", name: "Demo · Tears of Steel", logo: nil, group: liveCatId,
                    url: "https://test-streams.mux.dev/tos_ismc/main.m3u8"),
    ]

    static let movies: [VodItem] = [
        VodItem(id: "demo_movie_1", name: "Big Buck Bunny", poster: nil, group: movieCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4", type: .movie),
        VodItem(id: "demo_movie_2", name: "Sintel", poster: nil, group: movieCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4", type: .movie),
        VodItem(id: "demo_movie_3", name: "Elephants Dream", poster: nil, group: movieCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4", type: .movie),
        VodItem(id: "demo_movie_4", name: "Tears of Steel", poster: nil, group: movieCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4", type: .movie),
    ]

    /// Demo "series" are single-file samples that play directly (a non-empty url
    /// routes straight to the player, bypassing the Xtream episode lookup).
    static let series: [VodItem] = [
        VodItem(id: "demo_series_1", name: "For Bigger Blazes", poster: nil, group: seriesCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4", type: .series),
        VodItem(id: "demo_series_2", name: "For Bigger Escapes", poster: nil, group: seriesCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4", type: .series),
        VodItem(id: "demo_series_3", name: "For Bigger Fun", poster: nil, group: seriesCatId,
                url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4", type: .series),
    ]
}
