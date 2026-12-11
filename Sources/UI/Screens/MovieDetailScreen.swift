import SwiftUI

/// Movie detail: TMDB backdrop header, title/year/rating/genres, Play / Trailer /
/// Watch Later, overview. Mirrors Android `MovieDetailScreen`.
struct MovieDetailScreen: View {
    let onBack: () -> Void
    let onPlay: (String, String, String) -> Void

    @EnvironmentObject var repo: ContentRepository
    @State private var info: TmdbInfo?
    @State private var loading = true
    @State private var saved = false
    @Environment(\.screenSize) private var screen
    /// Backdrop height: 260 on big phones, smaller on SE / mini so Play stays visible.
    private var headerH: CGFloat { (screen.height * 0.62).clamped(170, 260) }

    private var item: VodItem? { repo.detailItem }

    var body: some View {
        VStack(spacing: 0) {
            ApkTopBar(title: item?.name ?? "", onBack: onBack)
            if let item {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ZStack(alignment: .bottom) {
                            RemoteImage(url: info?.backdrop ?? info?.poster ?? item.poster, contentMode: .fill, maxPixel: 1200) { Color.darkSurface2 }
                                .frame(height: headerH).frame(maxWidth: .infinity).clipped()
                            LinearGradient(colors: [.clear, .darkBg.opacity(0.35), .darkBg], startPoint: .top, endPoint: .bottom)
                                .frame(height: headerH)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.name).font(.system(size: 28, weight: .heavy)).foregroundStyle(.white)
                            Spacer().frame(height: 6)
                            HStack(spacing: 10) {
                                if let r = info?.rating, r > 0 {
                                    metaChip(Text("★ ").foregroundColor(Color(hex: 0xF1C40F)) + Text(String(format: "%.1f", r)).foregroundColor(Color(hex: 0xF1C40F)))
                                }
                                if let y = info?.year, !y.isEmpty { metaChip(Text(y).foregroundColor(Color.textSecondary)) }
                            }
                            if let genres = info?.genres, !genres.isEmpty {
                                HStack(spacing: 10) {
                                    ForEach(genres.prefix(3), id: \.self) { g in metaChip(Text(g).foregroundColor(.white)) }
                                }
                                .padding(.top, 10)
                            }
                            Spacer().frame(height: 16)
                            HStack(spacing: 12) {
                                Button {
                                    repo.clearQueue()
                                    HistoryStore.record(HistoryItem(kind: .movie, streamId: item.id, name: item.name, poster: item.poster, url: item.url, group: item.group))
                                    onPlay(item.url, item.name, item.id)
                                } label: {
                                    Label(tr("Play"), systemImage: "play.fill").fontWeight(.bold).foregroundStyle(.white)
                                        .padding(.horizontal, 24).frame(height: 48).background(Color.hotRed).clipShape(Capsule()).glow()
                                }
                                if let key = info?.trailerKey {
                                    Button { SupportLinks.open("https://www.youtube.com/watch?v=\(key)") } label: {
                                        Label(tr("Trailer"), systemImage: "film").fontWeight(.semibold).foregroundStyle(.white)
                                            .padding(.horizontal, 20).frame(height: 48)
                                            .background(Color(hex: 0x1C1C20), in: Capsule())
                                            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                                    }
                                }
                                Button {
                                    Haptics.success(); saved = WatchLaterStore.toggle(WatchLaterItem(kind: .movie, streamId: item.id, name: item.name, poster: item.poster, url: item.url, group: item.group))
                                } label: {
                                    Label(saved ? tr("Saved") : tr("Watch Later"), systemImage: saved ? "checkmark.circle.fill" : "clock.fill")
                                        .fontWeight(.semibold).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 48)
                                        .background(Color(hex: 0x1C1C20), in: Capsule())
                                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                                }
                            }
                            Spacer().frame(height: 16)
                            if loading { ProgressView().tint(.hotRed) }
                            else if let o = info?.overview, !o.isEmpty { Text(o).foregroundStyle(.white) }
                            else { Text("No extra details found for this title.").font(.footnote).foregroundStyle(Color.textSecondary) }

                            if let cast = info?.cast, !cast.isEmpty {
                                Spacer().frame(height: 22)
                                CastStrip(cast: cast)
                            }
                        }
                        .padding(16)
                    }
                }
            } else {
                EmptyStateView("Not available.")
            }
        }
        .brandBackground()
        .task {
            if let item {
                saved = WatchLaterStore.contains(.movie, item.id)
                info = await TmdbClient.fetch(title: item.name, series: item.type == .series)
            }
            loading = false
        }
    }

    /// APK meta chip: dark capsule with a hairline rim.
    private func metaChip(_ text: Text) -> some View {
        text.font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color.white.opacity(0.04), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
    }
}
