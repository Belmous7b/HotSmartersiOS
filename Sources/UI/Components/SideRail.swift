import SwiftUI

/// The sections the main screen can show (also the rail's selectable items).
enum MainTab { case home, live, movies, series }

/// The single left navigation rail used across Home / Live / Movies / Series, so the
/// bar is identical everywhere and switching sections never feels like a new page.
struct SideRail: View {
    var selected: MainTab?
    var unread: Int = 0
    let onHome: () -> Void
    let onLive: () -> Void
    let onMovies: () -> Void
    let onSeries: () -> Void
    let onWatchLater: () -> Void
    let onPlaylist: () -> Void
    let onSupport: () -> Void
    let onAlerts: () -> Void

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 4) {
                BrandTitle(height: 48).padding(.bottom, 8)
                button(tr("Home"), "house.fill", selected == .home, onHome)
                button(tr("Live"), "tv.fill", selected == .live, onLive)
                button(tr("Movies"), "film.fill", selected == .movies, onMovies)
                button(tr("Series"), "rectangle.stack.fill", selected == .series, onSeries)
                button(tr("Watch Later"), "clock.fill", false, onWatchLater)
                button(tr("Playlist"), "arrow.left.arrow.right", false, onPlaylist)
                button(tr("Support"), "questionmark.circle.fill", false, onSupport)
                ZStack(alignment: .topTrailing) {
                    button(tr("Alerts"), "bell.fill", false, onAlerts)
                    if unread > 0 {
                        Circle().fill(Color.hotRed).frame(width: 9, height: 9).padding(.top, 8).padding(.trailing, 20)
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .frame(width: 92)
    }

    private func button(_ label: String, _ system: String, _ sel: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: system).font(.system(size: 22))
                    .foregroundStyle(sel ? Color.hotRed : Color.textSecondary)
                Text(label).font(.caption2).foregroundStyle(sel ? .white : Color.textSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(sel ? Color.hotRed.opacity(0.14) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }
}
