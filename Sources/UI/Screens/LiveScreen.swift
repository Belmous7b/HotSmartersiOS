import SwiftUI
import AVKit

private enum LiveMode { case channels, favorites, folders }

/// Live TV: category/folder pane, channel list, and a preview player + EPG +
/// catch-up. Mirrors Android `LiveScreen`. `onFullscreenPlay` is used for catch-up.
struct LiveScreen: View {
    let onFullscreenPlay: (String, String) -> Void

    @EnvironmentObject var repo: ContentRepository
    @StateObject private var player = LivePlayer()      // inline preview
    @StateObject private var fsPlayer = LivePlayer()    // fullscreen (own surface — reliable)

    @State private var mode: LiveMode = .channels
    @State private var searchOpen = false
    @State private var query = ""
    @State private var selectedCat: String?
    @State private var selectedFolder: String?

    @State private var cur: LiveChannel?
    @State private var fullscreen = false
    @State private var showFavDialog = false
    @State private var epg: [EpgEntry] = []
    @State private var unlocked: Set<String> = []
    @State private var pendingCat: Category?
    @State private var folders: [FavFolder] = []
    @State private var favLive: [FavItem] = []
    @State private var refreshTick = 0
    @State private var showCatchup = false
    @State private var catchupList: [EpgProgramme]?
    @State private var catchupLoading = false
    @State private var showEpgDialog = false
    @State private var catCounts: [String: Int] = [:]

    // Fullscreen channel overlay + zapping (CHANNEL_OVERLAY_SPEC)
    @State private var fsListVisible = false
    @State private var fsCat: String?
    @State private var fsPendingCat: Category?
    @State private var zapChannel: LiveChannel?
    @State private var zapInfoVisible = false
    @State private var zapWork: DispatchWorkItem?
    @State private var infoHideWork: DispatchWorkItem?
    @State private var fsControlsVisible = true
    @State private var fsHideWork: DispatchWorkItem?
    @State private var fsChannelsCache: [LiveChannel] = []

    private var isXtream: Bool { repo.xtream != nil }

    /// Channels shown in the fullscreen overlay / used for zapping. Cached in
    /// `fsChannelsCache` (rebuilt only when the category or playlist changes) so the
    /// drawer doesn't re-filter the whole list on every render/animation frame.
    private func rebuildFsChannels() {
        fsChannelsCache = repo.live.filter { ch in
            let g = ch.group?.nonBlank ?? UNCATEGORIZED
            if let fsCat { return g == fsCat }
            return !isLockedChannel(ch)   // "All" hides locked-until-PIN channels
        }
    }

    /// Folders the user actually created (excludes the built-in Favorites folder),
    /// so Favorites never shows up as a folder in the Folders tab.
    private var customFolders: [FavFolder] { folders.filter { $0.id != FavoritesStore.defaultFolderId } }

    private func isLockedChannel(_ ch: LiveChannel) -> Bool {
        let gid = ch.group?.nonBlank ?? ""
        guard !gid.isEmpty else { return false }
        let catName = repo.liveCategories.first { $0.id == gid }?.name ?? gid
        return isLockedCategory(catName) && !unlocked.contains(gid)
    }

    private struct Row: Identifiable { let id: String; let name: String; let url: String; let logo: String?; let group: String?; let tvgId: String?; let archive: Bool }

    private var rows: [Row] {
        switch mode {
        case .channels:
            return repo.live.filter { ch in
                let g = ch.group?.nonBlank ?? UNCATEGORIZED
                return (selectedCat == nil || g == selectedCat) && (query.isEmpty || ch.name.range(of: query, options: .caseInsensitive) != nil)
            }.map { Row(id: $0.id, name: $0.name, url: $0.url, logo: $0.logo, group: $0.group, tvgId: $0.tvgId, archive: $0.archive) }
        case .favorites:
            return dedup(favLive).filter { query.isEmpty || $0.name.range(of: query, options: .caseInsensitive) != nil }
                .map { Row(id: $0.streamId, name: $0.name, url: $0.url, logo: $0.poster, group: $0.group, tvgId: nil, archive: false) }
        case .folders:
            return favLive.filter { $0.folderId == selectedFolder && (query.isEmpty || $0.name.range(of: query, options: .caseInsensitive) != nil) }
                .map { Row(id: $0.streamId, name: $0.name, url: $0.url, logo: $0.poster, group: $0.group, tvgId: nil, archive: false) }
        }
    }

    private var curIsFav: Bool {
        guard let id = cur?.id else { return false }
        return FavoritesStore.foldersContaining(.live, id).contains(FavoritesStore.defaultFolderId)
    }

    var body: some View {
        Group {
            if repo.live.isEmpty {
                EmptyStateView(tr("No live channels in this playlist."))
            } else {
                content
            }
        }
        // Transparent — the parent HomeScreen supplies the branded backdrop (APK look).
        .fullScreenCover(isPresented: $fullscreen) { fullscreenPlayer }
        .appDialog(isPresented: $showFavDialog) {
            if let c = cur {
                FavoriteDialog(kind: .live, streamId: c.id, name: c.name, poster: c.logo, url: c.url, group: c.group) {
                    showFavDialog = false; refreshTick += 1
                }
            }
        }
        .appDialog(item: $pendingCat) { cat in
            PinDialog(onDismiss: { pendingCat = nil }, onSuccess: { unlocked.insert(cat.id); selectedCat = cat.id; pendingCat = nil })
        }
        .appDialog(isPresented: $showCatchup) { catchupDialog }
        .appDialog(isPresented: $showEpgDialog) { epgDialog }
        .task { setup() }
        .onChange(of: repo.live.count) { _ in rebuildCounts() }
        .onChange(of: cur?.id) { _ in loadEpgAndPreview() }
        .onChange(of: refreshTick) { _ in reloadFavs() }   // favorite dialog path
        .onDisappear { player.teardown() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { searchOpen.toggle() } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                topChip(tr("Live"), mode == .channels) { mode = .channels }
                topChip(tr("Favorites"), mode == .favorites) { mode = .favorites }
                topChip(tr("Folders"), mode == .folders) { mode = .folders }
                Spacer()
                Button { Task { await repo.refresh(); rebuildCounts() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 40, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { if cur != nil { fullscreen = true } } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 40, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 6)
            if searchOpen { SearchField(query: $query).padding(.horizontal, 8).padding(.vertical, 4) }

            if mode == .folders && customFolders.isEmpty {
                EmptyStateView(tr("You don't have a folder yet."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Channels/Folders: categories | channel list | preview+guide.
                // Favorites has no categories, so it's a single channel column + preview.
                // Column widths follow the screen so SE (narrow) and Pro Max (wide)
                // both keep a usable preview.
                GeometryReader { g in
                    let w = g.size.width - 16
                    HStack(spacing: 10) {
                        if mode != .favorites {
                            leftPane.frame(width: (w * 0.22).clamped(118, 170))
                        }
                        middlePane.frame(width: mode == .favorites ? (w * 0.40).clamped(200, 320)
                                                                   : (w * 0.30).clamped(158, 230))
                        // Preview + guide take all remaining width, so the video is bigger.
                        rightPane.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 8).padding(.bottom, 8)
                    .frame(width: g.size.width, height: g.size.height)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var leftPane: some View {
        VStack(spacing: 0) {
        paneHeader(mode == .folders ? tr("Folders").uppercased() : tr("Categories").uppercased())
        ScrollView {
            LazyVStack(spacing: 2) {
                switch mode {
                case .channels:
                    menuRow(tr("All"), selectedCat == nil, count: repo.live.count) { selectedCat = nil }
                    ForEach(repo.liveCategories) { c in
                        menuRow(c.name, selectedCat == c.id, count: catCounts[c.id]) {
                            if isLockedCategory(c.name) && !unlocked.contains(c.id) { pendingCat = c } else { selectedCat = c.id }
                        }
                    }
                case .folders:
                    ForEach(customFolders) { f in menuRow(f.name, selectedFolder == f.id) { selectedFolder = f.id } }
                case .favorites:
                    Text("Favorites").font(.caption).foregroundStyle(Color.textSecondary).padding()
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 6)
        }
        }
        .livePanel()
    }

    private var middlePane: some View {
        let list = rows
        let pos = (list.firstIndex { $0.id == cur?.id }).map { $0 + 1 } ?? 0
        return VStack(spacing: 0) {
            paneHeader(tr("Channels").uppercased(), trailing: list.isEmpty ? nil : "\(pos) / \(list.count)")
            if list.isEmpty {
                Text(tr("Nothing here.")).font(.footnote).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(list) { row in channelRow(row) }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 6)
                }
            }
        }
        .livePanel()
    }

    /// APK panel header: a short crimson bar, a spaced uppercase title and an
    /// optional counter on the right ("1 / 10928").
    private func paneHeader(_ title: String, trailing: String? = nil) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color.hotRed).frame(width: 3, height: 15)
            Text(title).font(.system(size: 12, weight: .bold)).kerning(0.8)
                .foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            Spacer(minLength: 4)
            if let t = trailing {
                Text(t).font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.textSecondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
        .overlay(Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1), alignment: .bottom)
    }

    private var rightPane: some View {
        // Split the pane explicitly: the preview gets a fixed height (16:9, but
        // never more than ~62% of the pane) and the EPG fills ALL the rest — so
        // there is never any empty black space under the guide.
        GeometryReader { geo in
            let previewH = min(geo.size.width * 9.0 / 16.0, geo.size.height * 0.55)
            VStack(spacing: 10) {
                previewBox
                    .frame(width: geo.size.width, height: previewH)
                epgPanel
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Camera-safe edge fill: extend ONLY the pane's background surfaces
            // (black behind the preview, darkBg behind the guide — no text, no
            // buttons) into iOS's reserved trailing AND bottom insets, so neither
            // the screen's side edge nor the home-indicator strip underneath shows
            // an empty margin — they take the video/guide colour instead. Every
            // control and label stays inside the safe area, so the camera can never
            // cover anything and the preview keeps its exact size.
        }
    }

    private var previewBox: some View {
        ZStack(alignment: .bottom) {
            Color.black
            LivePlayerView(player: player)
            // The buttons shrink to fit the preview's width — they must never push
            // the pane wider than the screen (that cut off the right side).
            ViewThatFits(in: .horizontal) {
                previewControls(spacing: 16, size: 44)
                previewControls(spacing: 8, size: 38)
                previewControls(spacing: 4, size: 32)
            }
            .padding(.vertical, 8).padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func previewControls(spacing: CGFloat, size: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ctrlButton(curIsFav ? "heart.fill" : "heart", tint: .hotRed, size: size) { toggleFav() }
            ctrlButton("folder.badge.plus", size: size) { if cur != nil { showFavDialog = true } }
            if isXtream, cur?.archive == true { ctrlButton("clock.arrow.circlepath", size: size) { loadCatchup() } }
            if player.pipAvailable { ctrlButton("pip.enter", size: size) { player.startPiP() } }
            ctrlButton("arrow.clockwise", size: size) { reloadPreview() }
            ctrlButton("arrow.up.left.and.arrow.down.right", size: size) { fullscreen = true }
        }
    }

    private var epgPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(Color.hotRed).frame(width: 4, height: 16)
                Text(tr("Program Guide")).font(.subheadline.bold()).foregroundStyle(.white)
                Spacer()
                if let c = cur { Text(c.name).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1) }
                if !epg.isEmpty {
                    // Expand affordance — opens the full guide in a popup.
                    Button { showEpgDialog = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.bold()).foregroundStyle(Color.hotRed)
                            .frame(width: 34, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if !epg.isEmpty {
                let nowItem = epg.first { $0.nowPlaying }
                // The channel card scrolls WITH the guide, so on short phones the
                // programmes still get the space and can be scrolled right here.
                ScrollView(showsIndicators: true) {
                    // Tapping anywhere in the guide opens the full EPG popup.
                    VStack(alignment: .leading, spacing: 0) {
                        if let c = cur { liveChannelCard(c).padding(.bottom, 10) }
                        if let n = nowItem { Button { showEpgDialog = true } label: { epgNowCard(n) }.buttonStyle(.plain) }
                        let upcoming = epg.filter { $0 != nowItem }
                        if !upcoming.isEmpty {
                            Text(tr("UP NEXT")).font(.caption2.bold()).foregroundStyle(Color.textSecondary)
                                .padding(.top, 14).padding(.bottom, 4)
                            ForEach(Array(upcoming.enumerated()), id: \.offset) { _, e in
                                Button { showEpgDialog = true } label: { epgRow(e) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: .infinity)
            } else {
                if let c = cur { liveChannelCard(c) }
                Text(!isXtream && repo.epgUrl == nil ? tr("No EPG source in this playlist.") : tr("No EPG data for this channel."))
                    .font(.footnote).foregroundStyle(Color.textSecondary)
                    .padding(.leading, 4)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .livePanel()
    }

    /// APK guide card: the channel logo, a red ● LIVE tag, its name and category.
    private func liveChannelCard(_ c: LiveChannel) -> some View {
        HStack(spacing: 12) {
            RemoteImage(url: c.logo, contentMode: .fit, maxPixel: 120) {
                ZStack { Color.darkSurface2; Image(systemName: "tv").foregroundStyle(Color.textSecondary) }
            }
            .frame(width: 58, height: 58)
            .background(Color.black.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.hotRed, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle().fill(Color.hotRed).frame(width: 7, height: 7)
                    Text("LIVE").font(.system(size: 11, weight: .heavy)).foregroundStyle(Color.hotRed)
                }
                Text(c.name).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                if let g = c.group?.nonBlank {
                    let gName = repo.liveCategories.first { $0.id == g }?.name ?? g
                    Text(gName).font(.system(size: 12)).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            LinearGradient(colors: [Color.hotRed.opacity(0.16), Color.white.opacity(0.03)], startPoint: .leading, endPoint: .trailing),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func epgNowCard(_ e: EpgEntry) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text("● NOW").font(.caption2.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Color.hotRed).clipShape(RoundedRectangle(cornerRadius: 6))
                Text("\(e.start) – \(e.end)").font(.caption.bold()).foregroundStyle(Color.hotRed)
            }
            Text(e.title).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(2)
            if !e.description.isEmpty { Text(e.description).font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(3) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hotRed.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func epgRow(_ e: EpgEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(e.start).font(.caption.bold().monospacedDigit()).foregroundStyle(Color.hotRed.opacity(0.9)).frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                if !e.description.isEmpty { Text(e.description).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .overlay(Divider().background(Color.white.opacity(0.06)), alignment: .bottom)
    }

    /// The full program guide for the current channel, shown in a popup so the user
    /// can read the whole thing instead of the few lines that fit under the preview.
    private var epgDialog: some View {
        AppDialogCard(title: "\(tr("Program Guide")) • \(cur?.name ?? "")", dismissText: tr("Close"), onDismiss: { showEpgDialog = false }) {
            if epg.isEmpty {
                Text(tr("No EPG data for this channel.")).foregroundStyle(.white)
            } else {
                let nowItem = epg.first { $0.nowPlaying }
                if let n = nowItem { epgNowCard(n) }
                let upcoming = epg.filter { $0 != nowItem }
                if !upcoming.isEmpty {
                    Text(tr("UP NEXT")).font(.caption2.bold()).foregroundStyle(Color.textSecondary)
                        .padding(.top, 12).padding(.bottom, 2)
                    ForEach(Array(upcoming.enumerated()), id: \.offset) { _, e in epgRow(e) }
                }
            }
        }
    }

    private var catchupDialog: some View {
        AppDialogCard(title: "\(tr("Catch-up")) • \(cur?.name ?? "")", dismissText: tr("Close"), onDismiss: { showCatchup = false }) {
            if catchupLoading {
                HStack { ProgressView().tint(.hotRed); Text("  Loading…").foregroundStyle(.white) }
            } else if (catchupList ?? []).isEmpty {
                Text("No catch-up available for this channel.").foregroundStyle(.white)
            } else {
                ForEach(Array((catchupList ?? []).enumerated()), id: \.offset) { _, p in
                    Button {
                        if let id = cur?.id, let xc = repo.xtream {
                            let u = xc.catchupUrl(streamId: id, programme: p)
                            showCatchup = false
                            fullscreen = false   // leave the fullscreen cover before pushing the player
                            onFullscreenPlay(u, "\(cur?.name ?? "") • \(p.title)")
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title.isEmpty ? "Programme" : p.title).fontWeight(.bold).foregroundStyle(.white).lineLimit(1)
                            Text(catchupTime(p.startMs)).font(.caption).foregroundStyle(Color.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Fullscreen player with channel overlay + zapping

    private var fullscreenPlayer: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            LivePlayerView(player: fsPlayer)
                .ignoresSafeArea()

            // Transparent gesture-catcher above the video (VLC's view eats touches),
            // below the drawer / top bar — handles tap-to-toggle and swipe-to-zap.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    if fsListVisible { withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { fsListVisible = false } }
                    else { toggleFsControls() }
                }
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { v in
                            if v.startLocation.x < 40 && v.translation.width > 60 {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { fsListVisible = true }   // edge-swipe opens
                            } else if !fsListVisible {
                                if v.translation.height < -40 { zap(1) }        // swipe up → next
                                else if v.translation.height > 40 { zap(-1) }   // swipe down → previous
                            }
                        }
                )
                .ignoresSafeArea()

            if fsPlayer.isBuffering {
                ZStack {
                    VStack(spacing: 10) {
                        ProgressView().tint(.hotRed).scaleEffect(1.4)
                        Text(tr("Zapping…")).font(.caption.bold()).foregroundStyle(.white)
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            }

            if zapInfoVisible, let z = zapChannel ?? cur { fsInfoBar(z) }

            if fsPlayer.isError { fsToast(tr("Channel unavailable")) }

            if fsListVisible {
                fsDrawer.transition(.move(edge: .leading))
            }

            if fsControlsVisible { fsTopBar }   // auto-hides; tap video to toggle
        }
        .onAppear { player.pause(); if let c = cur { fsPlayer.load(url: c.url) }; rebuildFsChannels(); flashFsControls() }
        .onDisappear { fsPlayer.teardown(); if let c = cur { player.load(url: c.url); player.resume() } }
        .appDialog(item: $fsPendingCat) { cat in
            PinDialog(onDismiss: { fsPendingCat = nil },
                      onSuccess: { unlocked.insert(cat.id); fsCat = cat.id; fsPendingCat = nil })
        }
        .appDialog(isPresented: $showFavDialog) {
            if let c = cur {
                FavoriteDialog(kind: .live, streamId: c.id, name: c.name, poster: c.logo, url: c.url, group: c.group) {
                    showFavDialog = false; refreshTick += 1
                }
            }
        }
        .appDialog(isPresented: $showCatchup) { catchupDialog }
    }

    private var fsTopBar: some View {
        HStack(spacing: 10) {
            fsIconButton("arrow.left") {
                if fsListVisible { withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { fsListVisible = false } }
                else { fullscreen = false }
            }
            fsIconButton("list.bullet") { withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { fsListVisible.toggle() } }
            if let c = cur {
                Text(c.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.black.opacity(0.4), in: Capsule())
            }
            Spacer()
            // Same actions as the inline preview: favorite, add-to-folder, catch-up
            // (if the channel supports it), refresh, and exit fullscreen.
            fsIconButton(curIsFav ? "heart.fill" : "heart", tint: curIsFav ? .hotRed : .white) { toggleFav() }
            fsIconButton("folder.badge.plus") { if cur != nil { showFavDialog = true } }
            if isXtream, cur?.archive == true {
                fsIconButton("clock.arrow.circlepath") { loadCatchup() }
            }
            if fsPlayer.pipAvailable { fsIconButton("pip.enter") { fsPlayer.startPiP() } }
            fsIconButton("arrow.clockwise") { reloadPreview() }
            fsIconButton("arrow.down.right.and.arrow.up.left") { fullscreen = false }
        }
        .padding(16)
    }

    private func fsInfoBar(_ ch: LiveChannel) -> some View {
        let number = (fsChannelsCache.firstIndex { $0.id == ch.id }).map { $0 + 1 }
        let now = (ch.id == cur?.id) ? epg.first(where: { $0.nowPlaying }) : nil
        return VStack {
            Spacer()
            HStack(spacing: 12) {
                if let number {
                    Text("\(number)").font(.title3.bold()).foregroundStyle(Color.hotRed)
                        .frame(minWidth: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(ch.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if let now { Text("\(tr("Now")): \(now.title)").font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1) }
                }
                Spacer()
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(maxWidth: 520, alignment: .leading)
            .glass(cornerRadius: 16, alpha: 0.75)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }

    private func fsToast(_ text: String) -> some View {
        VStack {
            Spacer()
            Text(text).font(.subheadline.bold()).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Color.black.opacity(0.75), in: Capsule())
                .padding(.bottom, 90)
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }

    private var fsDrawer: some View {
        // Two panes: categories (left) | channels (right). Picking a category only
        // refills the channel pane — the video behind keeps playing untouched.
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    fsCatRow(tr("All"), fsCat == nil) { fsCat = nil }
                    ForEach(repo.liveCategories) { c in
                        fsCatRow(c.name, fsCat == c.id) {
                            if isLockedCategory(c.name) && !unlocked.contains(c.id) { fsPendingCat = c }
                            else { fsCat = c.id }
                        }
                    }
                }
            }
            .frame(width: 178)
            .background(Color.darkSurface.opacity(0.28))

            Divider().background(Color.dividerColor)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(fsChannelsCache) { ch in fsChannelRow(ch).id(ch.id) }
                    }
                }
                .onAppear { if let id = cur?.id { DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) } } }
                .onChange(of: fsCat) { _ in
                    rebuildFsChannels()
                    DispatchQueue.main.async {
                        if let id = cur?.id, fsChannelsCache.contains(where: { $0.id == id }) { proxy.scrollTo(id, anchor: .center) }
                        else if let first = fsChannelsCache.first?.id { proxy.scrollTo(first, anchor: .top) }
                    }
                }
            }
            .frame(width: 320)
        }
        .frame(maxHeight: .infinity)
        // ~30% opaque so the live video stays clearly visible behind the drawer.
        .background(Color.darkBg.opacity(0.3))
        .overlay(Rectangle().frame(width: 1).foregroundStyle(Color.dividerColor), alignment: .trailing)
        .ignoresSafeArea(edges: .bottom)
    }

    private func fsChannelRow(_ ch: LiveChannel) -> some View {
        let selected = cur?.id == ch.id
        return Button { playChannel(ch, flash: false) } label: {
            HStack(spacing: 10) {
                RemoteImage(url: ch.logo, contentMode: .fit, maxPixel: 90)
                    .frame(width: 42, height: 30)
                Text(ch.name).font(.footnote).fontWeight(selected ? .bold : .regular)
                    .foregroundStyle(selected ? Color.hotRed : .white).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                metaBadges(tvgId: ch.tvgId, archive: ch.archive)
            }
            .padding(.horizontal, 12).padding(.vertical, 13)
            .background(selected ? Color.hotRed.opacity(0.18) : .clear)
        }
        .buttonStyle(.plain)
        .overlay(Divider().background(Color.white.opacity(0.06)), alignment: .bottom)
    }

    private func fsCatRow(_ label: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.footnote).fontWeight(selected ? .bold : .regular)
                .foregroundStyle(selected ? Color.hotRed : .white).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 15)
                .background(selected ? Color.hotRed.opacity(0.18) : .clear)
        }
        .buttonStyle(.plain)
        .overlay(Divider().background(Color.white.opacity(0.06)), alignment: .bottom)
    }

    private func fsIconButton(_ system: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system).font(.title3).foregroundStyle(tint)
                .frame(width: 44, height: 44).background(Color.black.opacity(0.4), in: Circle())
        }
        .buttonStyle(.plain)
    }

    /// Switch to a channel in place (swaps the stream on the running player).
    private func playChannel(_ ch: LiveChannel, flash: Bool) {
        cur = ch   // onChange(cur) → player.load(url:) swaps the source in place + reloads EPG
        HistoryStore.record(HistoryItem(kind: .live, streamId: ch.id, name: ch.name, poster: ch.logo, url: ch.url, group: ch.group))
        if flash { zapChannel = ch; showInfoBar() }
    }

    /// Zap to previous (-1) / next (+1) within the overlay's current list, wrapping,
    /// debounced so rapid zapping only actually loads the channel you land on.
    private func zap(_ delta: Int) {
        let list = fsChannelsCache
        guard !list.isEmpty else { return }
        let ref = zapChannel ?? cur
        let idx = ref.flatMap { r in list.firstIndex { $0.id == r.id } } ?? -1
        let n = (((idx < 0 ? 0 : idx + delta) % list.count) + list.count) % list.count
        let next = list[n]
        zapChannel = next
        showInfoBar()
        zapWork?.cancel()
        let work = DispatchWorkItem { playChannel(next, flash: false) }
        zapWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func toggleFsControls() {
        if fsControlsVisible { fsHideWork?.cancel(); withAnimation { fsControlsVisible = false } }
        else { flashFsControls() }
    }

    private func flashFsControls() {
        withAnimation { fsControlsVisible = true }
        fsHideWork?.cancel()
        let w = DispatchWorkItem { withAnimation { fsControlsVisible = false } }
        fsHideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    private func showInfoBar() {
        withAnimation(.easeIn(duration: 0.15)) { zapInfoVisible = true }
        infoHideWork?.cancel()
        let w = DispatchWorkItem { withAnimation(.easeOut(duration: 0.3)) { zapInfoVisible = false } }
        infoHideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: w)
    }

    // MARK: rows & chips

    private func topChip(_ label: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 14, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? .white : Color.textSecondary)
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(selected ? Color.hotRed : Color.white.opacity(0.04), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(selected ? 0 : 0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func menuRow(_ name: String, _ selected: Bool, count: Int? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // Full name, wrapped onto up to 3 lines — no animation, nothing cut.
                Text(name).font(.system(size: 13, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Color.hotRed : .white)
                    .lineLimit(3).minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let n = count {
                    Text(n > 9999 ? "9999+" : "\(n)")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(selected ? .white : Color.textSecondary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(selected ? Color.hotRed : Color.white.opacity(0.08), in: Capsule())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(selectedRowBackground(selected))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// APK selected row: a rounded dark-red fill with a short crimson marker on the left.
    @ViewBuilder private func selectedRowBackground(_ selected: Bool) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.hotRed.opacity(0.20))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(Color.hotRed).frame(width: 3, height: 26)
                }
        }
    }

    /// A channel has EPG when it carries an EPG channel id (Xtream `epg_channel_id`
    /// or M3U `tvg-id`) AND a guide source exists (the Xtream panel always has one;
    /// an M3U needs an EPG URL).
    private func hasEpg(_ tvgId: String?) -> Bool {
        guard let t = tvgId?.nonBlank, !t.isEmpty else { return false }
        return isXtream || repo.epgUrl != nil
    }

    /// EPG badge (if the channel has guide data) + catch-up badge (if it supports
    /// archive). Both show side by side when a channel has both.
    @ViewBuilder private func metaBadges(tvgId: String?, archive: Bool) -> some View {
        if hasEpg(tvgId) {
            Image(systemName: "calendar")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.hotOrange)
                .padding(4)
                .background(Color.hotOrange.opacity(0.15), in: Circle())
        }
        if archive {
            // Clean catch-up badge on channels that support it.
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.hotRed)
                .padding(4)
                .background(Color.hotRed.opacity(0.15), in: Circle())
        }
    }

    private func channelRow(_ row: Row) -> some View {
        let selected = cur?.id == row.id
        return Button {
            if selected { fullscreen = true } else { selectRow(row) }
        } label: {
            HStack(spacing: 10) {
                RemoteImage(url: row.logo, contentMode: .fit, maxPixel: 80) {
                    Image(systemName: "tv").font(.system(size: 13)).foregroundStyle(Color.textSecondary.opacity(0.6))
                }
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? Color.hotRed : Color.white.opacity(0.06), lineWidth: selected ? 1.5 : 1))
                Text(row.name).font(.system(size: 13, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Color.hotRed : .white)
                    .lineLimit(3).minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                metaBadges(tvgId: row.tvgId, archive: row.archive)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selectedRowBackground(selected))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func ctrlButton(_ system: String, tint: Color = .white, size: CGFloat = 44, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system).font(.system(size: size * 0.41, weight: .semibold)).foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Color.black.opacity(0.55), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: actions

    private func rebuildCounts() {
        var m: [String: Int] = [:]
        for ch in repo.live { m[ch.group?.nonBlank ?? UNCATEGORIZED, default: 0] += 1 }
        catCounts = m
    }

    private func setup() {
        rebuildCounts()
        folders = FavoritesStore.folders()
        favLive = FavoritesStore.items().filter { $0.kind == .live }
        if mode == .folders && selectedFolder == nil { selectedFolder = customFolders.first?.id }
        if cur == nil {
            // Resume the last-watched live channel for this playlist, else the first.
            let lastLive = HistoryStore.recent().first { $0.kind == .live }
            let start = lastLive.flatMap { l in repo.live.first { $0.id == l.streamId } } ?? repo.live.first
            if let s = start { selectRow(Row(id: s.id, name: s.name, url: s.url, logo: s.logo, group: s.group, tvgId: s.tvgId, archive: s.archive)) }
        }
        Task {
            if !isXtream, let url = repo.epgUrl, !Epg.shared.isLoadedFor(url) {
                await Epg.shared.load(url)
                loadEpgAndPreview()
            }
        }
    }

    private func selectRow(_ row: Row) {
        cur = LiveChannel(id: row.id, name: row.name, logo: row.logo, group: row.group, url: row.url, tvgId: row.tvgId, archive: row.archive)
        HistoryStore.record(HistoryItem(kind: .live, streamId: row.id, name: row.name, poster: row.logo, url: row.url, group: row.group))
    }

    private func loadEpgAndPreview() {
        guard let c = cur else { return }
        // Switch the stream in place on whichever surface is showing.
        if fullscreen { fsPlayer.load(url: c.url) } else { player.load(url: c.url) }
        Task {
            if isXtream { epg = await repo.xtream?.getShortEpg(streamId: c.id) ?? [] }
            else { epg = Epg.shared.forChannel(c.tvgId) }
        }
    }

    private func reloadPreview() {
        guard let c = cur else { return }
        if fullscreen { fsPlayer.load(url: c.url, force: true) } else { player.load(url: c.url, force: true) }
    }

    private func toggleFav() {
        guard let c = cur else { return }
        if curIsFav { FavoritesStore.removeFrom(FavoritesStore.defaultFolderId, .live, c.id) }
        else { FavoritesStore.addTo(FavoritesStore.defaultFolderId, FavItem(folderId: FavoritesStore.defaultFolderId, kind: .live, streamId: c.id, name: c.name, poster: c.logo, url: c.url, group: c.group)) }
        reloadFavs()
        refreshTick += 1
    }

    /// Re-read favorites/folders so the Favorites tab updates instantly after a
    /// favorite/unfavorite (no need to leave and come back).
    private func reloadFavs() {
        favLive = FavoritesStore.items().filter { $0.kind == .live }
        folders = FavoritesStore.folders()
    }

    private func loadCatchup() {
        guard let id = cur?.id else { return }
        catchupLoading = true; showCatchup = true
        Task {
            catchupList = await repo.xtream?.getArchiveEpg(streamId: id) ?? []
            catchupLoading = false
        }
    }

    private func dedup(_ list: [FavItem]) -> [FavItem] {
        var seen = Set<String>(); return list.filter { seen.insert($0.streamId).inserted }
    }

    private func catchupTime(_ ms: Int64) -> String {
        let f = DateFormatter(); f.dateFormat = "EEE dd MMM • HH:mm"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
}


private extension View {
    /// APK Live panel: a rounded, translucent dark card with a hairline rim that
    /// floats on the branded backdrop.
    func livePanel() -> some View {
        self
            .background(Color(hex: 0x111114).opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.05), lineWidth: 1))
    }
}
