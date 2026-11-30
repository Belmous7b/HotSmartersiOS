import SwiftUI
import AVKit

/// VOD player on **AVPlayer** (native AVKit controls) for MP4 / HLS titles —
/// AVPlayer decodes fragmented MP4 and HLS instantly, where VLC can stall. Used
/// for movies/series whose URL `isAvPlayable`; `.mkv`/`.avi`/`.ts` keep using the
/// VLC `PlayerScreen`.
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
    @State private var currentUrl: String
    @State private var currentTitle: String
    @State private var currentResume: String
    @State private var nearEnd = false

    init(url: String, title: String, resumeId: String = "", onBack: @escaping () -> Void) {
        self.url = url; self.title = title; self.resumeId = resumeId; self.onBack = onBack
        _currentUrl = State(initialValue: url)
        _currentTitle = State(initialValue: title)
        _currentResume = State(initialValue: resumeId)
    }

    private var hasNext: Bool { isSeries && qIndex < queue.count - 1 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            VideoPlayerView(controller: player, showControls: true,
                            gravity: gravityForFit(Prefs.videoFit()))
                .ignoresSafeArea()

            if !player.currentSubtitle.isEmpty {
                VStack {
                    Spacer()
                    Text(player.currentSubtitle)
                        .font(.callout.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                        .padding(.bottom, 80)
                }
            }

            Button(action: onBack) {
                Image(systemName: "arrow.left").font(.title3).foregroundStyle(.white)
                    .frame(width: 42, height: 42).background(Color.black.opacity(0.45), in: Circle())
            }
            .padding(16)

            if nearEnd && hasNext {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button(action: goNext) {
                            Label("Next episode", systemImage: "forward.end.fill")
                                .fontWeight(.bold).foregroundStyle(.white)
                                .padding(.horizontal, 20).padding(.vertical, 11)
                                .background(Color.hotRed).clipShape(Capsule())
                        }
                        .padding(.trailing, 24).padding(.bottom, 70)
                    }
                }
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
            player.load(url: currentUrl, resumeId: currentResume)
        }
        .onDisappear { player.teardown() }
    }

    private func goNext() {
        guard isSeries && qIndex < queue.count - 1 else { return }
        qIndex += 1
        let n = queue[qIndex]
        currentUrl = n.url; currentTitle = n.title; currentResume = n.id
        nearEnd = false
        HistoryStore.record(HistoryItem(kind: .series, streamId: n.id, name: n.title, poster: nil, url: n.url, group: nil))
        player.load(url: n.url, resumeId: n.id)
    }
}
