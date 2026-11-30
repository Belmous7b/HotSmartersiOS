import SwiftUI

/// Picks the playback engine by URL. **AVPlayer** for MP4/MOV/HLS (it plays
/// fragmented MP4 and HLS natively and instantly — the demo + most VOD), and
/// **VLC** for everything AVPlayer can't decode: MPEG-TS (`.ts`), MKV, AVI, FLV.
func isAvPlayable(_ url: String) -> Bool {
    let path = (URLComponents(string: url)?.path ?? url).lowercased()
    return path.hasSuffix(".m3u8") || path.hasSuffix(".mp4")
        || path.hasSuffix(".m4v") || path.hasSuffix(".mov")
}

/// A single live surface that plays any URL by delegating to AVPlayer or VLC.
/// Lets `LiveScreen` stay engine-agnostic: it just calls `load/pause/teardown`.
@MainActor
final class LivePlayer: ObservableObject {
    let vlc = VlcPlayerController()
    let av = PlayerController()
    @Published private(set) var usingAv = false
    private var loadedUrl = ""

    /// Error state of the active engine (AVPlayer auto-reconnects, so only VLC
    /// surfaces a hard error to the UI).
    var isError: Bool { usingAv ? false : vlc.isError }

    /// `force: false` is a no-op when the exact same stream is already loaded — so
    /// switching between channels that share a source (common in the demo) is
    /// instant, with no reload/black flash. `force: true` always reloads (refresh).
    func load(url: String, force: Bool = false) {
        guard force || url != loadedUrl else { return }
        loadedUrl = url
        if isAvPlayable(url) {
            usingAv = true
            vlc.pause()
            av.load(url: url)
        } else {
            usingAv = false
            av.player.pause()
            vlc.load(url: url)
        }
    }

    func pause() { if usingAv { av.player.pause() } else { vlc.pause() } }

    /// Un-pause the active engine without reloading (used when the preview comes
    /// back after fullscreen).
    func resume() { if usingAv { av.player.play() } else { vlc.resume() } }

    func teardown() { loadedUrl = ""; av.teardown(); vlc.teardown() }
}

/// Renders whichever engine `LivePlayer` currently uses.
struct LivePlayerView: View {
    @ObservedObject var player: LivePlayer

    var body: some View {
        ZStack {
            Color.black
            if player.usingAv {
                VideoPlayerView(controller: player.av, showControls: false)
            } else {
                VlcPlayerView(controller: player.vlc)
            }
        }
    }
}
