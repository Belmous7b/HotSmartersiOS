import SwiftUI
import AVKit

/// VOD player on **AVPlayer** for MP4 / HLS titles (AVPlayer decodes fragmented
/// MP4 and HLS instantly, where VLC can stall). Uses a CUSTOM auto-hiding control
/// bar (not the native AVKit controls) so it matches the VLC player: a single back
/// button, play/pause, ±10, scrubber, and audio-track / subtitle / customize-subtitle
/// / speed menus. `.mkv`/`.avi`/`.ts` keep using the VLC `PlayerScreen`.
struct AVPlayerScreen: View {
    let url: String
    let title: String
    var resumeId: String = ""
    let onBack: () -> Void

    @EnvironmentObject var repo: ContentRepository
    @StateObject private var player = PlayerController()

    @State private var qIndex = 0
    @State private var queue: [ContentRepository.PlayItem] = []
    @State private var isSeries = false
    @State private var showEpisodes = false
    @State private var skipDir = 0          // -1 back, 1 forward, 0 none (double-tap bubble)
    @State private var skipSecs = 0
    @State private var skipWork: DispatchWorkItem?
    @State private var askResumeMs: Int64?
    @State private var currentUrl: String
    @State private var currentTitle: String
    @State private var currentResume: String
    @State private var nearEnd = false
    @State private var subStatus: String?

    @State private var controlsVisible = true
    @State private var hideWork: DispatchWorkItem?
    @State private var scrub: Double = 0
    @State private var isScrubbing = false
    @State private var subSize = Prefs.subtitleSize()

    init(url: String, title: String, resumeId: String = "", onBack: @escaping () -> Void) {
        self.url = url; self.title = title; self.resumeId = resumeId; self.onBack = onBack
        _currentUrl = State(initialValue: url)
        _currentTitle = State(initialValue: title)
        _currentResume = State(initialValue: resumeId)
    }

    private var hasNext: Bool { isSeries && qIndex < queue.count - 1 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoPlayerView(controller: player, showControls: false,
                            gravity: gravityForFit(Prefs.videoFit()))
                .ignoresSafeArea()

            // Transparent tap-catcher above the video, below the buttons.
            PlayerTapLayer(onSingle: { toggleControls() }, onDouble: { fwd in doubleSkip(fwd) })
                .ignoresSafeArea()

            if !player.currentSubtitle.isEmpty {
                VStack {
                    Spacer()
                    Text(player.currentSubtitle)
                        .font(.system(size: subSize, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                        .padding(.bottom, controlsVisible ? 92 : 40)
                }
                .allowsHitTesting(false)
            }

            if controlsVisible { controlsOverlay.transition(.opacity) }
            if skipDir != 0 { SkipFlash(forward: skipDir > 0, seconds: skipSecs) }

            if nearEnd && hasNext { nextEpisodeButton }
            if showEpisodes {
                EpisodesPanel(queue: queue, currentIndex: qIndex,
                              onPick: { i in withAnimation(.easeOut(duration: 0.2)) { showEpisodes = false }; play(at: i) },
                              onClose: { withAnimation(.easeOut(duration: 0.2)) { showEpisodes = false } })
                    .transition(.move(edge: .trailing))
            }
            if let ms = askResumeMs {
                ResumePrompt(positionMs: ms,
                             onResume: { askResumeMs = nil; player.load(url: currentUrl, resumeId: currentResume); flashControls() },
                             onRestart: { askResumeMs = nil; ResumeStore.clear(currentResume)
                                          player.load(url: currentUrl, resumeId: currentResume); flashControls() })
            }
        }
        .onAppear {
            let q = repo.playQueue
            let idx = repo.playIndex
            queue = q
            qIndex = idx
            isSeries = !q.isEmpty && q.indices.contains(idx) && q[idx].id == resumeId
            player.onEnded = { if Prefs.autoPlayNext() { goNext() } }
            player.onProgress = { pos, dur in nearEnd = hasNext && dur > 0 && pos >= dur - 120_000 }
            // Half-watched title opened from its page → ask Resume / Start over.
            // Continue Watching (autoResume) and fresh titles start straight away.
            let saved = currentResume.isEmpty ? 0 : ResumeStore.position(currentResume)
            if saved > 0 && !PlayerLaunch.autoResume {
                askResumeMs = saved
            } else {
                player.load(url: currentUrl, resumeId: currentResume)
                flashControls()
            }
            PlayerLaunch.autoResume = false
            NowPlaying.attach(
                play: { player.player.play(); player.isPlaying = true },
                pause: { player.player.pause(); player.isPlaying = false },
                toggle: { player.togglePlayPause() },
                skip: { d in let secs = d; skipBy(secs) },
                seekFraction: { f in player.seek(toFraction: f) },
                durationMs: { Double(player.durationMs) })
            NowPlaying.update(title: currentTitle, positionMs: 0, durationMs: 0, playing: true, force: true)
        }
        .onChange(of: player.isPlaying) { playing in
            NowPlaying.update(title: currentTitle, positionMs: Double(player.positionMs), durationMs: Double(player.durationMs), playing: playing, force: true)
        }
        .onChange(of: currentTitle) { t in
            NowPlaying.update(title: t, positionMs: 0, durationMs: 0, playing: true, force: true)
        }
        .onChange(of: player.positionMs) { pos in
            if !isScrubbing, player.durationMs > 0 { scrub = Double(pos) / Double(player.durationMs) }
            NowPlaying.update(title: currentTitle, positionMs: Double(pos), durationMs: Double(player.durationMs), playing: player.isPlaying)
        }
        .task { await loadQueueIfNeeded() }
        .onDisappear { player.teardown(); NowPlaying.detach() }
    }

    // MARK: - Controls

    private var controlsOverlay: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea().allowsHitTesting(false)
            VStack {
                topBar
                Spacer()
                bottomBar
            }
            HStack(spacing: 48) {
                ctrlCircle("gobackward.10") { player.skip(-10); flashControls() }
                ctrlCircle(player.isPlaying ? "pause.fill" : "play.fill", big: true) { player.togglePlayPause(); flashControls() }
                ctrlCircle("goforward.10") { player.skip(10); flashControls() }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: onBack) { topIcon("arrow.left") }
            Text(currentTitle).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
            Spacer()
            if player.pipSupported {
                Button { player.startPiP() } label: { topIcon("pip.enter") }
            }
            if isSeries && queue.count > 1 {
                Button {
                    hideWork?.cancel()
                    withAnimation(.easeOut(duration: 0.2)) { showEpisodes = true }
                } label: { topIcon("rectangle.stack.fill") }
            }
            audioMenu
            subtitleMenu
        }
        .padding(16)
    }

    private var bottomBar: some View {
        VStack(spacing: 4) {
            if let subStatus {
                Text(subStatus).font(.caption).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: Capsule())
            }
            HStack(spacing: 12) {
                Text(fmt(player.positionMs)).font(.caption.monospacedDigit()).foregroundStyle(.white)
                Slider(value: $scrub, in: 0...1) { editing in
                    isScrubbing = editing
                    if !editing { player.seek(toFraction: scrub) }
                    flashControls()
                }
                .tint(.hotRed)
                Text(fmt(player.durationMs)).font(.caption.monospacedDigit()).foregroundStyle(.white)
                speedMenu
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
    }

    private func ctrlCircle(_ system: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system).font(.system(size: big ? 30 : 22)).foregroundStyle(.white)
                .frame(width: big ? 68 : 54, height: big ? 68 : 54)
                .background(Color.black.opacity(0.4), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func topIcon(_ system: String) -> some View {
        Image(systemName: system).font(.title3).foregroundStyle(.white)
            .frame(width: 40, height: 40).background(Color.black.opacity(0.4), in: Circle())
    }

    private var audioMenu: some View {
        Menu {
            if player.audioOptions.isEmpty { Text("Single audio track") }
            else {
                ForEach(player.audioOptions, id: \.self) { opt in
                    Button { player.selectAudio(opt) } label: {
                        if opt == player.selectedAudio() { Label(opt.displayName, systemImage: "checkmark") } else { Text(opt.displayName) }
                    }
                }
            }
        } label: { topIcon("waveform") }
    }

    private var subtitleMenu: some View {
        Menu {
            Button { player.selectSubtitle(nil) } label: {
                if player.selectedSubtitle() == nil { Label(tr("Off"), systemImage: "checkmark") } else { Text(tr("Off")) }
            }
            ForEach(player.subtitleOptions, id: \.self) { opt in
                Button { player.selectSubtitle(opt) } label: {
                    if opt == player.selectedSubtitle() { Label(opt.displayName, systemImage: "checkmark") } else { Text(opt.displayName) }
                }
            }
            Divider()
            Menu(tr("Download subtitles")) {
                Button("English") { fetchSub("en") }
                Button("Français") { fetchSub("fr") }
                Button("العربية") { fetchSub("ar") }
                Button("Español") { fetchSub("es") }
            }
            Menu(tr("Customize subtitles")) {
                Menu(tr("Text size")) {
                    ForEach([("Small", 14.0), ("Medium", 18.0), ("Large", 24.0), ("Extra Large", 30.0)], id: \.0) { name, size in
                        Button { subSize = size; Prefs.setSubtitleSize(size) } label: {
                            if subSize == size { Label(tr(name), systemImage: "checkmark") } else { Text(tr(name)) }
                        }
                    }
                }
                Button(tr("Delay +0.5s")) { player.shiftSubtitle(step: 1) }
                Button(tr("Delay −0.5s")) { player.shiftSubtitle(step: -1) }
                Button(tr("Reset timing")) { player.shiftSubtitle(step: 0) }
            }
        } label: { topIcon("captions.bubble") }
    }

    private var speedMenu: some View {
        Menu {
            ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { r in
                Button { player.setRate(Float(r)) } label: {
                    if player.rate == Float(r) { Label(r == 1.0 ? tr("Normal") : "\(speedLabel(r))×", systemImage: "checkmark") }
                    else { Text(r == 1.0 ? tr("Normal") : "\(speedLabel(r))×") }
                }
            }
        } label: {
            Image(systemName: "speedometer").font(.title3).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Color.black.opacity(0.4), in: Circle())
        }
    }

    private var nextEpisodeButton: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button(action: goNext) {
                    Label("Next episode", systemImage: "forward.end.fill").fontWeight(.bold).foregroundStyle(.white)
                        .padding(.horizontal, 20).padding(.vertical, 11).background(Color.hotRed).clipShape(Capsule())
                }
                .padding(.trailing, 24).padding(.bottom, 70)
            }
        }
    }

    // MARK: - Behaviour

    /// Double-tap on the left / right half: skip 10 s; repeated taps add up ("30 s").
    private func doubleSkip(_ forward: Bool) {
        let dir = forward ? 1 : -1
        skipSecs = (skipDir == dir ? skipSecs : 0) + 10
        withAnimation(.easeOut(duration: 0.15)) { skipDir = dir }
        skipBy(forward ? 10 : -10)
        Haptics.tap()
        skipWork?.cancel()
        let w = DispatchWorkItem { withAnimation(.easeOut(duration: 0.25)) { skipDir = 0 } }
        skipWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    private func skipBy(_ seconds: Double) {
        let secs = Int(seconds)
        player.skip(Double(secs))
    }

    private func toggleControls() {
        if controlsVisible { hideWork?.cancel(); withAnimation { controlsVisible = false } }
        else { flashControls() }
    }

    private func flashControls() {
        withAnimation { controlsVisible = true }
        hideWork?.cancel()
        let w = DispatchWorkItem { withAnimation { controlsVisible = false } }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    private func goNext() {
        guard hasNext else { return }
        play(at: qIndex + 1)
    }

    /// Jump to any episode of the queue (Next button, auto-next, Episodes panel).
    private func play(at i: Int) {
        guard queue.indices.contains(i) else { return }
        player.saveProgress()   // keep the spot in the episode we're leaving
        qIndex = i
        let n = queue[i]
        currentUrl = n.url; currentTitle = n.title; currentResume = n.id
        nearEnd = false
        repo.setSeriesQueue(queue, index: i)
        HistoryStore.record(HistoryStore.episode(id: n.id, title: n.title, url: n.url))
        player.load(url: n.url, resumeId: n.id)
        flashControls()
    }

    /// Opened from Continue Watching (no queue from the series page): load the
    /// series' episodes so the Episodes panel and auto-next still work.
    private func loadQueueIfNeeded() async {
        guard !isSeries, !resumeId.isEmpty, let s = HistoryStore.currentSeries else { return }
        let eps = (await repo.xtream?.getEpisodes(seriesId: s.id) ?? [])
            .sorted { ($0.season, $0.episodeNum) < ($1.season, $1.episodeNum) }
        guard let idx = eps.firstIndex(where: { $0.id == resumeId }) else { return }
        let q = eps.map { ContentRepository.PlayItem(id: $0.id, title: $0.title, url: $0.url, season: $0.season, episodeNum: $0.episodeNum) }
        queue = q; qIndex = idx; isSeries = true
        repo.setSeriesQueue(q, index: idx)
    }

    private func fetchSub(_ lang: String) {
        subStatus = "Searching subtitles…"
        Task {
            if let link = await OpenSubtitlesClient.fetch(title: currentTitle, lang: lang),
               let srt = await Http.getString(link) {
                player.applyExternalSrt(srt)
                subStatus = "Subtitles loaded."
            } else {
                subStatus = "No subtitles found."
            }
        }
    }

    private func fmt(_ ms: Int64) -> String {
        let s = max(ms, 0) / 1000
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    private func speedLabel(_ r: Double) -> String {
        r == r.rounded() ? String(Int(r)) : String(format: "%g", r)
    }
}
