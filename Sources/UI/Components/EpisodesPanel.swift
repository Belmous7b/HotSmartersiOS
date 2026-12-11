import SwiftUI

/// In-player Episodes panel (APK): slides in on the right over the video — an
/// "Episodes" title, season chips (S1 S2 …) and one row per episode ("E1  Uno"), the
/// playing one highlighted. Tapping a row plays that episode.
struct EpisodesPanel: View {
    let queue: [ContentRepository.PlayItem]
    let currentIndex: Int
    let onPick: (Int) -> Void
    let onClose: () -> Void

    @State private var season: Int = 0

    private var seasons: [Int] { Array(Set(queue.map(\.season))).sorted() }
    private var rows: [(index: Int, item: ContentRepository.PlayItem)] {
        queue.enumerated().filter { $0.element.season == season }.map { (index: $0.offset, item: $0.element) }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Tap outside the panel to close it.
            Color.black.opacity(0.35).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(tr("Episodes")).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                if seasons.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(seasons, id: \.self) { s in
                                Button { Haptics.select(); season = s } label: {
                                    Text(s <= 0 ? tr("All") : "S\(s)")
                                        .font(.system(size: 15, weight: season == s ? .bold : .medium))
                                        .foregroundStyle(season == s ? .white : Color.textSecondary)
                                        .padding(.horizontal, 16).frame(height: 36)
                                        .background(season == s ? Color.hotRed : Color.white.opacity(0.10), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(rows, id: \.index) { row in episodeRow(row.index, row.item).id(row.index) }
                        }
                        .padding(.bottom, 12)
                    }
                    .onAppear { proxy.scrollTo(currentIndex, anchor: .center) }
                }
            }
            .padding(.horizontal, 16).padding(.top, 16)
            .frame(width: 330)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color(hex: 0x141417).opacity(0.97).ignoresSafeArea())
        }
        .onAppear {
            season = queue.indices.contains(currentIndex) ? queue[currentIndex].season : (seasons.first ?? 0)
        }
    }

    private func episodeRow(_ i: Int, _ ep: ContentRepository.PlayItem) -> some View {
        let current = i == currentIndex
        return Button { Haptics.tap(); onPick(i) } label: {
            HStack(spacing: 14) {
                Text(ep.episodeNum > 0 ? "E\(ep.episodeNum)" : "\(i + 1)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(current ? Color.hotRed : .white)
                    .frame(width: 40, alignment: .leading)
                Text(ep.title).font(.system(size: 15, weight: current ? .bold : .regular))
                    .foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 0)
                if current {
                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 12)).foregroundStyle(Color.hotRed)
                }
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(current ? Color.hotRed.opacity(0.22) : Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
