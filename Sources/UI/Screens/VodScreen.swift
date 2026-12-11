import SwiftUI

private enum SortMode: String, CaseIterable {
    case recent = "Recently added"
    case nameAsc = "A – Z"
    case nameDesc = "Z – A"
    case yearDesc = "Year (newest)"
}

/// The VOD grid used within Home for Movies and Series. Category cards → poster
/// grid, with search + sort. Mirrors Android `VodScreen`.
struct VodScreen: View {
    let items: [VodItem]
    let categories: [Category]
    let unitLabel: String  // "movies" | "series"
    let onClick: (VodItem) -> Void
    /// Continue Watching tap (resume on top of the title's page).
    var onResume: (HistoryItem) -> Void = { _ in }

    @State private var continueItems: [HistoryItem] = []

    private func reloadContinue() {
        let kind: MediaKind = unitLabel == "movies" ? .movie : .series
        continueItems = HistoryStore.recent().filter { $0.kind == kind && $0.playlistId == ContentRepository.currentPlaylistId }
    }

    @State private var query = ""
    /// `query` after a short pause in typing — big catalogs (60k+) are only
    /// filtered once the user stops, not on every letter.
    @State private var debouncedQuery = ""
    @State private var openCat: Category?
    @State private var unlocked: Set<String> = []
    @State private var pendingCat: Category?
    @State private var sort: SortMode = .recent
    @State private var searchOpen = false

    private var unit: String { tr(unitLabel.prefix(1).uppercased() + String(unitLabel.dropFirst())) }
    private let allId = "__all__"

    // Built ONCE from `items` (not per render / per card) so a 20k+ catalog
    // doesn't get rescanned on every keystroke or while scrolling.
    @State private var counts: [String: Int] = [:]
    @State private var catPosters: [String: [String]] = [:]

    private func rebuildIndexes() {
        var c: [String: Int] = [:]
        var posters: [String: [String]] = [:]
        var all: [String] = []
        for it in items {
            let g = it.group?.nonBlank ?? UNCATEGORIZED
            c[g, default: 0] += 1
            if let p = it.poster?.nonBlank {
                if (posters[g]?.count ?? 0) < 3 { posters[g, default: []].append(p) }
                if all.count < 3 { all.append(p) }
            }
        }
        posters[allId] = all
        counts = c
        catPosters = posters
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button { searchOpen.toggle(); if !searchOpen { query = "" } } label: {
                    // Full 44×44 hit area so the search button is easy to hit and
                    // clearly separated from the back arrow on the row below.
                    Image(systemName: "magnifyingglass").foregroundStyle(.white)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Text(searchOpen ? "\(tr("Search")) \(unit)" : unit).font(.headline).foregroundStyle(.white)
                Spacer()
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            if searchOpen {
                SearchField(query: $query, hint: "\(tr("Search")) \(unit)").padding(.horizontal, 12).padding(.vertical, 4)
            }

            if !debouncedQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                let results = sortItems(items.filter { $0.name.range(of: debouncedQuery, options: .caseInsensitive) != nil })
                header("\(tr("Results")) (\(results.count))", back: nil)
                posterGrid(results)
            } else if let cat = openCat {
                let base = cat.id == allId ? items : items.filter { ($0.group?.nonBlank ?? UNCATEGORIZED) == cat.id }
                let list = sortItems(base)
                header("\(prettyCategory(cat.name)) (\(list.count))", back: { openCat = nil })
                posterGrid(list)
            } else {
                categoryGrid
            }
        }
        // Transparent — the parent HomeScreen supplies the branded backdrop.
        .appDialog(item: $pendingCat) { cat in
            PinDialog(onDismiss: { pendingCat = nil }, onSuccess: { unlocked.insert(cat.id); openCat = cat; pendingCat = nil })
        }
        .onAppear { if counts.isEmpty { rebuildIndexes() }; reloadContinue() }
        .task(id: query) {
            if query.isEmpty { debouncedQuery = ""; return }
            try? await Task.sleep(nanoseconds: 350_000_000)
            if !Task.isCancelled { debouncedQuery = query }
        }
        .onChange(of: items.count) { _ in rebuildIndexes() }
    }

    private func header(_ title: String, back: (() -> Void)?) -> some View {
        HStack(spacing: 4) {
            if let back {
                Button(action: back) {
                    // Full 44×44 hit area, directly below the search button but far
                    // enough from it that the two never get mixed up on tap.
                    Image(systemName: "arrow.left").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
            }
            Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                .padding(.leading, back == nil ? 4 : 0)
            Spacer()
            Menu {
                ForEach(SortMode.allCases, id: \.self) { m in Button(m.rawValue) { sort = m } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 15, weight: .semibold))
                    Text(tr(sort.rawValue)).font(.system(size: 13, weight: .medium))
                }
                    .foregroundStyle(Color.textSecondary)
                    .frame(height: 44).contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
    }

    private func posterGrid(_ list: [VodItem]) -> some View {
        Group {
            if list.isEmpty {
                EmptyStateView(tr("Nothing here."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 14)], alignment: .leading, spacing: 16) {
                        ForEach(list) { item in PosterCard(item: item) { onClick(item) } }
                    }
                    .padding(14)
                }
            }
        }
    }

    private var categoryGrid: some View {
        let shown = categories.filter { (counts[$0.id] ?? 0) > 0 }
        // Column count scales with the available width: 4 on iPhone, more on the
        // wider iPad — each category still a clearly separated framed card. Never
        // fewer than 4 so the iPhone layout is unchanged.
        return GeometryReader { geo in
            // 3 columns on the narrow SE so the poster fan isn't squeezed.
            let columnCount = max(geo.size.width < 600 ? 3 : 4, Int(geo.size.width / 210))
            let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: columnCount)
            ScrollView {
                if !continueItems.isEmpty {
                    // APK: Continue Watching on top, a hairline, then "Categories".
                    VStack(alignment: .leading, spacing: 0) {
                        sectionHeader(tr("Continue Watching"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(continueItems) { h in continuePoster(h) }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 6)
                        }
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                            .padding(.horizontal, 14).padding(.top, 10)
                        sectionHeader(tr("Categories"))
                    }
                }
                LazyVGrid(columns: columns, spacing: 14) {
                    categoryCard("\(tr("All")) \(unit)", items.count, index: 0, catId: allId) {
                        openCat = Category(id: allId, name: "\(tr("All")) \(unit)")
                    }
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, cat in
                        categoryCard(cat.name, counts[cat.id] ?? 0, index: i + 1, catId: cat.id) { openTapped(cat) }
                    }
                }
                .padding(14)
            }
        }
    }

    /// APK `CategoryCard`: a flat surface card with a poster "fan" — three covers
    /// overlapping on a soft red glow (sides tilted ±6°, centre in front), then the
    /// name and a red count pill.
    private func categoryCard(_ name: String, _ count: Int, index: Int, catId: String, action: @escaping () -> Void) -> some View {
        let accent: Color = index % 2 == 0 ? .hotRed : .hotOrange
        let posters = catPosters[catId] ?? []
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    RadialGradient(colors: [accent.opacity(0.20), .clear], center: .center, startRadius: 0, endRadius: 90)
                    fanPoster(posters, 1, dx: -44)
                    fanPoster(posters, 2, dx: 44)
                    fanPoster(posters, 0, dx: 0)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                // "MULTI - NETFLIX SERIES" → [MULTI] NETFLIX SERIES (APK).
                let shown = DisplayTitle.of(prettyCategory(name))
                HStack(spacing: 6) {
                    if let tag = shown.tag { LangTagChip(tag: tag) }
                    Text(shown.title).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                }
                .padding(.top, 6)
                Text("\(count) \(unit)")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(accent)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(accent.opacity(0.14), in: Capsule())
                    .padding(.top, 4)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.darkSurface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ title: String) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(LinearGradient(colors: [Color.hotRedFocus, Color.hotRed], startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 20)
            Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
    }

    /// APK `ContinuePoster`: poster with a progress bar, the title, then "59 min left".
    private func continuePoster(_ h: HistoryItem) -> some View {
        let progress = ResumeStore.progress(h.streamId)
        let dur = ResumeStore.duration(h.streamId), pos = ResumeStore.position(h.streamId)
        let leftMin: Int64 = (dur > 0 && pos > 0) ? max((dur - pos) / 60_000, 1) : 0
        let left: String? = leftMin <= 0 ? nil : (leftMin >= 60 ? "\(leftMin / 60)h \(leftMin % 60)m \(tr("left"))" : "\(leftMin) \(tr("min left"))")
        let shown = DisplayTitle.of(h.parentName.isEmpty ? h.name : h.parentName)
        return Button { onResume(h) } label: {
            VStack(alignment: .leading, spacing: 3) {
                ZStack(alignment: .bottom) {
                    RemoteImage(url: h.poster, contentMode: .fill, maxPixel: 200) {
                        ZStack { Color.darkSurface2; Text(String(shown.title.prefix(1)).uppercased()).font(.title.bold()).foregroundStyle(.white) }
                    }
                    .frame(width: 118, height: 177).clipped()
                    if progress > 0 {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.25))
                                Capsule().fill(Color.hotRed).frame(width: g.size.width * progress)
                            }
                        }
                        .frame(height: 4).padding(.horizontal, 8).padding(.bottom, 8)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let tag = shown.tag { LangTagChip(tag: tag, size: 10).padding(6) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
                Text(shown.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.textSecondary)
                    .lineLimit(1).frame(width: 118, alignment: .leading).padding(.top, 4)
                if let left {
                    Text(left).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.hotRed)
                }
            }
        }
        .buttonStyle(.plain)
        .continueContextMenu(h) { reloadContinue() }
    }

    @ViewBuilder
    private func fanPoster(_ posters: [String], _ i: Int, dx: CGFloat) -> some View {
        let centre = i == 0
        let url: String? = i < posters.count ? posters[i] : nil
        ZStack {
            Color.darkBg
            if let url = url, !url.isEmpty {
                RemoteImage(url: url, contentMode: .fill, maxPixel: 160)
            }
        }
        .frame(width: centre ? 66 : 58, height: centre ? 98 : 86)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .shadow(color: .black.opacity(0.55), radius: centre ? 8 : 3, x: 0, y: centre ? 4 : 2)
        .rotationEffect(.degrees(centre ? 0 : (dx < 0 ? -6 : 6)))
        .offset(x: dx, y: centre ? 0 : 6)
    }

    private func openTapped(_ cat: Category) {
        if isLockedCategory(cat.name) && !unlocked.contains(cat.id) { pendingCat = cat } else { openCat = cat }
    }

    private func sortItems(_ list: [VodItem]) -> [VodItem] {
        switch sort {
        case .recent: return list
        case .nameAsc: return list.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case .nameDesc: return list.sorted { $0.name.lowercased() > $1.name.lowercased() }
        case .yearDesc: return list.sorted { parseYear($0.name) > parseYear($1.name) }
        }
    }

    private func parseYear(_ name: String) -> Int {
        if let r = name.range(of: "(19|20)\\d{2}", options: .regularExpression) { return Int(name[r]) ?? 0 }
        return 0
    }
}
