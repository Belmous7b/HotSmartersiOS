import Foundation

struct HistoryItem: Identifiable, Hashable {
    var id: String { "\(kind.rawValue)_\(streamId)" }
    let kind: MediaKind
    let streamId: String
    let name: String
    let poster: String?
    let url: String
    let group: String?
    var playlistId: String = ""
    /// For an episode: its series id + name, so Continue Watching can reopen the
    /// series page underneath the player.
    var parentId: String = ""
    var parentName: String = ""
}

/// Recently watched (Live / Movies / Series). Newest first, capped at MAX,
/// fully isolated per playlist. Mirrors the Android `HistoryStore`.
enum HistoryStore {
    private static let d = UserDefaults.standard
    private static let MAX = 20
    /// The series whose episodes are playing now (set by the series page) so the
    /// player's auto-next episodes are recorded with their parent too.
    static var currentSeries: (id: String, name: String, poster: String?)?

    /// An episode history entry tagged with the series currently playing.
    static func episode(id: String, title: String, url: String) -> HistoryItem {
        let s = currentSeries
        return HistoryItem(kind: .series, streamId: id, name: title, poster: s?.poster, url: url, group: nil,
                           parentId: s?.id ?? "", parentName: s?.name ?? "")
    }
    private static func key(_ playlistId: String) -> String { "hsu_history_recent_\(playlistId)" }

    /// Newest first; a series shows only ONCE (its newest episode), like the APK.
    static func recent() -> [HistoryItem] {
        var seen = Set<String>()
        return read(key(ContentRepository.currentPlaylistId)).filter { item in
            guard item.kind == .series, !item.parentId.isEmpty else { return true }
            return seen.insert(item.parentId).inserted
        }
    }

    static func record(_ item: HistoryItem) {
        if item.url.isEmpty { return }
        let pid = item.playlistId.isEmpty ? ContentRepository.currentPlaylistId : item.playlistId
        if pid.isEmpty { return }
        var tagged = item; tagged.playlistId = pid
        let existing = read(key(pid)).filter { !($0.kind == tagged.kind && $0.streamId == tagged.streamId) }
        let updated = Array(([tagged] + existing).prefix(MAX))
        d.set(serialize(updated), forKey: key(pid))
    }

    /// Remove a title from Continue Watching (a series: every episode of it).
    static func remove(_ item: HistoryItem) {
        let pid = item.playlistId.isEmpty ? ContentRepository.currentPlaylistId : item.playlistId
        let kept = read(key(pid)).filter { h in
            if !item.parentId.isEmpty && h.parentId == item.parentId { return false }
            return !(h.kind == item.kind && h.streamId == item.streamId)
        }
        d.set(serialize(kept), forKey: key(pid))
    }

    static func clear(_ playlistId: String = ContentRepository.currentPlaylistId) {
        d.removeObject(forKey: key(playlistId))
    }

    private static func read(_ k: String) -> [HistoryItem] {
        guard let raw = d.string(forKey: k), let arr = JSON.array(raw) else { return [] }
        return arr.compactMap { $0 as? [String: Any] }.map { o in
            HistoryItem(
                kind: MediaKind(rawValue: o.optString("kind")) ?? .live,
                streamId: o.optString("streamId"),
                name: o.optString("name"),
                poster: o.optString("poster").nonBlank,
                url: o.optString("url"),
                group: o.optString("group").nonBlank,
                playlistId: o.optString("playlistId"),
                parentId: o.optString("parentId"),
                parentName: o.optString("parentName")
            )
        }
    }

    private static func serialize(_ items: [HistoryItem]) -> String {
        let arr = items.map { i in
            ["kind": i.kind.rawValue, "streamId": i.streamId, "name": i.name,
             "poster": i.poster ?? "", "url": i.url, "group": i.group ?? "", "playlistId": i.playlistId,
             "parentId": i.parentId, "parentName": i.parentName]
        }
        return JSON.stringify(arr)
    }
}
