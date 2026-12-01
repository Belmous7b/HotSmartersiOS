import SwiftUI
import AVKit
import AVFoundation

/// Hosts an `AVPlayer` in an `AVPlayerLayer`-backed view and wires up
/// **Picture-in-Picture** via an explicit `AVPictureInPictureController` with
/// auto-start-on-background. (AVPlayerViewController's auto-PiP is unreliable when
/// embedded in SwiftUI, so we drive PiP directly off the layer.) The app overlays
/// its own controls, so no native playback controls are used.
struct VideoPlayerView: UIViewRepresentable {
    @ObservedObject var controller: PlayerController
    var showControls: Bool = false          // kept for call-site compatibility; unused
    var gravity: AVLayerVideoGravity = .resizeAspect
    /// When false, this surface detaches the player so another one (fullscreen) can
    /// render the SAME player without reloading.
    var active: Bool = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = gravity
        v.playerLayer.player = active ? controller.player : nil
        context.coordinator.attachPip(to: v.playerLayer)
        return v
    }

    func updateUIView(_ v: PlayerLayerView, context: Context) {
        v.playerLayer.videoGravity = gravity
        let want = active ? controller.player : nil
        if v.playerLayer.player !== want { v.playerLayer.player = want }
    }

    final class Coordinator {
        private var pip: AVPictureInPictureController?
        func attachPip(to layer: AVPlayerLayer) {
            guard AVPictureInPictureController.isPictureInPictureSupported(), pip == nil else { return }
            let pip = AVPictureInPictureController(playerLayer: layer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true   // auto-PiP when app backgrounds
            self.pip = pip
        }
    }
}

/// A UIView whose backing layer IS an AVPlayerLayer (so PiP can attach to it).
final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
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
