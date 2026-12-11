import SwiftUI

/// Search across live + movies + series of the current playlist. Mirrors Android `SearchScreen`.
struct SearchScreen: View {
    let onBack: () -> Void
    let onPlay: (String, String) -> Void
    let onOpenSeries: (String, String) -> Void

    @EnvironmentObject var repo: ContentRepository
    @State private var query = ""

    private struct Result: Identifiable { let id: String; let kind: MediaKind; let streamId: String; let name: String; let image: String?; let url: String }

    private var live: [Result] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return [] }
        return repo.live.filter { $0.name.range(of: q, options: .caseInsensitive) != nil }.prefix(60)
            .map { Result(id: "l_\($0.id)", kind: .live, streamId: $0.id, name: $0.name, image: $0.logo, url: $0.url) }
    }
    private var movies: [Result] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return [] }
        return repo.movies.filter { $0.name.range(of: q, options: .caseInsensitive) != nil }.prefix(60)
            .map { Result(id: "m_\($0.id)", kind: .movie, streamId: $0.id, name: $0.name, image: $0.poster, url: $0.url) }
    }
    private var series: [Result] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return [] }
        return repo.series.filter { $0.name.range(of: q, options: .caseInsensitive) != nil }.prefix(60)
            .map { Result(id: "s_\($0.id)", kind: .series, streamId: $0.id, name: $0.name, image: $0.poster, url: $0.url) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: onBack) {
                    Image(systemName: "arrow.left").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // APK search bar: a capsule with a crimson rim on a red-tinted glass fill.
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    TextField(tr("Search everything"), text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .tint(.hotRed)
                }
                .padding(.horizontal, 18).frame(height: 50)
                .background(
                    LinearGradient(colors: [Color.hotRed.opacity(0.16), Color.white.opacity(0.05)], startPoint: .leading, endPoint: .trailing),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(Color.hotRed, lineWidth: 2))
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)

            let q = query.trimmingCharacters(in: .whitespaces)
            if q.isEmpty {
                emptyHint
            } else if live.isEmpty && movies.isEmpty && series.isEmpty {
                centered("No results for \"\(q)\"")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if !live.isEmpty { section("Live TV (\(live.count))", live) }
                        if !movies.isEmpty { section("Movies (\(movies.count))", movies) }
                        if !series.isEmpty { section("Series (\(series.count))", series) }
                    }
                }
            }
        }
        .brandBackground()
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Result]) -> some View {
        Section {
            ForEach(items) { r in resultRow(r) }
        } header: {
            Text(title).fontWeight(.bold).foregroundStyle(Color.hotRed)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 8).background(Color.darkSurface)
        }
    }

    private func resultRow(_ r: Result) -> some View {
        Button { open(r) } label: {
            HStack(spacing: 12) {
                RemoteImage(url: r.image, contentMode: .fill, maxPixel: 90) {
                    ZStack { Color.darkSurface2; Text(String(r.name.prefix(1)).uppercased()).foregroundStyle(.white) }
                }
                .frame(width: 48, height: 64).clipped().clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(r.name).foregroundStyle(.white).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(r.kind.rawValue).font(.caption2).foregroundStyle(Color.textSecondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }

    /// APK empty state: a glowing search icon, the hint and the three section chips.
    private var emptyHint: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.hotRed.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 46))
                    .frame(width: 92, height: 92)
                Image(systemName: "magnifyingglass").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            }
            Text(tr("Search across Live TV, Movies & Series")).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                hintChip("play.tv.fill", tr("Live TV"))
                hintChip("film.fill", tr("Movies"))
                hintChip("film.stack.fill", tr("Series"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hintChip(_ icon: String, _ label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.hotRed)
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func centered(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func open(_ r: Result) {
        if r.kind == .series && r.url.isEmpty {
            onOpenSeries(r.streamId, r.name)
        } else {
            HistoryStore.record(HistoryItem(kind: r.kind, streamId: r.streamId, name: r.name, poster: r.image, url: r.url, group: nil))
            onPlay(r.url, r.name)
        }
    }
}
