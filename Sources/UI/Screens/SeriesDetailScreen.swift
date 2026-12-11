import SwiftUI

/// Series detail: TMDB header, overview, season picker, Watch Later (below the
/// season selector), and the episode list. Mirrors Android `SeriesDetailScreen`.
struct SeriesDetailScreen: View {
    let seriesId: String
    let title: String
    let onBack: () -> Void
    let onPlay: (String, String, String) -> Void

    @EnvironmentObject var repo: ContentRepository
    @State private var episodes: [Episode]?
    @State private var info: TmdbInfo?
    @State private var season: Int?
    @State private var saved = false

    private var seasons: [Int] { Array(Set((episodes ?? []).map { $0.season })).sorted() }
    private var selected: Int { season ?? seasons.first ?? 0 }
    private var epsForSeason: [Episode] {
        (episodes ?? []).filter { $0.season == selected }.sorted { $0.episodeNum < $1.episodeNum }
    }
    private var allOrdered: [Episode] {
        (episodes ?? []).sorted { ($0.season, $0.episodeNum) < ($1.season, $1.episodeNum) }
    }

    var body: some View {
        // APK layout: info column on the left (art, title, chips, story, actions,
        // cast) and the episode cards in their own scrolling column on the right.
        GeometryReader { geo in
            HStack(alignment: .top, spacing: 16) {
                infoColumn
                    .frame(width: max(geo.size.width * 0.40, 300))
                episodesColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 16)
        }
        .brandBackground()
        .task {
            saved = WatchLaterStore.contains(.series, seriesId)
            episodes = await repo.xtream?.getEpisodes(seriesId: seriesId) ?? []
            info = await TmdbClient.fetch(title: title, series: true)
            if season == nil { season = seasons.first }
        }
    }

    private var infoColumn: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "arrow.left").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 40, height: 40, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(
                        RemoteImage(url: info?.backdrop ?? info?.poster, contentMode: .fill, maxPixel: 900) {
                            ZStack { Color.darkSurface2; Image(systemName: "film.stack").font(.largeTitle).foregroundStyle(Color.textSecondary.opacity(0.4)) }
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))

                Text(title).font(.system(size: 22, weight: .heavy)).foregroundStyle(.white).lineLimit(3)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let r = info?.rating, r > 0 {
                            chip(Text("★ \(String(format: "%.1f", r))").foregroundColor(Color(hex: 0x22C58B)))
                        }
                        if let y = info?.year, !y.isEmpty { chip(Text(y).foregroundColor(Color.textSecondary)) }
                        if !seasons.isEmpty {
                            chip(Text("\(seasons.count) \(seasons.count == 1 ? tr("Season") : tr("Seasons"))").foregroundColor(.white), strong: true)
                        }
                        ForEach((info?.genres ?? []).prefix(3), id: \.self) { g in chip(Text(g).foregroundColor(.white)) }
                    }
                }

                if let o = info?.overview, !o.isEmpty {
                    Text(o).font(.system(size: 14)).foregroundStyle(.white.opacity(0.92)).lineLimit(6)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        if !seasons.isEmpty {
                            Menu {
                                ForEach(seasons, id: \.self) { s in Button(seasonLabel(s)) { season = s } }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(seasonLabel(selected)).font(.system(size: 15, weight: .bold))
                                    Image(systemName: "arrowtriangle.down.fill").font(.system(size: 10))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18).frame(height: 44)
                                .background(Color(hex: 0x1C1C20), in: Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                            }
                        }
                        if let key = info?.trailerKey {
                            Button { SupportLinks.open("https://www.youtube.com/watch?v=\(key)") } label: {
                                actionPill("film", tr("Trailer"))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            Haptics.success(); saved = WatchLaterStore.toggle(WatchLaterItem(kind: .series, streamId: seriesId, name: title, poster: info?.poster, url: "", group: nil))
                        } label: {
                            actionPill(saved ? "checkmark.circle.fill" : "clock.fill", saved ? tr("Saved") : tr("Watch Later"))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let cast = info?.cast, !cast.isEmpty {
                    Text(tr("Cast")).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).padding(.top, 6)
                    CastStrip(cast: cast)
                }
            }
            .padding(.bottom, 20)
        }
    }

    @ViewBuilder
    private var episodesColumn: some View {
        if episodes == nil {
            ProgressView().tint(.hotRed).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if (episodes ?? []).isEmpty {
            Text(tr("No episodes found.")).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    ForEach(epsForSeason) { ep in episodeRow(ep) }
                }
                .padding(.top, 12).padding(.bottom, 20)
            }
        }
    }

    private func chip(_ text: Text, strong: Bool = false) -> some View {
        text.font(.system(size: 13, weight: strong ? .bold : .semibold))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Color.white.opacity(0.04), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(strong ? 0.6 : 0.16), lineWidth: strong ? 1.5 : 1))
    }

    private func actionPill(_ icon: String, _ label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
            Text(label).font(.system(size: 15, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).frame(height: 44)
        .background(Color(hex: 0x1C1C20), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    /// APK episode card: 16:9 still with an "E1" badge, then the episode title.
    private func episodeRow(_ ep: Episode) -> some View {
        Button { playFromQueue(ep) } label: {
            HStack(spacing: 16) {
                ZStack(alignment: .topLeading) {
                    RemoteImage(url: ep.cover.nonBlank ?? info?.backdrop, contentMode: .fill, maxPixel: 260) {
                        ZStack { Color.darkSurface2; Image(systemName: "play.fill").foregroundStyle(Color.hotRed) }
                    }
                    .frame(width: 150, height: 84).clipped()
                    if ep.episodeNum > 0 {
                        Text("E\(ep.episodeNum)").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(ep.title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                    if !ep.plot.isEmpty {
                        Text(ep.plot).font(.system(size: 12)).foregroundStyle(Color.textSecondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x16161A).opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func playFromQueue(_ ep: Episode) {
        let queue = allOrdered.map { ContentRepository.PlayItem(id: $0.id, title: $0.title, url: $0.url, season: $0.season, episodeNum: $0.episodeNum) }
        repo.setSeriesQueue(queue, index: allOrdered.firstIndex { $0.id == ep.id } ?? 0)
        HistoryStore.currentSeries = (id: seriesId, name: title, poster: info?.poster)
        HistoryStore.record(HistoryStore.episode(id: ep.id, title: ep.title, url: ep.url))
        onPlay(ep.url, ep.title, ep.id)
    }

    private func seasonLabel(_ s: Int) -> String { s <= 0 ? "All episodes" : "Season \(s)" }
}
