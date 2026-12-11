import SwiftUI

/// The wordmark/logo used on headers and splash (from the asset catalog).
struct BrandTitle: View {
    var height: CGFloat = 40
    var body: some View {
        Image("logo")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityLabel("Hot Smarters Player")
    }
}

struct EmptyStateView: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        VStack {
            Text(text).foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A 2:3 poster tile with a name gradient footer; focus/press pops it with a crimson ring.
struct PosterCard: View {
    let item: VodItem
    /// Decode target in POINTS (the loader multiplies by screen scale). Grid poster
    /// cells are only ~112–160pt wide, so ~180pt keeps them crisp on 3× screens
    /// while decoding ~10× smaller than the old 500pt default — far less memory, so
    /// the cache stops thrashing and scrolling stays smooth.
    var maxPixel: CGFloat = 180
    let onTap: () -> Void
    @State private var pressed = false

    var body: some View {
        Button(action: onTap) {
            // A fixed 2:3 cell (Color.clear defines the shape) with the poster
            // filled + clipped inside — so EVERY card is the same size regardless of
            // the image's real dimensions (landscape covers get cropped, not stretched).
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay(
                    RemoteImage(url: item.poster, contentMode: .fill, maxPixel: maxPixel) {
                        ZStack {
                            Color.darkSurface2
                            Image(systemName: "film")
                                .font(.title)
                                .foregroundStyle(Color.textSecondary.opacity(0.5))
                        }
                    }
                )
                .overlay(
                    LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                )
                .overlay(alignment: .bottomLeading) {
                    Text(DisplayTitle.of(item.name).title)
                        .lineLimit(2)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 8)
                }
                .overlay(alignment: .topTrailing) { RatingBadge(rating: item.rating).padding(6) }
                .overlay(alignment: .topLeading) {
                    if let tag = DisplayTitle.of(item.name).tag { LangTagChip(tag: tag, size: 10).padding(6) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.hotRed, lineWidth: pressed ? 3 : 0)
                )
                .scaleEffect(pressed ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .vodContextMenu(item)
        .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

/// APK poster rating badge: "★ 6.3" on a dark pill, top-right. Hidden when unknown.
struct RatingBadge: View {
    let rating: Double?
    var body: some View {
        if let r = rating, r > 0 {
            (Text("★ ").foregroundColor(Color(hex: 0xF1C40F)) + Text(String(format: "%.1f", r)).foregroundColor(Color(hex: 0xF1C40F)))
                .font(.system(size: 11, weight: .bold))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color.black.opacity(0.62), in: Capsule())
        }
    }
}

/// Long-press menu on a movie / series poster: Watch Later + Favorites.
struct VodMenuItems: View {
    let item: VodItem
    private var kind: MediaKind { item.type == .series ? .series : .movie }

    var body: some View {
        let later = WatchLaterStore.contains(kind, item.id)
        let favFolders = FavoritesStore.foldersContaining(kind, item.id)
        Button {
            _ = WatchLaterStore.toggle(WatchLaterItem(kind: kind, streamId: item.id, name: item.name, poster: item.poster, url: item.url, group: item.group))
            Haptics.success()
        } label: {
            Label(later ? tr("Remove from Watch Later") : tr("Watch Later"), systemImage: later ? "xmark.circle" : "clock")
        }
        Button {
            if favFolders.isEmpty {
                FavoritesStore.addTo(FavoritesStore.defaultFolderId,
                                     FavItem(folderId: FavoritesStore.defaultFolderId, kind: kind, streamId: item.id,
                                             name: item.name, poster: item.poster, url: item.url, group: item.group))
            } else {
                for f in favFolders { FavoritesStore.removeFrom(f, kind, item.id) }
            }
            Haptics.success()
        } label: {
            Label(favFolders.isEmpty ? tr("Add to Favorites") : tr("Remove from Favorites"),
                  systemImage: favFolders.isEmpty ? "heart" : "heart.slash")
        }
    }
}

extension View {
    func vodContextMenu(_ item: VodItem) -> some View { contextMenu { VodMenuItems(item: item) } }

    /// Long-press "Remove from Continue Watching".
    func continueContextMenu(_ item: HistoryItem, onRemoved: @escaping () -> Void) -> some View {
        contextMenu {
            Button(role: .destructive) {
                HistoryStore.remove(item); Haptics.success(); onRemoved()
            } label: {
                Label(tr("Remove from Continue Watching"), systemImage: "trash")
            }
        }
    }
}

/// Styled search field matching the Android `SearchField`.
struct SearchField: View {
    @Binding var query: String
    var hint: String = "Search"
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
            TextField(hint, text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color.darkSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.dividerColor, lineWidth: 1))
    }
}
