import SwiftUI

/// The one main screen: a single shared `SideRail` on the left and the selected
/// section (Home / Live / Movies / Series) on the right. Switching sections just
/// swaps the content in place — same bar everywhere, never a new page.
struct HomeScreen: View {
    var start: MainTab = .home
    @EnvironmentObject var router: Router
    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var activation: ActivationStore
    @State private var tab: MainTab

    @State private var showSupport = false
    @State private var showNotifs = false
    @State private var unread = 0

    private var notifications: [PanelNotification] { activation.current?.notifications ?? [] }

    init(start: MainTab = .home) {
        self.start = start
        _tab = State(initialValue: start)
    }

    var body: some View {
        // Full-bleed layout: the content spans the WHOLE screen width and only the
        // side that actually carries the camera notch is inset. The app supports
        // both landscape orientations, so the notch can be on either side — we read
        // the real safe-area insets and inset only the larger (notch) side. The
        // opposite side (home-indicator edge, no camera) reaches the physical edge,
        // so there is no empty strip there, and the camera never covers content.
        GeometryReader { geo in
            let ins = geo.safeAreaInsets
            let notchLeading = ins.leading >= ins.trailing
            HStack(spacing: 0) {
                SideRail(
                    selected: tab, unread: unread,
                    onHome: { tab = .home },
                    onLive: { tab = .live },
                    onMovies: { tab = .movies },
                    onSeries: { tab = .series },
                    onWatchLater: { router.push(.watchLater) },
                    onPlaylist: { router.reset(to: .playlists) },
                    onSupport: { showSupport = true },
                    onAlerts: { showNotifs = true; NotificationStore.markAllRead(notifications); unread = 0 }
                )
                VStack(spacing: 0) {
                    if demoActive { DemoBanner() }
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, tab == .home ? 0 : 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.leading, notchLeading ? ins.leading : 0)
            .padding(.trailing, notchLeading ? 0 : ins.trailing)
            .padding(.top, ins.top)
            .padding(.bottom, ins.bottom)
        }
        .ignoresSafeArea()
        .background(Color.darkBg.ignoresSafeArea())
        .appDialog(isPresented: $showSupport) { SupportDialog(support: activation.current?.support ?? SupportInfo()) { showSupport = false } }
        .appDialog(isPresented: $showNotifs) { NotificationsDialog(items: notifications) { showNotifs = false } }
        .task { unread = NotificationStore.unreadCount(notifications) }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .home:
            DashboardContent(
                onSearch: { router.push(.search) },
                onAccount: { router.push(.account) },
                onSettings: { router.push(.settings) },
                onPlay: { url, title, resumeId in router.push(.player(url: url, title: title, resumeId: resumeId)) },
                onOpenMovie: { item in repo.detailItem = item; router.push(.movieDetail) }
            )
        case .live:
            LiveScreen(onFullscreenPlay: { url, title in router.push(.player(url: url, title: title, resumeId: "")) })
        case .movies:
            VodScreen(items: repo.movies, categories: repo.movieCategories, unitLabel: "movies") { item in
                repo.detailItem = item; router.push(.movieDetail)
            }
        case .series:
            VodScreen(items: repo.series, categories: repo.seriesCategories, unitLabel: "series") { item in
                if !item.url.isEmpty {
                    HistoryStore.record(HistoryItem(kind: .series, streamId: item.id, name: item.name, poster: item.poster, url: item.url, group: item.group))
                    router.push(.player(url: item.url, title: item.name, resumeId: item.id))
                } else {
                    router.push(.series(id: item.id, title: item.name))
                }
            }
        }
    }

    private var demoActive: Bool {
        if repo.isBuiltInDemo { return false }   // intentional Demo — no warning banner
        switch tab {
        case .live: return repo.demoLive
        case .movies: return repo.demoMovies
        case .series: return repo.demoSeries
        case .home: return false   // dashboard shows its own banner
        }
    }
}

/// Amber notice shown when a section is filled with built-in demo content because
/// the real playlist returned nothing yet.
struct DemoBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
            Text(tr("Sample content — this playlist has no channels yet. Contact your provider to activate."))
                .font(.caption.bold()).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color.hotOrange)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 8).padding(.top, 4)
    }
}
