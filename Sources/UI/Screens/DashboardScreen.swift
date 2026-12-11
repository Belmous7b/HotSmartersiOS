import SwiftUI

/// The home hub CONTENT (featured hero + Continue Watching + Latest added). It has
/// no navigation rail of its own — it's hosted by `HomeScreen`, which supplies the
/// single shared `SideRail`, so Home / Live / Movies / Series all share one bar.
struct DashboardContent: View {
    let onSearch: () -> Void
    let onAccount: () -> Void
    let onSettings: () -> Void
    let onPlay: (String, String, String) -> Void
    let onOpenMovie: (VodItem) -> Void
    /// Continue Watching tap: reopen the title's page and resume the player on top.
    var onResume: (HistoryItem) -> Void = { _ in }
    /// Unread notifications (red dot on the header bell) + opening them.
    var unread: Int = 0
    var onAlerts: () -> Void = {}
    var onSupport: () -> Void = {}
    @Environment(\.screenSize) private var screen

    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var activation: ActivationStore

    @State private var continueItems: [(item: HistoryItem, progress: Double)] = []
    @State private var featured: VodItem?
    @State private var featuredInfo: TmdbInfo?
    /// Hero carousel (APK): up to 6 featured titles that rotate automatically.
    @State private var slides: [(item: VodItem, info: TmdbInfo?)] = []
    @State private var slideIndex = 0

    /// "Latest added" (movies, no sports) and the hero pool (movies + series, no
    /// sports) — built once per catalog change, never per frame (the row animates).
    @State private var newVod: [VodItem] = []
    @State private var heroPool: [VodItem] = []

    private func rebuildLists() {
        let sportsIds = Set((repo.movieCategories + repo.seriesCategories)
            .filter { SportsFilter.isSportsCategory($0.name) }.map(\.id))
        var groupCache: [String: Bool] = [:]
        func ok(_ v: VodItem) -> Bool {
            let g = v.group ?? ""
            let sportsGroup: Bool
            if let c = groupCache[g] { sportsGroup = c }
            else { sportsGroup = sportsIds.contains(g) || SportsFilter.isSportsCategory(g); groupCache[g] = sportsGroup }  // M3U: group = name
            return !sportsGroup && !SportsFilter.isSportsTitle(v.name)
        }
        // Stop as soon as we have enough — catalogs can hold 60k+ titles.
        var latest: [VodItem] = []
        for v in repo.movies where !(v.poster ?? "").isEmpty && ok(v) {
            latest.append(v); if latest.count >= 40 { break }
        }
        if latest.isEmpty {
            for v in repo.movies where ok(v) { latest.append(v); if latest.count >= 20 { break } }
        }
        var shows: [VodItem] = []
        for v in repo.series where !(v.poster ?? "").isEmpty && ok(v) {
            shows.append(v); if shows.count >= 40 { break }
        }
        newVod = Array(latest.prefix(20))
        heroPool = (latest + shows).shuffled()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                hero
                if !repo.isBuiltInDemo && (repo.demoLive || repo.demoMovies || repo.demoSeries) {
                    DemoBanner()
                }
                // APK order: Latest added first, Continue Watching under it.
                section(tr("Latest added")) {
                    if newVod.isEmpty {
                        Text(tr("Connect a playlist to see movies.")).font(.footnote)
                            .foregroundStyle(Color.textSecondary).padding(.leading, 16)
                    } else {
                        AutoSlideRow(items: newVod, itemWidth: 112, spacing: 12, height: 196) { item in
                            newVodCard(item)
                        }
                    }
                }
                if !continueItems.isEmpty {
                    section(tr("Continue Watching")) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(continueItems, id: \.item.id) { entry in
                                    continueCard(entry.item, entry.progress)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                Spacer().frame(height: 16)
            }
        }
        .frame(maxWidth: .infinity)
        // Transparent — the parent HomeScreen supplies the branded backdrop.
        .task {
            reloadContinue()
            rebuildLists()
            await loadFeatured()
        }
        .onChange(of: repo.movies.count) { _ in rebuildLists() }
        .onChange(of: repo.movieCategories.count) { _ in rebuildLists() }
        .task(id: slides.count) {
            // Auto-advance the hero every 8 s while Home is visible.
            guard slides.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if Task.isCancelled { break }
                showSlide((slideIndex + 1) % slides.count)
            }
        }
    }

    private func showSlide(_ i: Int) {
        guard slides.indices.contains(i) else { return }
        withAnimation(.easeInOut(duration: 0.6)) {
            slideIndex = i
            featured = slides[i].item
            featuredInfo = slides[i].info
        }
    }

    /// "EN - Title (2026)" → ("EN", "Title (2026)"): the language prefix becomes a chip.
    private func splitTag(_ name: String) -> (tag: String?, title: String) {
        let d = DisplayTitle.of(name)
        return (d.tag, d.title)
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            let bg = featuredInfo?.backdrop ?? featuredInfo?.poster ?? featured?.poster
            RemoteImage(url: bg, contentMode: .fill, maxPixel: 1400) { LinearGradient.brandPanel }
                .frame(height: 236).frame(maxWidth: .infinity).clipped()
                .id(bg ?? "")
                .transition(.opacity)
            LinearGradient(colors: [.clear, .darkBg], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.darkBg.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing)

            VStack(alignment: .trailing) {
                HStack {
                    Spacer()
                    headerPill
                }
                .padding(.top, 12).padding(.trailing, 16)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 4) {
                // Meta as small glass chips: ★ rating · year · genres (APK order/style).
                HStack(spacing: 8) {
                    if let tag = splitTag(featured?.name ?? "").tag {
                        Text(tag).font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.hotRed.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    if let r = featuredInfo?.rating, r > 0 {
                        heroChip("★ \(String(format: "%.1f", r))", Color(hex: 0xF1C40F))
                    }
                    if let y = featuredInfo?.year, !y.isEmpty {
                        heroChip(y, .white)
                    }
                    if let info = featuredInfo, !info.genres.isEmpty {
                        Text(info.genres.prefix(2).joined(separator: " · "))
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(Color.hotRed).lineLimit(1)
                    }
                }
                .padding(.bottom, 4)
                Text(featured.map { splitTag($0.name).title } ?? "Welcome").font(.system(size: 24, weight: .black)).foregroundStyle(.white).lineLimit(2)
                if let o = featuredInfo?.overview, !o.isEmpty {
                    Text(o).font(.system(size: 12)).foregroundStyle(Color.textSecondary).lineLimit(screen.isShort ? 2 : 3)
                        .padding(.top, 4)
                        .layoutPriority(-1)   // the story gives way first when space is tight
                }
                if let item = featured {
                    Button { onOpenMovie(item) } label: {
                        HStack { Image(systemName: "play.fill"); Text("  " + tr("Play")).fontWeight(.bold) }
                            .foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 8)
                            .background(Color.hotRed).clipShape(Capsule())
                    }
                    .padding(.top, 10)
                }
            }
            // Never runs up under the header pill: the block lives below a reserved
            // top band and trims its text to fit (SE / mini included).
            .frame(maxWidth: 420, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.top, 56)
            .padding(.leading, 24).padding(.bottom, 16).padding(.trailing, 16)

            // Carousel position: short pills, the current one long + crimson (APK).
            if slides.count > 1 {
                HStack(spacing: 6) {
                    ForEach(slides.indices, id: \.self) { i in
                        Capsule().fill(i == slideIndex ? Color.hotRed : Color.white.opacity(0.32))
                            .frame(width: i == slideIndex ? 26 : 6, height: 4)
                            .onTapGesture { showSlide(i) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 20).padding(.bottom, 22)
            }
        }
        .frame(height: 236)
    }

    /// APK header: ONE dark glass capsule holding the playlist status, a hairline,
    /// Refresh, a labelled Search pill, Settings and Account.
    private var headerPill: some View {
        HStack(spacing: 2) {
            if !repo.sourceLabel.isEmpty {
                // Hug the name (no fixed-width slot → no empty gap); very long names
                // are shortened instead of stretching the pill.
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: 0x22C58B)).frame(width: 7, height: 7)
                    Text(repo.sourceLabel.count > 16 ? String(repo.sourceLabel.prefix(15)) + "…" : repo.sourceLabel)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white).lineLimit(1).fixedSize()
                }
                .padding(.leading, 10).padding(.trailing, 6)
                Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1, height: 18)
                    .padding(.horizontal, 2)
            }
            headerIcon("arrow.clockwise") { Task { await refreshAll() } }
            Button(action: onSearch) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold))
                    // Icon-only on narrow phones (SE) so the whole pill fits.
                    if !screen.isNarrow {
                        Text(tr("Search")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .foregroundStyle(.white)
                .padding(.leading, screen.isNarrow ? 10 : 12).padding(.trailing, screen.isNarrow ? 10 : 14)
                .frame(height: 34)
                .fixedSize()
                .background(Color.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
            headerIcon("headphones", action: onSupport)
            Button(action: onAlerts) {
                Image(systemName: "bell.fill").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 34, height: 34)
                    .overlay(alignment: .topTrailing) {
                        if unread > 0 {
                            Circle().fill(Color.hotRed).frame(width: 9, height: 9)
                                .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1.5))
                                .offset(x: -5, y: 5)
                        }
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            headerIcon("gearshape.fill", action: onSettings)
            headerIcon("person.crop.circle.fill", action: onAccount)
        }
        .padding(3)
        .fixedSize()
        .background(Color.black.opacity(0.45), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func headerIcon(_ system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white).frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func heroChip(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold)).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 2).fill(Color.hotRed).frame(width: 4, height: 18)
                Text(title).font(.headline).foregroundStyle(.white)
            }
            .padding(.leading, 16)
            content()
        }
        .padding(.vertical, 10)
    }

    private func continueCard(_ item: HistoryItem, _ progress: Double) -> some View {
        Button { onResume(item) } label: {
            VStack(alignment: .leading, spacing: 3) {
                ZStack(alignment: .bottomLeading) {
                    RemoteImage(url: item.poster, contentMode: item.kind == .live ? .fit : .fill, maxPixel: 240) {
                        ZStack { Color.darkSurface2; Text(String(item.name.prefix(1)).uppercased()).foregroundStyle(.white) }
                    }
                    .frame(width: item.kind == .live ? 210 : 100, height: 150).clipped()
                    if progress > 0 && item.kind != .live {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Color.black.opacity(0.5)
                                Color.hotRed.frame(width: geo.size.width * progress)
                            }
                        }
                        .frame(height: 4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(DisplayTitle.of(item.parentName.isEmpty ? item.name : item.parentName).title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    .frame(width: item.kind == .live ? 210 : 100, alignment: .leading)
                if !item.parentName.isEmpty {
                    Text(item.name).font(.system(size: 10)).foregroundStyle(Color.textSecondary).lineLimit(1)
                        .frame(width: 100, alignment: .leading)
                }
            }
        }
        .buttonStyle(.plain)
        .continueContextMenu(item) { reloadContinue() }
    }

    private func newVodCard(_ item: VodItem) -> some View {
        Button { onOpenMovie(item) } label: {
            VStack(alignment: .leading, spacing: 3) {
                RemoteImage(url: item.poster, contentMode: .fill, maxPixel: 180) {
                    ZStack { Color.darkSurface2; Text(String(item.name.prefix(1)).uppercased()).foregroundStyle(.white) }
                }
                .frame(width: 112, height: 168).clipped()
                .overlay(alignment: .topTrailing) { RatingBadge(rating: item.rating).padding(5) }
                .overlay(alignment: .topLeading) {
                    if let tag = DisplayTitle.of(item.name).tag { LangTagChip(tag: tag, size: 10).padding(5) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(DisplayTitle.of(item.name).title).font(.system(size: 12)).foregroundStyle(Color.textSecondary).lineLimit(1).frame(width: 112, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .vodContextMenu(item)
    }

    private func reloadContinue() {
        // Movies and series only — live channels don't belong in Continue Watching.
        let recent = HistoryStore.recent().filter { $0.playlistId == repo.currentId && $0.kind != .live }
        continueItems = recent.map { ($0, ResumeStore.progress($0.streamId)) }
    }

    private func loadFeatured() async {
        let candidates = heroPool.isEmpty ? newVod : heroPool
        if candidates.isEmpty { featured = nil; featuredInfo = nil; slides = []; return }
        var picked: [(item: VodItem, info: TmdbInfo?)] = []
        for c in candidates.prefix(24) {
            if picked.count >= 6 { break }
            if let info = await TmdbClient.fetch(title: c.name, series: c.type == .series),
               !(info.backdrop ?? "").isEmpty, !info.overview.isEmpty {
                picked.append((item: c, info: Optional(info)))
                if picked.count == 1 { featured = c; featuredInfo = info }   // show the first one right away
            }
        }
        if picked.isEmpty, let first = candidates.first {
            let firstInfo: TmdbInfo? = await TmdbClient.fetch(title: first.name, series: first.type == .series)
            picked = [(item: first, info: firstInfo)]
        }
        slides = picked
        slideIndex = 0
        featured = picked.first?.item
        featuredInfo = picked.first?.info
    }

    private func refreshAll() async {
        await activation.refresh()
        await repo.refresh()
        reloadContinue()
        await loadFeatured()
    }
}
