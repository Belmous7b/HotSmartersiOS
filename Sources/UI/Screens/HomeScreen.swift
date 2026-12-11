import SwiftUI

/// The one main screen: a single shared `SideRail` on the left and the selected
/// section (Home / Live / Movies / Series) on the right. Switching sections just
/// swaps the content in place — same bar everywhere, never a new page.
struct HomeScreen: View {
    var start: MainTab = .home
    @EnvironmentObject var router: Router
    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var activation: ActivationStore
    @Environment(\.cameraOnLeft) private var cameraOnLeft
    @Environment(\.layoutDirection) private var layoutDirection
    /// Stretch content into the trailing inset only when the camera isn't on that side.
    private var extendTrailing: Bool { layoutDirection == .rightToLeft ? !cameraOnLeft : cameraOnLeft }
    @State private var tab: MainTab

    @State private var showSupport = false
    @State private var showNotifs = false
    @State private var unread = 0

    private var notifications: [PanelNotification] { NotificationStore.all(activation.current?.notifications ?? []) }
    /// A not-yet-seen notification shown as a pop-up (once each).
    @State private var popup: PanelNotification?

    init(start: MainTab = .home) {
        self.start = start
        _tab = State(initialValue: start)
    }

    var body: some View {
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
        // Widen the content into the TRAILING (right) safe-area inset, which is the
        // no-camera side in the normal hold (camera/notch on the left). The rail
        // stays on the leading side inside the safe area, so the camera never covers
        // the menu; only the right pane (preview + guide) grows to the screen edge.
        // Only when that side has no camera: held the other way round, the notch is
        // on the right, so the content stays inside the safe area there.
        .ignoresSafeArea(.container, edges: extendTrailing ? Edge.Set.trailing : Edge.Set())
        .brandBackground()
        .appDialog(isPresented: $showSupport) { SupportDialog(support: activation.current?.support ?? SupportInfo()) { showSupport = false } }
        .appDialog(isPresented: $showNotifs) { NotificationsDialog(items: notifications) { showNotifs = false } }
        .appDialog(item: $popup) { n in
            AppDialogCard(title: n.title, icon: "bell.badge.fill", dismissText: tr("OK"), onDismiss: { popup = nil }) {
                Text(n.body).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            unread = NotificationStore.unreadCount(notifications)
            // Pop up anything new (first launch: the welcome message) once; it stays
            // unread — red dot on the bell — until the user opens Notifications.
            try? await Task.sleep(nanoseconds: 700_000_000)
            if popup == nil, let n = NotificationStore.nextPopup(notifications) {
                NotificationStore.markShown(n); popup = n
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .home:
            DashboardContent(
                onSearch: { router.push(.search) },
                onAccount: { router.push(.account) },
                onSettings: { router.push(.settings) },
                onPlay: { url, title, resumeId in router.push(.player(url: url, title: title, resumeId: resumeId)) },
                onOpenMovie: { item in
                    if item.type == .series && item.url.isEmpty { router.push(.series(id: item.id, title: item.name)) }
                    else { repo.detailItem = item; router.push(.movieDetail) }
                },
                onResume: resume,
                unread: unread,
                onAlerts: { showNotifs = true; NotificationStore.markAllRead(notifications); unread = 0 },
                onSupport: { showSupport = true }
            )
        case .live:
            LiveScreen(onFullscreenPlay: { url, title in router.push(.player(url: url, title: title, resumeId: "")) })
        case .movies:
            VodScreen(items: repo.movies, categories: repo.movieCategories, unitLabel: "movies", onClick: { item in
                repo.detailItem = item; router.push(.movieDetail)
            }, onResume: resume)
        case .series:
            VodScreen(items: repo.series, categories: repo.seriesCategories, unitLabel: "series", onClick: { item in
                if !item.url.isEmpty {
                    HistoryStore.record(HistoryItem(kind: .series, streamId: item.id, name: item.name, poster: item.poster, url: item.url, group: item.group))
                    router.push(.player(url: item.url, title: item.name, resumeId: item.id))
                } else {
                    router.push(.series(id: item.id, title: item.name))
                }
            }, onResume: resume)
        }
    }

    /// Continue Watching: open the title's page with the player on top, so Back from
    /// the player lands on the movie / series page and playback resumes where it stopped.
    private func resume(_ h: HistoryItem) {
        let play = Route.player(url: h.url, title: h.name, resumeId: h.streamId)
        PlayerLaunch.autoResume = true   // straight back to the exact spot, no prompt
        if h.kind == .movie {
            HistoryStore.currentSeries = nil
            repo.detailItem = repo.movies.first { $0.id == h.streamId }
                ?? VodItem(id: h.streamId, name: h.name, poster: h.poster, group: h.group, url: h.url, type: .movie)
            router.push([.movieDetail, play])
        } else if !h.parentId.isEmpty {
            HistoryStore.currentSeries = (id: h.parentId, name: h.parentName, poster: h.poster)
            router.push([.series(id: h.parentId, title: h.parentName), play])
        } else {
            router.push(play)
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
