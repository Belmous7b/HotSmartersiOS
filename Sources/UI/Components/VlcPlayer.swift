import SwiftUI
import MobileVLCKit

/// VLC-backed player used for Live TV. Unlike AVPlayer, VLC decodes the MPEG-TS,
/// HLS and exotic audio/video codecs that real IPTV live streams use.
///
/// Switching channels calls `load(url:)` again on this SAME instance, which swaps
/// the media source in place — no reconnect / black screen between channels.
final class VlcPlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let mediaPlayer = VLCMediaPlayer()
    private var currentUrl = ""

    /// Published playback state for the UI (buffering spinner / "unavailable" toast).
    @Published var isError = false
    @Published var isBuffering = false

    override init() {
        super.init()
        mediaPlayer.delegate = self
    }

    /// Point VLC at the UIView it should render into.
    func attach(to view: UIView) {
        mediaPlayer.drawable = view
    }

    func load(url: String) {
        guard let u = URL(string: url) else { return }
        currentUrl = url
        isError = false
        isBuffering = true
        let media = VLCMedia(url: u)
        media.addOption(":http-user-agent=\(Http.userAgent)")
        media.addOption(":network-caching=1500")
        media.addOption(":live-caching=1500")
        mediaPlayer.media = media
        mediaPlayer.play()
    }

    func reload() { if !currentUrl.isEmpty { load(url: currentUrl) } }
    func pause() { if mediaPlayer.isPlaying { mediaPlayer.pause() } }
    func resume() { if !mediaPlayer.isPlaying { mediaPlayer.play() } }

    func teardown() {
        mediaPlayer.stop()
        mediaPlayer.drawable = nil
    }

    // MARK: VLCMediaPlayerDelegate (called by VLC; hop to main for @Published)

    func mediaPlayerStateChanged(_ aNotification: Notification!) {
        let s = mediaPlayer.state
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch s {
            case .error:   self.isError = true;  self.isBuffering = false
            case .playing: self.isError = false; self.isBuffering = false
            case .buffering, .opening, .esAdded: self.isBuffering = true
            default: break
            }
        }
    }
}

/// SwiftUI host for a `VlcPlayerController`'s video output.
///
/// `active` lets two views (the inline preview and a fullscreen cover) share ONE
/// player: only the active surface claims the VLC drawable, so entering/leaving
/// fullscreen just moves the output of the *same* running stream — instant, with
/// no reconnect or quality drop.
struct VlcPlayerView: UIViewRepresentable {
    @ObservedObject var controller: VlcPlayerController
    var active: Bool = true

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        if active { controller.attach(to: view) }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if active && (controller.mediaPlayer.drawable as? UIView) !== uiView {
            controller.attach(to: uiView)
        }
    }
}
