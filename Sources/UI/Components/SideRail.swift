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
    // Bigger targets for fingers: each item is a full-width ~76pt-tall button with a
    // gap to its neighbours, so a tap can't land on the wrong one.
    private let railWidth: CGFloat = 100
    private let iconSize: CGFloat = 30
    private let logoSize: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            // Logo pinned outside the scroll so it never slides away.
            Image("logo").resizable().scaledToFit()
                .frame(width: logoSize, height: logoSize)
                .padding(.bottom, 8)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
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

/// Shows the finger where it landed: a soft highlight + slight shrink while pressed.
private struct RailPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.10 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
        let tile = iconSize + 16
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
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(LinearGradient(colors: [Color(hex: 0xF0102E), Color(hex: 0x9A0718)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: tile, height: tile)
                        }
                        Image(systemName: icon)
                            .font(.system(size: iconSize * 0.8, weight: .medium))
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
                    .font(.system(size: 12, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Color.white : Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(RailPressStyle())
    }
}
