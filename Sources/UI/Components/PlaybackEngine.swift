import SwiftUI
import Combine
import AVFoundation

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
    /// True while a newly-selected channel is loading (drives the "Zapping…" spinner).
    @Published private(set) var isBuffering = false
    private var loadedUrl = ""
    private var bag = Set<AnyCancellable>()
    private var avStatusObserver: NSKeyValueObservation?

    // Freeze watchdog: reload the channel if playback stops advancing for ~3s.
    private var watchdog: Timer?
    private var lastPos = -1
    private var stuckTicks = 0
    private var healthyTicks = 0
    private var autoReloads = 0
    private var paused = false
    /// Set once the stream has actually produced frames. Before that we give a
    /// cold / slow stream much longer to start (a large progressive file can take
    /// several seconds) instead of reloading it out from under itself.
    private var everPlayed = false

    init() {
        // Clear the spinner only when the engine is *actually rendering*:
        // VLC publishes isPlaying on its .playing state; AVPlayer sets isPlaying
        // the instant play() is called (too early), so watch timeControlStatus.
        vlc.$isPlaying.sink { [weak self] p in if p { self?.isBuffering = false } }.store(in: &bag)
        vlc.$isError.sink  { [weak self] e in if e { self?.isBuffering = false } }.store(in: &bag)
        avStatusObserver = av.player.observe(\.timeControlStatus) { [weak self] player, _ in
            if player.timeControlStatus == .playing {
                Task { @MainActor in self?.isBuffering = false }
            }
        }
        // Live is continuous, so loop when a (finite) source reaches its end —
        // this is what makes the single-clip demo channels behave like real live
        // TV. A genuine live stream never ends, so this simply never fires there.
        av.onEnded = { [weak self] in
            guard let self else { return }
            self.av.player.seek(to: .zero)
            self.av.player.play()
            // Position jumps back to 0, which the watchdog would otherwise read as
            // a freeze — re-arm it so the loop is seamless.
            self.lastPos = -1; self.stuckTicks = 0
        }
    }

    /// Error state of the active engine (AVPlayer auto-reconnects, so only VLC
    /// surfaces a hard error to the UI).
    var isError: Bool { usingAv ? false : vlc.isError }

    /// Loads a stream on the right engine: AVPlayer for HLS/MP4 (PiP-capable, e.g.
    /// the demo), VLC for everything else (real `.ts` live, MKV/AVI — reliable, no
    /// PiP). `force: false` is a no-op when the same stream is already loaded.
    func load(url: String, force: Bool = false) {
        guard force || url != loadedUrl else { return }
        loadedUrl = url
        isBuffering = true
        paused = false
        lastPos = -1; stuckTicks = 0; autoReloads = 0; everPlayed = false
        applyEngine(url: url, useAv: isAvPlayable(url))
        startWatchdog()
    }

    private func applyEngine(url: String, useAv: Bool) {
        if useAv {
            usingAv = true
            vlc.pause()
            av.load(url: url)
        } else {
            usingAv = false
            av.player.pause()
            vlc.load(url: url)
        }
    }

    func pause() { paused = true; if usingAv { av.player.pause() } else { vlc.pause() } }

    /// Un-pause the active engine without reloading (used when the preview comes
    /// back after fullscreen).
    func resume() { paused = false; lastPos = -1; stuckTicks = 0; if usingAv { av.player.play() } else { vlc.resume() } }

    // MARK: Freeze watchdog

    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.watchdogTick() }
        }
    }

    private func stopWatchdog() { watchdog?.invalidate(); watchdog = nil }

    private func watchdogTick() {
        guard !paused, !loadedUrl.isEmpty else { lastPos = currentPositionMs(); stuckTicks = 0; return }
        let pos = currentPositionMs()
        if pos > lastPos {                       // healthy — playback advancing
            lastPos = pos; stuckTicks = 0; everPlayed = true
            healthyTicks += 1
            if healthyTicks >= 5 { autoReloads = 0 }   // ~5s steady play re-arms the reloader
            return
        }
        healthyTicks = 0
        stuckTicks += 1                          // frozen / not advancing
        // Before the first frame, allow ~10s to start (cold/large source);
        // once it has played, a ~3s freeze means reload.
        if stuckTicks >= (everPlayed ? 3 : 10) {
            stuckTicks = 0
            guard autoReloads < 3 else { return }   // dead channel — stop reloading
            autoReloads += 1
            lastPos = -1
            isBuffering = true
            applyEngine(url: loadedUrl, useAv: usingAv)   // reload the same channel
        }
    }

    private func currentPositionMs() -> Int {
        usingAv ? Int(av.positionMs) : Int(vlc.mediaPlayer.time.intValue)
    }

    /// PiP is only possible on the AVPlayer engine (VLC can't do iOS PiP).
    var pipAvailable: Bool { usingAv && av.pipSupported }
    func startPiP() { if usingAv { av.startPiP() } }

    func teardown() { stopWatchdog(); paused = false; loadedUrl = ""; isBuffering = false; av.teardown(); vlc.teardown() }
}

/// Renders whichever engine `LivePlayer` currently uses. `active` decides whether
/// THIS surface renders the (shared) player — the inactive one detaches so the
/// video moves between preview and fullscreen without reloading.
struct LivePlayerView: View {
    @ObservedObject var player: LivePlayer
    var active: Bool = true

    var body: some View {
        ZStack {
            Color.black
            if player.usingAv {
                VideoPlayerView(controller: player.av, showControls: false, active: active)
            } else {
                VlcPlayerView(controller: player.vlc, active: active)
            }
        }
    }
}
