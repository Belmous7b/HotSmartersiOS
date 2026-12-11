import SwiftUI

/// Playlist picker — mirrors the Android `PlaylistsScreen`: a centred title, a row of
/// square letter-tile cards (Add + each playlist), a top-left action row, the MAC / KEY /
/// WEBSITE / VERSION footer card and a Manage toggle. (No "Exit" icon — iOS apps must not
/// provide a quit button.)
struct PlaylistsScreen: View {
    let onAdd: () -> Void
    let onOpen: () -> Void
    let onEdit: (Playlist) -> Void
    var onEmpty: () -> Void = {}
    var onSettings: () -> Void = {}
    private var lastUsedId: String { Prefs.lastPlaylistId() }

    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var activation: ActivationStore
    @EnvironmentObject var i18n: I18n

    @State private var playlists: [Playlist] = []
    @State private var connecting: String?
    @State private var error: String?
    // "Manage" mode reveals Edit / Delete on each card. Off by default so the picker
    // stays a clean one-tap "connect" grid (matches Android).
    @State private var manage = false
    @State private var showSupport = false
    @State private var showNotifs = false
    @State private var showLanguage = false
    @State private var unread = 0
    @State private var failed: String?
    @State private var expired: ExpiredBox?
    @State private var pendingDelete: Playlist?
    @State private var pendingLockedDelete: Playlist?
    @State private var lockPin = ""
    @State private var lockErr: String?

    private var notifications: [PanelNotification] { NotificationStore.all(activation.current?.notifications ?? []) }
    @State private var popup: PanelNotification?

    private var website: String {
        ApiKeys.panel.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            .trimmingTrailingSlash()
    }
    private var appVersion: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "" }

    var body: some View {
        GeometryReader { geo in
            // Tiles are sized from BOTH width and height so the whole screen
            // (top bar, title, cards, Edit/Delete chips, footer) fits a phone in
            // landscape without anything overlapping.
            let avail = max(geo.size.width - 32, 1)
            let byHeight = geo.size.height - (manage ? 300 : 262)
            let tile = min(max(byHeight, 76), 128)
            let slot = tile + 28
            ZStack {
                BrandBackground()
                VStack(spacing: 0) {
                    // Top bar: icons left, flame centre, plan badge right (APK).
                    ZStack {
                        Image("logo").resizable().scaledToFit().frame(height: 40)
                        HStack(alignment: .top) {
                            topIconRow
                            Spacer()
                            SubscriptionBadge(activation: activation.current)
                        }
                    }
                    .frame(height: 46)

                    // Middle scrolls vertically as a fallback so nothing is ever cut off.
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            Text(tr("Select your playlist")).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                            Spacer().frame(height: 2)
                            Text(tr("Choose a playlist to start watching"))
                                .font(.system(size: 13)).foregroundStyle(Color.textSecondary)
                            if let error {
                                Spacer().frame(height: 6)
                                Text(error).font(.footnote).foregroundStyle(Color.hotRed)
                            }
                            Spacer().frame(height: 14)
                            cardRow(slot: slot, tile: tile, rowWidth: avail)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // Bottom bar: small device details far left, Manage on the right —
                    // a real row (not overlays) so it can never cover the card buttons.
                    HStack(alignment: .bottom) {
                        footerCard
                        Spacer(minLength: 12)
                        manageButton
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .overlay { if let name = connecting { connectOverlay(name) } }
        }
        .appDialog(item: $pendingDelete) { p in deleteDialog(p) }
        .appDialog(item: $pendingLockedDelete) { p in lockedDeleteDialog(p) }
        .appDialog(isPresented: $showSupport) { SupportDialog(support: activation.current?.support ?? SupportInfo()) { showSupport = false } }
        .appDialog(isPresented: $showNotifs) { NotificationsDialog(items: notifications) { showNotifs = false } }
        .appDialog(item: $popup) { n in
            AppDialogCard(title: n.title, icon: "bell.badge.fill", dismissText: tr("OK"), onDismiss: { popup = nil }) {
                Text(n.body).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
        }
        .appDialog(isPresented: $showLanguage) {
            AppOptionDialog(title: tr("App language"), options: I18n.languages.map { ($0.display, $0.display) },
                            current: i18n.current, onDismiss: { showLanguage = false }) { lang in
                i18n.set(lang); showLanguage = false
            }
        }
        .appDialog(item: Binding(get: { failed.map { FailedBox(name: $0) } }, set: { if $0 == nil { failed = nil } })) { box in
            AppDialogCard(title: tr("Playlist not working"), confirmText: tr("Contact support"),
                          onConfirm: { failed = nil; showSupport = true }, dismissText: tr("Close"), onDismiss: { failed = nil }) {
                Text("\"\(box.name)\" isn't responding. The service may be down or your subscription expired — please contact your provider. You'll find their contact under Support.").foregroundStyle(.white)
            }
        }
        .appDialog(item: $expired) { box in
            AppDialogCard(title: tr("Playlist expired"), icon: "exclamationmark.triangle.fill",
                          confirmText: tr("Support"),
                          onConfirm: { expired = nil; showSupport = true },
                          dismissText: tr("Close"), onDismiss: { expired = nil }) {
                Text("\(tr("Your playlist")) \"\(box.name)\" \(tr("has expired. Please contact support to renew."))")
                    .foregroundStyle(.white)
            }
        }
        .task {
            reload()
            if await autoOpenOnLaunch() { return }
            await syncFromPanel()
        }
    }

    /// True only for the first time this screen appears after a cold launch — later
    /// visits (switching playlist, Back) show the picker instead of reconnecting.
    private static var freshLaunch = true

    /// APK behaviour: on a fresh launch go straight into the LAST-USED playlist (or the
    /// only one, on the very first run). Skipped when it has expired.
    private func autoOpenOnLaunch() async -> Bool {
        guard Self.freshLaunch else { return false }
        Self.freshLaunch = false
        let real = Prefs.playlists().filter { !$0.isDemo }
        let lastId = Prefs.lastPlaylistId()
        guard let target = real.first(where: { $0.id == lastId }) ?? (real.count == 1 ? real.first : nil),
              !isExpired(target) else { return false }
        connecting = target.name
        let ok = await repo.connect(target)
        connecting = nil
        if ok {
            Prefs.setLastPlaylistId(target.id)
            onOpen()
            return true
        }
        failed = target.name
        return false
    }

    struct FailedBox: Identifiable { let id = UUID(); let name: String }
    struct ExpiredBox: Identifiable { let id = UUID(); let name: String }

    private func isExpired(_ p: Playlist) -> Bool {
        guard let e = ExpiryStore.get(p.id), e > 0 else { return false }
        return e < Int64(Date().timeIntervalSince1970 * 1000)
    }

    // MARK: - Card row

    private func cardRow(slot: CGFloat, tile: CGFloat, rowWidth: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 18) {
                if !manage { addTile(slot: slot, tile: tile) }
                ForEach(playlists) { p in cardTile(p, slot: slot, tile: tile) }
            }
            // Centre the cards when they all fit; scrolls once there are more.
            .frame(minWidth: rowWidth, alignment: .center)
            .padding(.vertical, 4)
        }
    }

    private func addTile(slot: CGFloat, tile: CGFloat) -> some View {
        VStack(spacing: 8) {
            Button(action: onAdd) {
                ZStack {
                    // Frosted dark glass with a faint flame behind the plus (APK).
                    LinearGradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0.02)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image("logo").resizable().scaledToFit().frame(width: tile * 0.8).opacity(0.06)
                    Image(systemName: "plus").font(.system(size: tile * 0.3, weight: .medium))
                        .foregroundStyle(Color.hotRed)
                }
                .frame(width: tile, height: tile)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.hotRed.opacity(0.75), lineWidth: 2))
            }
            .buttonStyle(.plain)
            Text(tr("Add Playlist")).font(.system(size: 16, weight: .bold)).foregroundStyle(Color.hotRed).lineLimit(1)
        }
        .frame(width: slot)
    }

    private func cardTile(_ p: Playlist, slot: CGFloat, tile: CGFloat) -> some View {
        let demo = p.isDemo
        let letter = p.name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "•"
        let clickable = !manage || demo
        return VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x0E0E11))
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(tileGradient(p))
                // App flame in the bottom-right corner, under the letter (APK).
                Image("logo").resizable().scaledToFit().frame(width: tile * 0.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(tile * 0.06)
                Text(letter).font(.system(size: tile * 0.42, weight: .black)).foregroundStyle(.white)
                if p.isLocked && !demo {
                    Image(systemName: "lock.fill").font(.system(size: 16)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(10)
                }
                if !demo && p.id == lastUsedId {
                    Text(tr("LAST USED")).font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(8)
                }
            }
            .frame(width: tile, height: tile)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .onTapGesture { if clickable { open(p) } }

            Text(p.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(1)
            Text(demo ? "DEMO" : p.type.rawValue.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(demo ? Color.hotRed : Color.textSecondary)
            expiryLabel(p, demo: demo)

            if manage && !demo {
                HStack(spacing: 12) {
                    if !p.isLocked {
                        manageChip("pencil", .white) { onEdit(p) }
                        manageChip("trash", .hotRed) { pendingDelete = p }
                        if p.hosts().count > 1 { manageChip("arrow.left.arrow.right", .hotOrange) { switchDns(p) } }
                    } else {
                        manageChip("trash", .hotRed) { pendingLockedDelete = p; lockPin = ""; lockErr = nil }
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(width: slot)
    }

    private func tileGradient(_ p: Playlist) -> RadialGradient {
        // Dark tile lit by a crimson glow from the top-left corner (APK). The demo
        // tile glows a little brighter; real playlists vary the glow slightly by id.
        let strengths: [Double] = [0.55, 0.45, 0.62, 0.50, 0.40]
        let h = p.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        let a = p.isDemo ? 0.75 : strengths[h % strengths.count]
        return RadialGradient(colors: [Color.hotRed.opacity(a), Color(hex: 0x3A0710).opacity(0.6), .clear],
                              center: .topLeading, startRadius: 0, endRadius: 220)
    }

    @ViewBuilder private func expiryLabel(_ p: Playlist, demo: Bool) -> some View {
        if demo {
            Text(tr("Sample content")).font(.caption2).foregroundStyle(Color.textSecondary)
        } else if p.isLocked {
            Text(tr("Protected")).font(.caption2.weight(.semibold)).foregroundStyle(Color.textSecondary)
        } else {
            let info = expiryInfo(p)
            Text(info.text).font(.caption2.weight(.semibold))
                .foregroundStyle(info.expired ? Color.hotRed : Color.textSecondary)
            if p.hosts().count > 1 {
                Text("\(tr("Server")) \(min(p.activeHost, p.hosts().count - 1) + 1)/\(p.hosts().count)")
                    .font(.caption2).foregroundStyle(Color.textSecondary)
            }
        }
    }

    private func expiryInfo(_ p: Playlist) -> (text: String, expired: Bool) {
        let e = ExpiryStore.get(p.id)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let account = activation.current
        let rawDate = account?.expiresAt ?? ""
        let accountDate: String? = rawDate.isEmpty ? nil : String(rawDate.prefix(10))
        if let e = e, e > 0 { return ("\(tr("Expires")): \(formatExpiry(e))", e < now) }
        if e != nil { return (tr("Never expires"), false) }
        if account?.plan == "lifetime" { return (tr("Never expires"), false) }
        if let accountDate = accountDate { return ("\(tr("Expires")): \(accountDate)", account?.status == "expired") }
        return (tr("Never expires"), false)
    }

    private func manageChip(_ system: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 40, height: 40).background(tint.opacity(0.18), in: Circle())
                .overlay(Circle().stroke(tint.opacity(0.45), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Corners (top icons, footer, manage)

    private var topIconRow: some View {
        HStack(spacing: 6) {
            topIcon("bell.fill", badge: unread > 0) {
                showNotifs = true; NotificationStore.markAllRead(notifications); unread = 0
            }
            topIcon("globe") { showLanguage = true }
            topIcon("headphones") { showSupport = true }
            topIcon("gearshape.fill") { onSettings() }
            topIcon("arrow.clockwise") { Task { reload(); await syncFromPanel() } }
        }
    }

    private func topIcon(_ system: String, badge: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: system).font(.system(size: 16)).foregroundStyle(.white)
                    .frame(width: 38, height: 40)
                if badge { Circle().fill(Color.hotRed).frame(width: 9, height: 9).offset(x: -5, y: 5) }
            }
        }
        .buttonStyle(.plain)
    }

    private var footerCard: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                footerLine("MAC", DeviceId.mac())
                footerLine("KEY", DeviceId.key())
            }
            VStack(alignment: .leading, spacing: 3) {
                footerLine("WEBSITE", website)
                footerLine("VERSION", "v\(appVersion)")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.darkSurface.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .allowsHitTesting(false)
    }

    private func footerLine(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(Color.textSecondary).frame(width: 46, alignment: .leading)
            Text(value).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).lineLimit(1).fixedSize()
        }
    }

    private var manageButton: some View {
        Button { manage.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: manage ? "checkmark" : "pencil").foregroundStyle(Color.hotRed)
                Text(manage ? tr("Done") : tr("Manage playlists"))
                    .font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color(hex: 0x16161A).opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Dialogs

    private func deleteDialog(_ p: Playlist) -> some View {
        AppDialogCard(title: tr("Delete playlist?"), confirmText: tr("Delete"),
                      onConfirm: {
                          pendingDelete = nil
                          Task {
                              Prefs.removePlaylist(p.id); reload()
                              await activation.pushPlaylists()
                              if playlists.isEmpty { onEmpty() }
                          }
                      }, dismissText: tr("Cancel"), onDismiss: { pendingDelete = nil }) {
            Text("\(tr("Delete")) \"\(p.name)\"? \(tr("You can add it again later."))").foregroundStyle(.white)
        }
    }

    private func lockedDeleteDialog(_ p: Playlist) -> some View {
        AppDialogCard(title: "Remove locked playlist", confirmText: "Remove",
                      onConfirm: {
                          Task {
                              let e = await activation.deletePlaylist(id: p.id, pin: lockPin.trimmingCharacters(in: .whitespaces))
                              if e == nil { pendingLockedDelete = nil; reload(); if playlists.isEmpty { onEmpty() } }
                              else {
                                  switch e {
                                  case "bad_pin": lockErr = "Wrong PIN. The playlist was not removed."
                                  case "reseller_locked": lockErr = "This playlist is locked by your reseller and can't be removed here."
                                  case "network", "offline": lockErr = "Couldn't reach the server. Try again."
                                  default: lockErr = "Couldn't remove the playlist."
                                  }
                              }
                          }
                      }, confirmEnabled: lockPin.count >= 3, dismissText: "Cancel", onDismiss: { pendingLockedDelete = nil }) {
            Text("\"\(p.name)\" is protected. Enter its PIN to remove it.").foregroundStyle(.white)
            SecureField("PIN", text: $lockPin)
                .keyboardType(.numberPad)
                .onChange(of: lockPin) { v in lockPin = String(v.filter { $0.isNumber }.prefix(8)); lockErr = nil }
                .padding(12).background(Color.darkSurface2).clipShape(RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white)
            if let lockErr { Text(lockErr).font(.footnote).foregroundStyle(Color.hotRed) }
        }
    }

    private func connectOverlay(_ name: String) -> some View {
        let prog = repo.loadProgress
        return ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView().tint(.hotRed)
                Text("\(tr("Connecting to")) \(name)").font(.headline).foregroundStyle(.white)
                progressLine(tr("Live TV"), prog.live, sectionState("live", prog.stage))
                progressLine(tr("Movies"), prog.movies, sectionState("movies", prog.stage))
                progressLine(tr("Series"), prog.series, sectionState("series", prog.stage))
            }
        }
    }

    private func progressLine(_ label: String, _ count: Int, _ state: String) -> some View {
        HStack {
            Text(label).fontWeight(.semibold).foregroundStyle(.white)
            Spacer()
            Text(state == "done" ? "\(count)  ✓" : (state == "loading" ? "loading…" : "—"))
                .fontWeight(.bold)
                .foregroundStyle(state == "done" ? Color(hex: 0x2ECC71) : (state == "loading" ? .white : .white.opacity(0.4)))
        }
        .frame(width: 240).padding(.vertical, 4)
    }

    // MARK: - Actions

    private func reload() { playlists = Prefs.displayPlaylists() }

    private func syncFromPanel() async {
        let had = !Prefs.playlists().isEmpty
        await activation.refresh()
        reload()
        unread = NotificationStore.unreadCount(notifications)
        if popup == nil, connecting == nil, let n = NotificationStore.nextPopup(notifications) {
            NotificationStore.markShown(n); popup = n
        }
        if had && Prefs.playlists().isEmpty { onEmpty() }
    }

    private func open(_ p: Playlist) {
        Haptics.tap()
        Task {
            error = nil; connecting = p.name
            // If it looks expired, forget it and reconnect from scratch so we
            // re-check the server — this recovers a playlist renewed on the panel.
            if isExpired(p) { repo.forget(p.id) }
            let ok = await repo.connect(p)
            connecting = nil
            if isExpired(p) { expired = ExpiredBox(name: p.name); return }
            if ok { Prefs.setLastPlaylistId(p.id); onOpen() } else { failed = p.name }
        }
    }

    private func switchDns(_ p: Playlist) {
        let hs = p.hosts()
        if hs.count > 1 {
            var copy = p; copy.activeHost = (p.activeHost + 1) % hs.count
            Prefs.updatePlaylist(copy); reload()
        }
    }

    private func formatExpiry(_ ms: Int64) -> String {
        let f = DateFormatter(); f.dateFormat = "dd MMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
}

private let stageOrder = ["", "live", "movies", "series", "categories", "done"]
private func sectionState(_ section: String, _ stage: String) -> String {
    let si = stageOrder.firstIndex(of: section) ?? 0
    let ci = max(stageOrder.firstIndex(of: stage) ?? 0, 0)
    if ci > si { return "done" }
    if ci == si { return "loading" }
    return "pending"
}

/// Subscription status badge (plan + expiry / trial days remaining).
struct SubscriptionBadge: View {
    let activation: Activation?

    var body: some View {
        if let info = subscriptionInfo(activation) {
            let accent: Color = info.severity == 2 ? .hotRed : (info.severity == 1 ? Color(hex: 0xF1C40F) : Color.textSecondary)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(info.severity == 0 ? Color(hex: 0x2ECC71) : accent).frame(width: 6, height: 6)
                    Text(info.title).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                }
                Text(info.subtitle).font(.system(size: 10, weight: .semibold)).foregroundStyle(accent).lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: 200, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color(hex: 0x16161A).opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    private func subscriptionInfo(_ a: Activation?) -> (title: String, subtitle: String, severity: Int)? {
        guard let a else { return nil }
        func dayWord(_ n: Int) -> String { n == 1 ? "day" : "days" }
        if a.status == "banned" { return (tr("Subscription"), "Account blocked", 2) }
        switch a.plan {
        case "lifetime": return (tr("Lifetime"), tr("Never expires"), 0)
        case "trial":
            let d = daysRemaining(a.expiresAt)
            if a.status == "expired" || (d != nil && d! <= 0) { return (tr("Free Trial"), "Your free trial has ended", 2) }
            if let d { return (tr("Free Trial"), "\(d) \(dayWord(d)) remaining of your free trial", d <= 2 ? 1 : 0) }
            return (tr("Free Trial"), "Free trial active", 0)
        case "half_year", "year":
            let label = a.plan == "half_year" ? "6 Months" : "1 Year"
            let d = daysRemaining(a.expiresAt)
            let date = a.expiresAt.map { String($0.prefix(10)) } ?? ""
            if a.status == "expired" || (d != nil && d! <= 0) {
                return (tr(label), "\(tr("Expired"))\(date.isEmpty ? "" : " • \(date)")", 2)
            }
            if let d, !date.isEmpty { return (tr(label), "\(tr("Expires")) \(date) • \(d) \(dayWord(d)) left", d <= 5 ? 1 : 0) }
            if !date.isEmpty { return (tr(label), "\(tr("Expires")) \(date)", 0) }
            return (tr(label), "Active", 0)
        default: return nil
        }
    }

    private func daysRemaining(_ iso: String?) -> Int? {
        guard let iso, !iso.isEmpty else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let exp = f.date(from: String(iso.prefix(10))), let today = f.date(from: f.string(from: Date())) else { return nil }
        return Int((exp.timeIntervalSince1970 - today.timeIntervalSince1970) / 86400) + 1
    }
}
