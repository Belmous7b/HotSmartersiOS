import SwiftUI
import MobileVLCKit

/// VLC-backed player used for BOTH live TV and VOD (movies/series). VLC decodes
/// MPEG-TS, MKV, AVI, HLS and the codecs AVPlayer refuses — which is why live and
/// most VOD titles wouldn't play on the native player.
///
/// Switching sources calls `load(...)` again on the SAME instance (swaps in place).
final class VlcPlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let mediaPlayer = VLCMediaPlayer()
    private var currentUrl = ""

    @Published var isError = false
    @Published var isBuffering = false
    @Published var isPlaying = false
    @Published var positionMs: Int = 0
    @Published var durationMs: Int = 0

    /// Called when playback reaches the end (powers auto-play-next).
    var onEnded: () -> Void = {}
    /// Called ~4×/s with (positionMs, durationMs).
    var onProgress: (Int, Int) -> Void = { _, _ in }

    private var resumeId = ""
    private var lastSavedMs = 0
    private var pendingSeekMs: Int = 0

    override init() {
        super.init()
        mediaPlayer.delegate = self
    }

    func attach(to view: UIView) { mediaPlayer.drawable = view }

    /// Load a stream. `resumeId` (VOD only) restores the last playback position.
    func load(url: String, resumeId: String = "") {
        guard let u = URL(string: url) else { return }
        currentUrl = url
        self.resumeId = resumeId
        isError = false
        isBuffering = true
        let media = VLCMedia(url: u)
        media.addOption(":http-user-agent=\(Http.userAgent)")
        media.addOption(":network-caching=1500")
        media.addOption(":live-caching=1500")
        mediaPlayer.media = media
        pendingSeekMs = resumeId.isEmpty ? 0 : Int(ResumeStore.position(resumeId))
        lastSavedMs = pendingSeekMs
        mediaPlayer.play()
    }

    func reload() { if !currentUrl.isEmpty { load(url: currentUrl, resumeId: resumeId) } }
    func pause() { if mediaPlayer.isPlaying { mediaPlayer.pause(); isPlaying = false } }
    func resume() { if !mediaPlayer.isPlaying { mediaPlayer.play(); isPlaying = true } }
    func togglePlayPause() {
        if mediaPlayer.isPlaying { mediaPlayer.pause() } else { mediaPlayer.play() }
        isPlaying = mediaPlayer.isPlaying
    }

    func seek(toFraction f: Double) { mediaPlayer.position = Float(max(0, min(1, f))) }
    func skip(_ seconds: Int) {
        let cur = Int(mediaPlayer.time.intValue)
        mediaPlayer.time = VLCTime(int: Int32(max(0, cur + seconds * 1000)))
    }

    var rate: Float {
        get { mediaPlayer.rate }
        set { mediaPlayer.rate = newValue }
    }

    // MARK: Embedded tracks (id -1 = disabled for subtitles)

    struct Track: Identifiable, Hashable { let id: Int; let name: String }

    private func tracks(_ idxs: [Any]?, _ names: [Any]?) -> [Track] {
        let ids = (idxs as? [NSNumber]) ?? []
        let nms = (names as? [String]) ?? []
        return zip(ids, nms).map { Track(id: Int(truncating: $0.0), name: $0.1) }
    }
    var audioTracks: [Track] { tracks(mediaPlayer.audioTrackIndexes, mediaPlayer.audioTrackNames) }
    var subtitleTracks: [Track] { tracks(mediaPlayer.videoSubTitlesIndexes, mediaPlayer.videoSubTitlesNames) }
    var currentAudioTrack: Int { Int(mediaPlayer.currentAudioTrackIndex) }
    var currentSubtitleTrack: Int { Int(mediaPlayer.currentVideoSubTitleIndex) }
    func selectAudioTrack(_ id: Int) { mediaPlayer.currentAudioTrackIndex = Int32(id) }
    func selectSubtitleTrack(_ id: Int) { mediaPlayer.currentVideoSubTitleIndex = Int32(id) }

    /// Load an external subtitle (SRT) from a local file and enable it.
    func addExternalSubtitle(fileURL: URL) {
        mediaPlayer.addPlaybackSlave(fileURL, type: .subtitle, enforce: true)
    }

    /// Store the current position now (used before jumping to another episode).
    func saveProgress() {
        if !resumeId.isEmpty { ResumeStore.save(resumeId, positionMs: Int64(positionMs), durationMs: Int64(durationMs)) }
    }

    func teardown() {
        if !resumeId.isEmpty {
            ResumeStore.save(resumeId, positionMs: Int64(positionMs), durationMs: Int64(durationMs))
        }
        mediaPlayer.stop()
        mediaPlayer.drawable = nil
    }

    // MARK: VLCMediaPlayerDelegate

    func mediaPlayerStateChanged(_ aNotification: Notification!) {
        let s = mediaPlayer.state
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch s {
            case .error:   self.isError = true;  self.isBuffering = false
            case .playing:
                self.isError = false; self.isBuffering = false; self.isPlaying = true
                if self.pendingSeekMs > 0 && self.mediaPlayer.isSeekable {
                    self.mediaPlayer.time = VLCTime(int: Int32(self.pendingSeekMs))
                    self.pendingSeekMs = 0
                }
            case .paused:  self.isPlaying = false
            case .buffering, .opening, .esAdded: self.isBuffering = true
            case .ended:   self.isPlaying = false; self.onEnded()
            default: break
            }
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification!) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.positionMs = Int(self.mediaPlayer.time.intValue)
            self.durationMs = Int(self.mediaPlayer.media?.length.intValue ?? 0)
            self.isPlaying = self.mediaPlayer.isPlaying
            // Resume exactly where the user stopped: some streams only become
            // seekable a moment after "playing", so keep trying until it lands.
            if self.pendingSeekMs > 0 && self.mediaPlayer.isSeekable {
                self.mediaPlayer.time = VLCTime(int: Int32(self.pendingSeekMs))
                self.pendingSeekMs = 0
            }
            // Save progress every ~10 s so it survives the app being killed.
            if !self.resumeId.isEmpty && self.pendingSeekMs == 0 && abs(self.positionMs - self.lastSavedMs) >= 10_000 {
                self.lastSavedMs = self.positionMs
                ResumeStore.save(self.resumeId, positionMs: Int64(self.positionMs), durationMs: Int64(self.durationMs))
            }
            if self.durationMs > 0 { self.onProgress(self.positionMs, self.durationMs) }
        }
    }
}

/// SwiftUI host for a `VlcPlayerController`'s video output.
///
/// `active` lets two views share one player (used by the live preview/fullscreen):
/// only the active surface claims the VLC drawable.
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
