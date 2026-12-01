import SwiftUI
import AVKit

/// Hosts an `AVPlayerViewController` for a `PlayerController`. Native controls give
/// play/pause, scrubbing, and embedded audio/subtitle track selection for free;
/// the caller overlays extra UI (external subtitles, next-episode) on top.
struct VideoPlayerView: UIViewControllerRepresentable {
    @ObservedObject var controller: PlayerController
    var showControls: Bool = true
    var gravity: AVLayerVideoGravity = .resizeAspect
    /// When false, this view detaches the player so another surface (e.g. the
    /// fullscreen one) can render the SAME player without reloading it.
    var active: Bool = true

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = active ? controller.player : nil
        vc.showsPlaybackControls = showControls
        vc.videoGravity = gravity
        // Picture-in-Picture: keep playing in a floating window when the user
        // leaves the app (auto-starts on background) — MP4/HLS only (AVPlayer).
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.view.backgroundColor = .black
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        vc.showsPlaybackControls = showControls
        vc.videoGravity = gravity
        let want = active ? controller.player : nil
        if vc.player !== want { vc.player = want }
    }
}

/// Maps the "video fit" preference to an AVLayer gravity.
func gravityForFit(_ fit: String, forcedFill: Bool = false) -> AVLayerVideoGravity {
    if forcedFill { return .resizeAspectFill }
    switch fit {
    case "Fill": return .resizeAspectFill
    case "Stretch": return .resize
    default: return .resizeAspect
    }
}
