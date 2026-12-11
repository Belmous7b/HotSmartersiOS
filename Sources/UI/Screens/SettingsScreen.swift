import SwiftUI

/// Settings: playback, app, account/activation and about, plus Disconnect.
/// Mirrors Android `SettingsScreen`.
struct SettingsScreen: View {
    let onBack: () -> Void
    let onDisconnect: () -> Void

    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var i18n: I18n
    @EnvironmentObject var activation: ActivationStore

    @State private var autoNext = Prefs.autoPlayNext()
    @State private var audioLang = Prefs.audioLang()
    @State private var subLang = Prefs.subtitleLang()
    @State private var videoFit = Prefs.videoFit()
    @State private var startScreen = Prefs.startScreen()
    @State private var parentalSet = Prefs.parentalCode() != nil
    @State private var speed = "Not tested"

    @State private var picker: String?
    @State private var showLanguage = false
    @State private var showParental = false
    @State private var parentalCode = ""
    @State private var hasParental = Prefs.parentalCode() != nil

    private let langs: [(String, String)] = [
        ("Default", ""), ("English", "en"), ("French", "fr"), ("Arabic", "ar"),
        ("Spanish", "es"), ("German", "de"), ("Italian", "it"), ("Portuguese", "pt"), ("Turkish", "tr")
    ]
    private var subLangs: [(String, String)] { [("Off", "")] + langs.dropFirst() }

    private var plan: String { activation.current?.plan ?? "" }
    private var planLabel: String {
        switch plan { case "half_year": return "6 Months"; case "year": return "1 Year"
        case "lifetime": return "Lifetime"; case "trial": return "Trial"; case "": return "—"; default: return plan }
    }
    private var expiry: String {
        if plan == "lifetime" { return "Lifetime" }
        if let e = activation.current?.expiresAt { return String(e.prefix(10)) }
        return "—"
    }
    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }
    private var website: String {
        ApiKeys.panel.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").trimmingTrailingSlash()
    }

    var body: some View {
        VStack(spacing: 0) {
            ApkTopBar(title: tr("Settings"), onBack: onBack)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    group("play.circle.fill", tr("Playback")) {
                        toggleRow("forward.end.fill", tr("Auto-play next episode"), tr("Start the next episode automatically"), $autoNext) { Prefs.setAutoPlayNext($0) }
                        pickerRow("music.note", tr("Audio language"), name(audioLang, langs)) { picker = "audio" }
                        pickerRow("captions.bubble.fill", tr("Subtitle language"), name(subLang, subLangs)) { picker = "sub" }
                        pickerRow("aspectratio", tr("Video fit"), videoFit, last: true) { picker = "fit" }
                    }
                    group("slider.horizontal.3", tr("App")) {
                        pickerRow("house.fill", tr("Start screen"), startScreen == "Live" ? tr("Live TV") : tr("Home")) { picker = "start" }
                        pickerRow("globe", tr("App language"), i18n.current) { showLanguage = true }
                        pickerRow("lock.fill", tr("Parental code"), hasParental ? tr("Enabled") : tr("Not set")) { parentalCode = ""; showParental = true }
                        actionRow("arrow.clockwise", tr("Clear cache & refresh"), tr("Reload channels, movies and series")) {
                            CacheUtil.clear(); Task { await repo.refresh() }
                        }
                        actionRow("speedometer", tr("Test internet speed"), speed) {
                            speed = tr("Testing…")
                            Task { let m = await NetworkSpeed.measureMbps(); speed = m != nil ? String(format: "%.1f Mbps", m!) : "Unavailable" }
                        }
                        actionRow("arrow.down.circle", tr("Check for updates"), tr("Open the website for the latest version"), last: true) {
                            SupportLinks.open(ApiKeys.panel)
                        }
                    }
                    group("person.crop.circle.fill", tr("Account & activation")) {
                        infoRow(tr("Subscription"), planLabel)
                        infoRow(tr("Expires"), expiry)
                        infoRow("MAC", DeviceId.get())
                        infoRow(tr("Key"), DeviceId.key())
                    }
                    group("info.circle.fill", tr("About")) {
                        infoRow(tr("App"), "Hot Smarters Player")
                        infoRow(tr("Version"), appVersion)
                        infoRow(tr("Website"), website)
                        infoRow(tr("Library"), "\(repo.live.count) live • \(repo.movies.count) movies • \(repo.series.count) series")
                    }
                    Button { repo.clear(); onDisconnect() } label: {
                        Text(tr("Disconnect")).fontWeight(.bold).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50).background(Color.hotRed).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
            }
        }
        .brandBackground()
        .appDialog(item: Binding(get: { picker }, set: { picker = $0 })) { which in pickerDialog(which) }
        .appDialog(isPresented: $showLanguage) {
            AppOptionDialog(title: tr("App language"), options: I18n.languages.map { ($0.display, $0.display) }, current: i18n.current, onDismiss: { showLanguage = false }) { lang in
                i18n.set(lang); showLanguage = false
            }
        }
        .appDialog(isPresented: $showParental) { parentalDialog }
    }

    @ViewBuilder
    private func pickerDialog(_ which: String) -> some View {
        switch which {
        case "audio":
            AppOptionDialog(title: tr("Audio language"), options: langs, current: audioLang, onDismiss: { picker = nil }) { audioLang = $0; Prefs.setAudioLang($0); picker = nil }
        case "sub":
            AppOptionDialog(title: tr("Subtitle language"), options: subLangs, current: subLang, onDismiss: { picker = nil }) { subLang = $0; Prefs.setSubtitleLang($0); picker = nil }
        case "fit":
            AppOptionDialog(title: tr("Video fit"), options: [("Fit (keep shape)", "Fit"), ("Fill (crop edges)", "Fill"), ("Stretch", "Stretch")], current: videoFit, onDismiss: { picker = nil }) { videoFit = $0; Prefs.setVideoFit($0); picker = nil }
        default:
            AppOptionDialog(title: tr("Start screen"), options: [(tr("Home"), "Home"), (tr("Live TV"), "Live")], current: startScreen, onDismiss: { picker = nil }) { startScreen = $0; Prefs.setStartScreen($0); picker = nil }
        }
    }

    private var parentalDialog: some View {
        AppDialogCard(
            title: hasParental ? tr("Change parental code") : tr("Set parental code"),
            confirmText: tr("Save"),
            onConfirm: { if parentalCode.count >= 4 { Prefs.setParentalCode(parentalCode); hasParental = true; showParental = false } },
            confirmEnabled: parentalCode.count >= 4,
            dismissText: hasParental ? tr("Remove") : tr("Cancel"),
            onDismissClick: hasParental ? { Prefs.setParentalCode(nil); hasParental = false; showParental = false } : nil,
            onDismiss: { showParental = false }
        ) {
            SecureField(tr("4-digit code"), text: $parentalCode)
                .keyboardType(.numberPad)
                .onChange(of: parentalCode) { v in parentalCode = String(v.filter { $0.isNumber }.prefix(6)) }
                .padding(12).background(Color.darkSurface2).clipShape(RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white)
        }
    }

    // MARK: rows

    private func group<C: View>(_ icon: String, _ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ApkSectionHeader(icon: icon, title: title)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 16).padding(.vertical, 4)
                .apkCard()
        }
    }

    private func rowDivider(_ last: Bool) -> some View {
        Rectangle().fill(last ? Color.clear : Color.white.opacity(0.07)).frame(height: 1)
    }

    private func toggleRow(_ icon: String, _ title: String, _ subtitle: String, _ value: Binding<Bool>, onChange: @escaping (Bool) -> Void) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ApkIconTile(icon: icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16)).foregroundStyle(.white)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; onChange($0) }))
                    .labelsHidden().tint(.hotRed)
            }
            .padding(.vertical, 12)
            rowDivider(false)
        }
    }

    private func pickerRow(_ icon: String, _ title: String, _ value: String, last: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    ApkIconTile(icon: icon)
                    Text(title).font(.system(size: 16)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 8)
                    ApkValuePill(text: value)
                }
                .padding(.vertical, 11)
                .contentShape(Rectangle())
                rowDivider(last)
            }
        }
        .buttonStyle(.plain)
    }

    private func actionRow(_ icon: String, _ title: String, _ subtitle: String, last: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    ApkIconTile(icon: icon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 16)).foregroundStyle(.white)
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(Color.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.textSecondary)
                }
                .padding(.vertical, 11)
                .contentShape(Rectangle())
                rowDivider(last)
            }
        }
        .buttonStyle(.plain)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Color.textSecondary).font(.system(size: 15))
            Spacer()
            Text(value).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.vertical, 10)
    }

    private func name(_ code: String, _ opts: [(String, String)]) -> String {
        opts.first { $0.1 == code }?.0 ?? opts.first?.0 ?? ""
    }
}
