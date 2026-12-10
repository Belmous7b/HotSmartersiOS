import Foundation

/// Sends each playlist line's expiry (what the line's own server returned at login:
/// `user_info.exp_date`) to the panel, so the reseller's "Line expiry" page knows it
/// without the panel's server ever logging in to the line server.
///
/// Only host + username + the date are sent — NEVER the password. The panel matches
/// the report to this device's own playlist (MAC + key verified).
///
/// Throttled: the same value is re-sent at most once a day, and a background date
/// check (auth only, no content) runs at most every 12 h per playlist.
///
/// 1:1 port of the Android `LineReporter` object.
enum LineReporter {
    private static let d = UserDefaults.standard
    private static let recheckMs: Int64 = 12 * 60 * 60 * 1000   // background auth-only check
    private static let resendMs: Int64 = 24 * 60 * 60 * 1000    // re-send an unchanged value

    private static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private static func chkKey(_ id: String) -> String { "hsu_lr_chk_\(id)" }
    private static func sigKey(_ id: String) -> String { "hsu_lr_sig_\(id)" }
    private static func sentKey(_ id: String) -> String { "hsu_lr_sent_\(id)" }

    /// True when this playlist's date hasn't been checked in the last 12 h.
    static func isDue(_ playlistId: String) -> Bool {
        if playlistId.isEmpty { return false }
        let last = Int64(d.integer(forKey: chkKey(playlistId)))
        return nowMs() - last > recheckMs
    }

    static func markChecked(_ playlistId: String) {
        if playlistId.isEmpty { return }
        d.set(Int(nowMs()), forKey: chkKey(playlistId))
    }

    /// Report one line. `expiresAtMs` nil = unlimited (only meaningful when the login
    /// succeeded); `denied` = the server rejected the username/password.
    /// Fire-and-forget: never blocks or fails the caller.
    static func report(playlistId: String, host: String, username: String, expiresAtMs: Int64?, denied: Bool) {
        if ApiKeys.panel.isEmpty || playlistId.isEmpty || username.isEmpty || host.isEmpty { return }
        markChecked(playlistId)
        let status: String = denied ? "denied" : (expiresAtMs == nil ? "unlimited" : "dated")
        let sig = "\(status)|\(expiresAtMs ?? 0)|\(host)|\(username)"
        if d.string(forKey: sigKey(playlistId)) == sig,
           nowMs() - Int64(d.integer(forKey: sentKey(playlistId))) < resendMs { return }

        let body = buildBody(status: status, host: host, username: username, expiresAtMs: expiresAtMs)
        if body.isEmpty { return }

        Task.detached {
            // A playlist that was JUST added reaches the panel a moment after its
            // first login, so the panel may not know it yet (stored = 0). Retry.
            for wait: UInt64 in [0, 15_000, 60_000] {
                if wait > 0 { try? await Task.sleep(nanoseconds: wait * 1_000_000) }
                let stored = await send(body)
                if stored == nil { break }        // panel unreachable: retry on a later open
                if let s = stored, s > 0 {
                    d.set(sig, forKey: sigKey(playlistId))
                    d.set(Int(nowMs()), forKey: sentKey(playlistId))
                    return
                }
            }
            // Not stored (line isn't on the panel, or panel offline): the next login
            // or the 12-hourly check sends it again.
        }
    }

    private static func buildBody(status: String, host: String, username: String, expiresAtMs: Int64?) -> String {
        var line: [String: Any] = ["host": host, "username": username, "status": status]
        if status == "dated", let e = expiresAtMs { line["expiresAt"] = e }
        let payload: [String: Any] = [
            "mac": DeviceId.mac(),
            "key": DeviceId.key(),
            "app": "HotSmarters",
            "lines": [line],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }

    /// POST the report; returns how many lines the panel stored, or nil if it failed.
    private static func send(_ body: String) async -> Int? {
        let url = ApiKeys.panel.trimmingTrailingSlash() + "/api/line-report"
        guard let r = await Http.postJsonResult(url, json: body), r.ok else { return nil }
        guard let b = r.body, let obj = JSON.object(b) else { return 0 }
        return obj.optInt("stored")
    }
}
