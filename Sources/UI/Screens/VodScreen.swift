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

    @State private var query = ""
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

            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                let results = sortItems(items.filter { $0.name.range(of: query, options: .caseInsensitive) != nil })
                header("\(tr("Results")) (\(results.count))", back: nil)
                posterGrid(results)
            } else if let cat = openCat {
                let base = cat.id == allId ? items : items.filter { ($0.group?.nonBlank ?? UNCATEGORIZED) == cat.id }
                let list = sortItems(base)
                header("\(cat.name) (\(list.count))", back: { openCat = nil })
                posterGrid(list)
            } else {
                categoryGrid
            }
        }
        .background(Color.darkBg)
        .appDialog(item: $pendingCat) { cat in
            PinDialog(onDismiss: { pendingCat = nil }, onSuccess: { unlocked.insert(cat.id); openCat = cat; pendingCat = nil })
        }
        .onAppear { if counts.isEmpty { rebuildIndexes() } }
        .onChange(of: items.count) { _ in rebuildIndexes() }
    }

    private func header(_ title: String, back: (() -> Void)?) -> some View {
        HStack(spacing: 4) {
            if let back {
                Button(action: back) {
                    // Full 44×44 hit area, directly below the search button but far
                    // enough from it that the two never get mixed up on tap.
                    Image(systemName: "arrow.left").foregroundStyle(.white)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
            }
            Text(title).fontWeight(.bold).foregroundStyle(.white).padding(.leading, back == nil ? 4 : 0)
            Spacer()
            Menu {
                ForEach(SortMode.allCases, id: \.self) { m in Button(m.rawValue) { sort = m } }
            } label: {
                HStack(spacing: 4) { Image(systemName: "arrow.up.arrow.down"); Text(sort.rawValue).font(.caption) }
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
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                            PosterCard(item: item) { onClick(item) }
                                .onAppear { prefetchAhead(list, from: idx) }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    /// Warm the next few posters' covers so they're decoded before you scroll to
    /// them — makes the grid feel like it loads instantly. PosterCard decodes at
    /// 180pt, so prefetch at the same target.
    private func prefetchAhead(_ list: [VodItem], from idx: Int) {
        let upper = min(idx + 13, list.count)
        guard idx + 1 < upper else { return }
        let urls = list[(idx + 1)..<upper].compactMap { $0.poster?.nonBlank }
        RemoteImageModel.prefetch(urls: urls, targetPixels: 180 * UIScreen.main.scale)
    }

    private var categoryGrid: some View {
        let shown = categories.filter { (counts[$0.id] ?? 0) > 0 }
        // Fixed 4-column grid with a modest gap on both axes — each category stays a
        // clearly separated framed card (border + shadow), just closer together.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)
        return ScrollView {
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

    private func categoryCard(_ name: String, _ count: Int, index: Int, catId: String, action: @escaping () -> Void) -> some View {
        let accent: Color = index % 2 == 0 ? .hotRed : .hotOrange
        let posters = catPosters[catId] ?? []
        let fallbackIcon = unitLabel == "series" ? "rectangle.stack.fill" : "film.fill"
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { i in
                        // Anchor each poster cell to a flexible Color.clear and draw
                        // the artwork as a CLIPPED OVERLAY. The image can't drive the
                        // cell's width, so three posters always share the card's width
                        // evenly and the card never grows wider than its grid column
                        // (which was pushing the whole row off both screen edges).
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: 96)
                            .overlay {
                                ZStack {
                                    Color.darkBg
                                    if i < posters.count {
                                        // Tiny preview cells — decode small so the 4-column
                                        // category grid stays light and scrolls fast.
                                        RemoteImage(url: posters[i], contentMode: .fill, maxPixel: 120)
                                    } else {
                                        Image(systemName: fallbackIcon)
                                            .font(.title3)
                                            .foregroundStyle(Color.textSecondary.opacity(0.4))
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
                Text(name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                Text("\(count) \(unit)").font(.caption.bold()).foregroundStyle(accent)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(LinearGradient.brandCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            // A clear border + soft drop shadow so each category reads as its own
            // framed, lifted card instead of blending into the neighbouring cards.
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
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
