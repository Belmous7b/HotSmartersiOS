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

    /// Per-host memo of whether the Xtream panel serves playable HLS for live, so we
    /// probe only once per playlist (not per channel).
    private static var hlsSupport: [String: Bool] = [:]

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
        // If an HLS live stream fails on AVPlayer, drop back to VLC (.ts).
        av.onFailed = { [weak self] in Task { @MainActor in self?.fallbackToVlc() } }
    }

    /// Error state of the active engine (AVPlayer auto-reconnects, so only VLC
    /// surfaces a hard error to the UI).
    var isError: Bool { usingAv ? false : vlc.isError }

    /// Loads a live stream, preferring **HLS on AVPlayer** (so PiP works) and
    /// falling back to **VLC** for `.ts`-only panels. `force: false` is a no-op when
    /// the same stream is already loaded (instant re-select); `force: true` reloads.
    func load(url: String, force: Bool = false) {
        guard force || url != loadedUrl else { return }
        loadedUrl = url
        isBuffering = true

        // Already AVPlayer-friendly (HLS/MP4, e.g. an M3U playlist) → AVPlayer.
        if isAvPlayable(url) { applyEngine(url: url, useAv: true); return }

        // Xtream `.ts`: try its `.m3u8` variant on AVPlayer when the panel supports
        // HLS (enables PiP); otherwise VLC. Probe once per host, then reuse.
        let hls = Self.hlsVariant(url)
        guard hls != url else { applyEngine(url: url, useAv: false); return }   // no .ts to swap → VLC

        let host = Self.hostKey(url)
        if let supported = Self.hlsSupport[host] {
            applyEngine(url: supported ? hls : url, useAv: supported)
            return
        }
        // First live channel on this host: probe HLS (spinner covers the ~1 request).
        Task { [weak self] in
            let ok = await Self.probeHls(hls)
            Self.hlsSupport[host] = ok
            await MainActor.run {
                guard let self, self.loadedUrl == url else { return }   // channel changed meanwhile
                self.applyEngine(url: ok ? hls : url, useAv: ok)
            }
        }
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

    /// AVPlayer HLS failed → remember this host can't HLS and play the `.ts` on VLC.
    private func fallbackToVlc() {
        guard usingAv, !loadedUrl.isEmpty else { return }
        Self.hlsSupport[Self.hostKey(loadedUrl)] = false
        applyEngine(url: loadedUrl, useAv: false)   // loadedUrl is the original .ts
    }

    // MARK: HLS helpers

    /// `…/id.ts` → `…/id.m3u8`; anything else is returned unchanged.
    static func hlsVariant(_ url: String) -> String {
        url.hasSuffix(".ts") ? String(url.dropLast(3)) + ".m3u8" : url
    }

    static func hostKey(_ url: String) -> String {
        guard let c = URLComponents(string: url) else { return url }
        return "\(c.scheme ?? "")://\(c.host ?? "")\(c.port.map { ":\($0)" } ?? "")"
    }

    /// True if the HLS URL returns a real playlist (so AVPlayer can play it).
    static func probeHls(_ url: String) async -> Bool {
        guard let body = await Http.getString(url) else { return false }
        return body.contains("#EXTM3U")
    }

    func pause() { if usingAv { av.player.pause() } else { vlc.pause() } }

    /// Un-pause the active engine without reloading (used when the preview comes
    /// back after fullscreen).
    func resume() { if usingAv { av.player.play() } else { vlc.resume() } }

    /// PiP is only possible on the AVPlayer engine (VLC can't do iOS PiP).
    var pipAvailable: Bool { usingAv && av.pipSupported }
    func startPiP() { if usingAv { av.startPiP() } }

    func teardown() { loadedUrl = ""; isBuffering = false; av.teardown(); vlc.teardown() }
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
