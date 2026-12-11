import SwiftUI
import MediaPlayer
import UIKit

/// Light haptic feedback for taps that change something (native iOS feel).
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

/// One-shot hint for the next player that opens.
enum PlayerLaunch {
    /// Set by Continue Watching: resume straight away, without the Resume / Start over prompt.
    static var autoResume = false
}

/// Full-screen tap layer for the players: single tap shows / hides the controls,
/// double tap on the left / right half skips back / forward (YouTube-style).
struct PlayerTapLayer: View {
    let onSingle: () -> Void
    let onDouble: (_ forward: Bool) -> Void

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2)
                        .onEnded { v in onDouble(v.location.x > geo.size.width / 2) }
                        .exclusively(before: TapGesture().onEnded { onSingle() })
                )
        }
    }
}

/// The "« 10 s" / "10 s »" bubble shown on the side that was double-tapped.
struct SkipFlash: View {
    let forward: Bool
    let seconds: Int

    var body: some View {
        HStack {
            if forward { Spacer() }
            VStack(spacing: 6) {
                Image(systemName: forward ? "goforward" : "gobackward").font(.system(size: 30, weight: .semibold))
                Text("\(seconds) s").font(.system(size: 15, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(width: 120, height: 120)
            .background(Color.black.opacity(0.45), in: Circle())
            .padding(.horizontal, 60)
            if !forward { Spacer() }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// Asked when a title that was half-watched is opened: resume or start over.
struct ResumePrompt: View {
    let positionMs: Int64
    let onResume: () -> Void
    let onRestart: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(tr("Continue watching?")).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                Button(action: onResume) {
                    Label("\(tr("Resume from")) \(Self.fmt(positionMs))", systemImage: "play.fill")
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 260, height: 48)
                        .background(Color.hotRed, in: Capsule())
                }
                .buttonStyle(.plain)
                Button(action: onRestart) {
                    Label(tr("Start over"), systemImage: "arrow.counterclockwise")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 260, height: 48)
                        .background(Color(hex: 0x1C1C20), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(24)
            .background(Color(hex: 0x141417).opacity(0.96), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    static func fmt(_ ms: Int64) -> String {
        let s = max(ms, 0) / 1000
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

/// Lock screen / Control Center "Now Playing": title, progress and play / pause / ±10 s.
@MainActor
enum NowPlaying {
    private static var targets: [(MPRemoteCommand, Any)] = []
    private static var lastUpdate = Date.distantPast

    static func attach(play: @escaping () -> Void, pause: @escaping () -> Void, toggle: @escaping () -> Void,
                       skip: @escaping (Double) -> Void, seekFraction: @escaping (Double) -> Void,
                       durationMs: @escaping () -> Double) {
        detach(clearInfo: false)
        let c = MPRemoteCommandCenter.shared()
        func add(_ cmd: MPRemoteCommand, _ h: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
            cmd.isEnabled = true
            targets.append((cmd, cmd.addTarget(handler: h)))
        }
        add(c.playCommand) { _ in play(); return .success }
        add(c.pauseCommand) { _ in pause(); return .success }
        add(c.togglePlayPauseCommand) { _ in toggle(); return .success }
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.preferredIntervals = [10]
        add(c.skipForwardCommand) { _ in skip(10); return .success }
        add(c.skipBackwardCommand) { _ in skip(-10); return .success }
        add(c.changePlaybackPositionCommand) { e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let d = durationMs()
            guard d > 0 else { return .commandFailed }
            seekFraction(min(max(e.positionTime * 1000 / d, 0), 1))
            return .success
        }
    }

    /// Refresh the lock-screen info (throttled; `force` for title / play-state changes).
    static func update(title: String, positionMs: Double, durationMs: Double, playing: Bool, force: Bool = false) {
        guard force || Date().timeIntervalSince(lastUpdate) > 5 else { return }
        lastUpdate = Date()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: positionMs / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if durationMs > 0 { info[MPMediaItemPropertyPlaybackDuration] = durationMs / 1000 }
        info[MPMediaItemPropertyArtist] = "Hot Smarters"
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    static func detach(clearInfo: Bool = true) {
        for (cmd, t) in targets { cmd.removeTarget(t) }
        targets = []
        if clearInfo { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
    }
}
