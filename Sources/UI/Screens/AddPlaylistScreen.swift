import SwiftUI
import UIKit

/// Add/edit a playlist. Tabs: 0 = Upload via website, 1 = Xtream, 2 = M3U URL.
/// Mirrors the Android `AddPlaylistScreen`.
struct AddPlaylistScreen: View {
    var editId: String? = nil
    var lockType: String? = nil
    let onSaved: () -> Void
    var onWebsiteLoaded: (() -> Void)? = nil
    var onBack: (() -> Void)? = nil

    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var activation: ActivationStore

    @State private var tab: Int
    @State private var error: String?
    @State private var connecting = false
    @State private var savedId: String?

    @State private var name = ""
    @State private var host = ""
    @State private var user = ""
    @State private var pass = ""
    @State private var m3uUrl = ""
    @State private var epg = ""
    @State private var activeHost = 0

    private let locked: Bool

    init(editId: String?, lockType: String?, onSaved: @escaping () -> Void,
         onWebsiteLoaded: (() -> Void)? = nil, onBack: (() -> Void)? = nil) {
        self.editId = editId
        self.lockType = lockType
        self.onSaved = onSaved
        self.onWebsiteLoaded = onWebsiteLoaded
        self.onBack = onBack
        let lockedTab: Int? = lockType == "xtream" ? 1 : (lockType == "m3u" ? 2 : nil)
        self.locked = lockedTab != nil && editId == nil
        _tab = State(initialValue: lockedTab ?? 0)
        _savedId = State(initialValue: editId)
    }

    private var website: String {
        ApiKeys.panel.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").trimmingTrailingSlash()
    }
    private var qrUrl: String {
        "\(ApiKeys.panel.trimmingTrailingSlash())/?mac=\(DeviceId.get().urlEncoded)&key=\(DeviceId.key().urlEncoded)"
    }
    private let tabs = ["Upload via website", "Xtream Codes", "M3U URL"]

    var body: some View {
        ZStack {
            BrandBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: "arrow.left").font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white).frame(width: 40, height: 40, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer().frame(height: 6)
                    // APK header: the flame logo, then the page title underneath.
                    Image("logo").resizable().scaledToFit().frame(width: 48, height: 48)
                    Spacer().frame(height: 6)
                    Text(tr(headerTitle)).font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.textSecondary)
                    Spacer().frame(height: 20)

                    if tab != 0 {
                        field("Playlist name", text: $name)
                        Spacer().frame(height: 16)
                    }

                    if !locked {
                        // APK tabs: three equal tiles; the active one is crimson-tinted
                        // with a red rim and a short red underline under its label.
                        HStack(spacing: 12) {
                            ForEach(0..<tabs.count, id: \.self) { i in tabTile(i) }
                        }
                        .onChange(of: tab) { _ in error = nil }
                        Spacer().frame(height: 18)
                    }

                    tabContent
                    Spacer().frame(height: 16)
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(Color.hotRed)
                        Spacer().frame(height: 12)
                    }

                    Button { primaryTapped() } label: {
                        HStack(spacing: 10) {
                            if tab == 0 && editId == nil && !connecting {
                                Image(systemName: "icloud.and.arrow.down.fill").font(.system(size: 18, weight: .semibold))
                            }
                            Text(tr(buttonLabel)).font(.system(size: 18, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.hotRed)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .glow()
                    }
                    .buttonStyle(.plain)
                    .disabled(connecting)
                }
                .padding(24)
            }
            if connecting { ConnectingOverlay(isWebsite: tab == 0, isEdit: editId != nil) }
        }
        .onAppear(perform: prefill)
    }

    private var headerTitle: String {
        if editId != nil { return "Edit playlist" }
        if locked && tab == 1 { return "Add Xtream playlist" }
        if locked && tab == 2 { return "Add M3U playlist" }
        return "Add a playlist"
    }

    private var buttonLabel: String {
        if connecting { return tab == 0 ? "Checking…" : "Connecting…" }
        if editId != nil { return "Save changes" }
        if tab == 0 { return "Load my playlist" }
        return "Save & connect"
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case 0:
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Upload your playlist from our website, then come back and tap \"Load my playlist\"."))
                    .font(.system(size: 15)).foregroundStyle(Color.textSecondary)
                // Two columns: the copy fields on the left, the QR in the space to
                // their right (instead of stacked below).
                HStack(alignment: .center, spacing: 20) {
                    VStack(spacing: 10) {
                        if !website.isEmpty { copyField("Website", website) }
                        copyField("MAC address", DeviceId.get())
                        copyField("Device key", DeviceId.key())
                    }
                    .frame(maxWidth: .infinity)
                    if !website.isEmpty {
                        VStack(spacing: 10) {
                            QrCode(data: qrUrl, size: 140)
                                .padding(10)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(spacing: 1) {
                                Text(tr("Scan to open & manage")).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                                Text(tr("on the website")).font(.system(size: 12)).foregroundStyle(Color.textSecondary)
                            }
                            .multilineTextAlignment(.center)
                        }
                        .padding(14)
                        .frame(width: 200)
                        .apkCard(cornerRadius: 22)
                    }
                }
            }
        case 1:
            VStack(spacing: 12) {
                field("Server URL (http://host:port)", text: $host)
                field("Username", text: $user)
                secureField("Password", text: $pass)
                field("EPG / XMLTV URL (optional)", text: $epg)
            }
        default:
            VStack(spacing: 12) {
                field("M3U / M3U8 playlist URL", text: $m3uUrl)
                field("EPG / XMLTV URL (optional)", text: $epg)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        TextField("", text: text, prompt: Text(label).foregroundColor(Color.textSecondary))
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 54)
            .background(Color(hex: 0x1A1A1E).opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
    private func secureField(_ label: String, text: Binding<String>) -> some View {
        SecureField("", text: text, prompt: Text(label).foregroundColor(Color.textSecondary))
            .foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 54)
            .background(Color(hex: 0x1A1A1E).opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
    private func copyField(_ label: String, _ value: String) -> some View {
        Button {
            #if canImport(UIKit)
            UIPasteboard.general.string = value
            #endif
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(label)).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.textSecondary)
                    Text(value).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                Image(systemName: "doc.on.doc").font(.system(size: 18)).foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
            .background(Color(hex: 0x1A1A1E).opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func tabTile(_ i: Int) -> some View {
        let on = tab == i
        return Button { tab = i } label: {
            VStack(spacing: 5) {
                Text(tr(tabs[i])).font(.system(size: 15, weight: on ? .bold : .medium))
                    .foregroundStyle(on ? Color.white : Color.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Capsule().fill(on ? Color.hotRed : Color.clear).frame(width: 26, height: 3)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(on ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x4A0A14), Color(hex: 0x24070C)], startPoint: .topLeading, endPoint: .bottomTrailing))
                             : AnyShapeStyle(Color(hex: 0x1A1A1E).opacity(0.85)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(on ? Color.hotRed : Color.white.opacity(0.10), lineWidth: on ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func prefill() {
        guard let editId, let p = Prefs.playlist(editId) else { return }
        name = p.name; host = p.host; user = p.username; pass = p.password
        m3uUrl = p.url; epg = p.epgUrl; activeHost = p.activeHost
        tab = p.type == .website ? 0 : (p.type == .xtream ? 1 : 2)
    }

    private func primaryTapped() {
        if tab == 0 && editId == nil { loadFromWebsite() } else { save() }
    }

    private func save() {
        if tab == 0 { onSaved(); return }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { error = "Give this playlist a name."; return }
        let id = savedId ?? String(Int64(Date().timeIntervalSince1970 * 1000))
        let playlist: Playlist
        if tab == 1 {
            if host.isEmpty || user.isEmpty || pass.isEmpty { error = "Fill in host, username and password."; return }
            playlist = Playlist(id: id, name: name.trimmingCharacters(in: .whitespaces), type: .xtream,
                                host: host.trimmingCharacters(in: .whitespaces), username: user.trimmingCharacters(in: .whitespaces),
                                password: pass.trimmingCharacters(in: .whitespaces), epgUrl: epg.trimmingCharacters(in: .whitespaces), activeHost: activeHost)
        } else {
            if m3uUrl.isEmpty { error = "Paste your M3U URL."; return }
            playlist = Playlist(id: id, name: name.trimmingCharacters(in: .whitespaces), type: .m3u,
                                url: m3uUrl.trimmingCharacters(in: .whitespaces), epgUrl: epg.trimmingCharacters(in: .whitespaces), activeHost: activeHost)
        }
        let firstSave = savedId == nil && editId == nil
        if firstSave { Prefs.addPlaylist(playlist) } else { Prefs.updatePlaylist(playlist) }
        savedId = id

        Task {
            connecting = true; error = nil
            if !firstSave { repo.forget(id) }
            let ok = await repo.connect(playlist, force: !firstSave)
            await activation.pushPlaylists()
            connecting = false
            if ok { onSaved() } else { error = "Couldn't connect. Check your details — if it keeps failing, contact support." }
        }
    }

    private func loadFromWebsite() {
        Task {
            connecting = true; error = nil
            await activation.refresh()
            connecting = false
            if !Prefs.playlists().isEmpty { (onWebsiteLoaded ?? onSaved)() }
            else { error = "No playlist found yet. Upload it on our website first, then tap again." }
        }
    }
}

/// Full-screen "please wait" overlay shown while a playlist connects/loads.
struct ConnectingOverlay: View {
    let isWebsite: Bool
    let isEdit: Bool
    @EnvironmentObject var repo: ContentRepository

    var body: some View {
        let progress = repo.loadProgress
        let title = isWebsite ? "Checking your account…" : (isEdit ? "Reconnecting your playlist…" : "Connecting to your playlist…")
        let stageText: String = {
            if isWebsite { return "Please wait a moment…" }
            switch progress.stage {
            case "live": return "Loading live channels…"
            case "movies": return "Loading movies…"
            case "series": return "Loading series…"
            case "categories": return "Organising categories…"
            case "done": return "Almost ready…"
            default: return "Please wait a moment…"
            }
        }()
        var counts: [String] = []
        if progress.live > 0 { counts.append("Live \(progress.live)") }
        if progress.movies > 0 { counts.append("Movies \(progress.movies)") }
        if progress.series > 0 { counts.append("Series \(progress.series)") }

        return ZStack {
            Color.darkBg.opacity(0.94).ignoresSafeArea()
            VStack(spacing: 0) {
                BrandTitle(height: 52)
                Spacer().frame(height: 30)
                ProgressView().tint(.hotRed).scaleEffect(1.6)
                Spacer().frame(height: 26)
                Text(title).font(.title3.bold()).foregroundStyle(.white)
                Spacer().frame(height: 8)
                Text(stageText).font(.subheadline).foregroundStyle(Color.textSecondary)
                if !counts.isEmpty && !isWebsite {
                    Spacer().frame(height: 8)
                    Text(counts.joined(separator: "   ·   ")).font(.callout.bold()).foregroundStyle(Color.hotRed)
                }
            }
            .padding(24)
        }
    }
}
