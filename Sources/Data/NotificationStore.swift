import Foundation

/// Tracks which panel notifications the user has read and which were shown as a
/// launch popup, so nothing repeats. Mirrors the Android `NotificationStore`.
enum NotificationStore {
    private static let d = UserDefaults.standard
    private static let READ = "hsu_notif_read_ids"
    private static let SHOWN = "hsu_notif_shown_ids"

    private static func ids(_ key: String) -> Set<String> {
        Set((d.array(forKey: key) as? [String]) ?? [])
    }

    /// Built-in welcome message: every new install gets it as its first notification
    /// (pops up once, then waits in the bell with a red dot until it's read).
    static var welcome: PanelNotification {
        PanelNotification(
            id: -1,
            title: tr("Welcome to Hot Smarters"),
            body: tr("Thanks for installing! Add your own playlist from the Playlists screen or on hotsmarters.app. Tip: long-press any poster to save it, and double-tap the video to skip 10 seconds. Hot Smarters is a media player only — it does not sell or provide any channels or content."),
            createdAt: "")
    }

    /// Panel notifications (newest first) plus the built-in welcome at the end.
    static func all(_ panel: [PanelNotification]) -> [PanelNotification] { panel + [welcome] }

    static func unread(_ all: [PanelNotification]) -> [PanelNotification] {
        let read = ids(READ)
        return all.filter { !read.contains(String($0.id)) }
    }

    static func unreadCount(_ all: [PanelNotification]) -> Int { unread(all).count }

    static func markAllRead(_ all: [PanelNotification]) {
        var read = ids(READ)
        all.forEach { read.insert(String($0.id)) }
        d.set(Array(read), forKey: READ)
    }

    static func nextPopup(_ all: [PanelNotification]) -> PanelNotification? {
        let read = ids(READ); let shown = ids(SHOWN)
        return all.first { !read.contains(String($0.id)) && !shown.contains(String($0.id)) }
    }

    static func markShown(_ n: PanelNotification) {
        var shown = ids(SHOWN)
        shown.insert(String(n.id))
        d.set(Array(shown), forKey: SHOWN)
    }
}
