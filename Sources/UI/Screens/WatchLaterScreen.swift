import SwiftUI

/// Saved movies/series (per-playlist). A movie plays immediately; a series opens
/// its page. Mirrors Android `WatchLaterScreen`.
struct WatchLaterScreen: View {
    let onBack: () -> Void
    let onOpen: (WatchLaterItem) -> Void
    @State private var items: [WatchLaterItem] = []

    var body: some View {
        VStack(spacing: 0) {
            ApkTopBar(title: tr("Watch Later"), onBack: onBack)

            if items.isEmpty {
                ApkEmptyState(icon: "clock.fill", title: tr("Nothing saved yet."),
                              subtitle: tr("Open any movie or series and tap Watch Later to save it here."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items) { item in row(item) }
                    }
                    .padding(12)
                }
            }
        }
        .brandBackground()
        .task { items = WatchLaterStore.items() }
    }

    private func row(_ item: WatchLaterItem) -> some View {
        Button { onOpen(item) } label: {
            HStack(spacing: 12) {
                RemoteImage(url: item.poster, contentMode: .fill, maxPixel: 120) {
                    ZStack { Color.darkSurface2; Text(String(item.name.prefix(1)).uppercased()).fontWeight(.bold).foregroundStyle(.white) }
                }
                .frame(width: 64, height: 91).clipped().clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).fontWeight(.bold).foregroundStyle(.white).lineLimit(1)
                    Text(item.kind == .series ? tr("Series") : tr("Movie")).font(.footnote).foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Button {
                    WatchLaterStore.remove(item.kind, item.streamId)
                    items = WatchLaterStore.items()
                } label: {
                    Image(systemName: "trash").foregroundStyle(Color.textSecondary)
                        .frame(width: 40, height: 40).contentShape(Rectangle())
                }
            }
            .padding(10)
            .apkCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}
