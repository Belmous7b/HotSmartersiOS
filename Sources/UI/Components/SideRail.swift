import SwiftUI
import UIKit

/// The sections the main screen can show (also the rail's selectable items).
enum MainTab { case home, live, movies, series }

/// The single left navigation rail used across Home / Live / Movies / Series — a 1:1
/// port of the APK's `AppRail`: the logo pinned on top, then a floating rounded
/// "dock" (dark-red → black glass with a hairline rim) holding the items. The active
/// section is a solid crimson gradient tile with a white icon and a soft red glow.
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

    // APK "big screen" sizing (landscape phone / tablet).
    private let railWidth: CGFloat = 96
    private let iconSize: CGFloat = 24
    private let logoSize: CGFloat = 50

    var body: some View {
        VStack(spacing: 0) {
            // Logo pinned outside the scroll so it never slides away.
            Image("logo").resizable().scaledToFit()
                .frame(width: logoSize, height: logoSize)
                .padding(.bottom, 8)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    RailButton(label: tr("Home"), icon: "house.fill", selected: selected == .home, iconSize: iconSize, action: onHome)
                    RailButton(label: tr("Live"), icon: "play.tv.fill", selected: selected == .live, iconSize: iconSize, action: onLive)
                    RailButton(label: tr("Movies"), icon: RailButton.symbol("movieclapper.fill", fallback: "film.fill"), selected: selected == .movies, iconSize: iconSize, action: onMovies)
                    RailButton(label: tr("Series"), icon: RailButton.symbol("film.stack.fill", fallback: "film"), selected: selected == .series, iconSize: iconSize, action: onSeries)
                    // Hairline divider: main sections above, tools below.
                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 30, height: 1).padding(.vertical, 4)
                    RailButton(label: tr("Watch Later"), icon: "clock.fill", iconSize: iconSize, action: onWatchLater)
                    RailButton(label: tr("Playlist"), icon: "arrow.left.arrow.right", iconSize: iconSize, action: onPlaylist)
                    RailButton(label: tr("Support"), icon: "headphones", iconSize: iconSize, action: onSupport)
                    RailButton(label: tr("Alerts"), icon: "bell.fill", iconSize: iconSize, badge: unread > 0, action: onAlerts)
                }
                .padding(.vertical, 10)
            }
            .background(
                LinearGradient(colors: [Color(hex: 0x1A080C).opacity(0.82), Color(hex: 0x0D0D10).opacity(0.70)],
                               startPoint: .top, endPoint: .bottom)
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 1))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
        }
        .padding(.vertical, 8)
        .frame(width: railWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct RailButton: View {
    let label: String
    let icon: String
    var selected: Bool = false
    var iconSize: CGFloat = 24
    var badge: Bool = false
    let action: () -> Void

    /// Use a newer SF Symbol when the OS has it, else a close older one.
    static func symbol(_ name: String, fallback: String) -> String {
        UIImage(systemName: name) != nil ? name : fallback
    }

    var body: some View {
        let tile = iconSize + 14
        Button(action: { Haptics.select(); action() }) {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        if selected {
                            // Soft red glow spilling around the active tile.
                            Circle()
                                .fill(RadialGradient(colors: [Color.hotRed.opacity(0.38), Color.hotRed.opacity(0.13), .clear],
                                                     center: .center, startRadius: 0, endRadius: tile * 0.86))
                                .frame(width: tile * 1.72, height: tile * 1.72)
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(LinearGradient(colors: [Color(hex: 0xF0102E), Color(hex: 0x9A0718)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: tile, height: tile)
                        }
                        Image(systemName: icon)
                            .font(.system(size: iconSize * 0.85, weight: .regular))
                            .foregroundStyle(selected ? Color.white : Color.textSecondary)
                    }
                    .frame(width: tile, height: tile)

                    if badge {
                        Circle().fill(Color.hotRed)
                            .frame(width: 7, height: 7)
                            .padding(2)
                            .background(Circle().fill(Color(hex: 0x0D0D10)))
                            .offset(x: 3, y: -3)
                    }
                }
                Text(label)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.white : Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
