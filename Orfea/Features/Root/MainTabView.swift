import SwiftUI
import PlexKit

enum AppTab: Hashable {
    case home, library, search
    // Sidebar only (iPad and Mac), as in Apple Music.
    case artists, albums, songs, downloaded, playlists
    case playlist(String)
}

/// The Apple Music–style shell: tabs on iPhone; on iPad and Mac a sidebar with the
/// library's sections and every playlist. Mini player always at hand.
struct MainTabView: View {
    @State private var router = PageRouter()

    var body: some View {
        Group {
            #if os(iOS)
            if UIDevice.current.userInterfaceIdiom == .phone {
                PhoneTabView()
            } else {
                AdaptiveTabView().modifier(FollowsPageScheme())
            }
            #else
            AdaptiveTabView()
            #endif
        }
        .playerChrome()
        .connectsPlayback()
        .environment(router)
    }
}

#if os(iOS)
/// iPad: the sidebar and the mini player take the light or dark of the tinted page they
/// float over, as the iPhone's tab bar does, and its white or black for their icons.
private struct FollowsPageScheme: ViewModifier {
    @State private var schemes = PageSchemes()
    @Environment(\.colorScheme) private var system
    @Environment(AppSettings.self) private var settings

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, schemes.current ?? system)
            // The sidebar's icons too, white or black like the page's buttons: the accent
            // would vanish into a cover of the same colour.
            .tint(schemes.current.map { $0 == .dark ? Color.white : Color.black } ?? settings.look.accent.color)
            .environment(schemes)
            .animation(.easeInOut(duration: 0.4), value: schemes.current)
    }
}
#endif

/// iPad and Mac: tabs that turn into a sidebar listing the library and every playlist.
private struct AdaptiveTabView: View {
    @Environment(Library.self) private var library

    @State private var selection: AppTab = .home

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                PlexStack { HomeView() }
            }
            #if os(iOS)
            // The sidebar lists the library's sections instead (and the Mac has only the sidebar).
            Tab("Library", systemImage: "square.stack.fill", value: AppTab.library) {
                PlexStack { LibraryView() }
            }
            .defaultVisibility(.hidden, for: .sidebar)
            #endif
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                PlexStack { SearchView() }
            }

            TabSection("Library") {
                Tab("Playlists", systemImage: "music.note.list", value: AppTab.playlists) {
                    PlexStack { PlaylistsView() }
                }
                .tabPlacement(.sidebarOnly)
                Tab("Artists", systemImage: "music.microphone", value: AppTab.artists) {
                    PlexStack { ArtistsView() }
                }
                .tabPlacement(.sidebarOnly)
                Tab("Albums", systemImage: "square.stack", value: AppTab.albums) {
                    PlexStack { AlbumsView() }
                }
                .tabPlacement(.sidebarOnly)
                Tab("Songs", systemImage: "music.note", value: AppTab.songs) {
                    PlexStack { SongsView() }
                }
                .tabPlacement(.sidebarOnly)
                Tab("Downloaded", systemImage: "arrow.down.circle", value: AppTab.downloaded) {
                    PlexStack { DownloadedView() }
                }
                .tabPlacement(.sidebarOnly)
            }

            // Each playlist, one click away, when there are any.
            if !library.playlists.isEmpty {
                TabSection("Playlists") {
                    ForEach(library.playlists) { playlist in
                        Tab(playlist.title, systemImage: "music.note.list", value: AppTab.playlist(playlist.id)) {
                            PlexStack { PlaylistDetailView(playlist: playlist) }
                        }
                        .tabPlacement(.sidebarOnly)
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .task {
            await library.reloadPlaylists()
        }
    }
}

#if os(iOS)
/// iPhone: the tabs the user chose, in their order, then Search; coloured, filled or
/// outlined, named or not, as set in Personalization.
private struct PhoneTabView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library

    @State private var selection: AppTab = .home
    @State private var coverPalette: ArtworkPalette?

    var body: some View {
        let look = settings.look
        let tabs = look.tabBar.shown
        TabView(selection: $selection) {
            ForEach(tabs) { tab in
                Tab(value: tab.appTab) {
                    page(tab)
                } label: {
                    label(tab.title, systemImage: tab.systemImage)
                }
            }
            Tab(value: AppTab.search, role: .search) {
                PlexStack { SearchView() }
                    .tint(pageTint)
            } label: {
                label("Search", systemImage: "magnifyingglass")
            }
        }
        .tint(barTint)
        .onChange(of: tabs) { _, tabs in
            // The tab being looked at was taken out of the bar.
            if selection != .search, !tabs.contains(where: { $0.appTab == selection }) {
                selection = tabs[0].appTab
            }
        }
        .task(id: look.tabTint == .artwork ? player.current?.artworkPath : nil) {
            guard look.tabTint == .artwork else { return }
            let palette = await PaletteCache.shared.palette(for: player.current?.artworkPath, library: library)
            withAnimation(.smooth) { coverPalette = palette }
        }
    }

    @ViewBuilder
    private func page(_ tab: BarTab) -> some View {
        Group {
            switch tab {
            case .home: PlexStack { HomeView() }
            case .library: PlexStack { LibraryView() }
            case .playlists: PlexStack { PlaylistsView() }
            case .artists: PlexStack { ArtistsView() }
            case .albums: PlexStack { AlbumsView() }
            case .songs: PlexStack { SongsView() }
            case .downloaded: PlexStack { DownloadedView() }
            }
        }
        // The bar's colour is the bar's only: pages keep the app's.
        .tint(pageTint)
    }

    /// The bar fills SF Symbols and always shows names on its own, so the options are
    /// honoured by what's handed to it: an outline is a ready-made image it can't fill,
    /// and "icons only" a label with the name kept for VoiceOver alone.
    @ViewBuilder
    private func label(_ title: LocalizedStringKey, systemImage: String) -> some View {
        let icon = icon(systemImage)
        if settings.look.tabLabels == .shown {
            Label { Text(title) } icon: { icon }
        } else {
            icon.accessibilityLabel(Text(title))
        }
    }

    private func icon(_ name: String) -> Image {
        if settings.look.tabSymbols == .outline, let image = UIImage(systemName: name) {
            return Image(uiImage: image)
        }
        return Image(systemName: name)
    }

    private var accent: Color { settings.look.accent.color ?? .accentColor }

    /// What the pages had before the bar was tinted: the chosen colour, or none at all
    /// (Orfea's own, with toolbar buttons left plain).
    private var pageTint: Color? {
        settings.look.tabTint == .accent ? nil : settings.look.accent.color
    }

    private var barTint: Color {
        switch settings.look.tabTint {
        case .accent: accent
        case .neutral: .primary
        case .artwork: coverPalette?.vividColor ?? accent
        }
    }
}

extension BarTab {
    var appTab: AppTab {
        switch self {
        case .home: .home
        case .library: .library
        case .playlists: .playlists
        case .artists: .artists
        case .albums: .albums
        case .songs: .songs
        case .downloaded: .downloaded
        }
    }
}

// Nonisolated: UIKit resolves the dynamic colour off the main thread while rendering.
nonisolated extension ArtworkPalette {
    /// The cover's liveliest colour, made light enough to read on the bar in dark mode
    /// and deep enough in light mode. `nil` for a cover with no real colour.
    var vividColor: Color? {
        let candidates = [background] + corners
        func hsb(_ rgb: RGB) -> (h: CGFloat, s: CGFloat, b: CGFloat) {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (h, s, b)
        }
        guard let best = candidates.map(hsb).max(by: { $0.s * $0.b < $1.s * $1.b }), best.s > 0.18 else { return nil }
        let saturation = max(best.s, 0.55)
        return Color(UIColor { traits in
            UIColor(hue: best.h, saturation: saturation, brightness: traits.userInterfaceStyle == .dark ? 0.95 : 0.62, alpha: 1)
        })
    }
}
#endif

extension View {
    /// Points the player and the downloads at the library's server, restores the queue
    /// and saves it when the app leaves the foreground. Once per shell (tabs or the Mac's).
    func connectsPlayback() -> some View { modifier(PlaybackConnection()) }
}

private struct PlaybackConnection: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(DownloadManager.self) private var downloads
    @Environment(AppSettings.self) private var settings
    @Environment(NetworkMonitor.self) private var network
    @Environment(OutputMonitor.self) private var outputs: OutputMonitor?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            // Again when the server is found at a new address.
            .task(id: ObjectIdentifier(library)) {
                await PlaybackWiring.wire(player: player, library: library, downloads: downloads, settings: settings, network: network)
            }
            // The widgets follow the song, and get the library's shelves when the app opens.
            .onChange(of: player.currentID) { WidgetSync.shared.playerChanged(player, library: library) }
            .onChange(of: player.isPlaying) { WidgetSync.shared.playerChanged(player, library: library) }
            .task { await WidgetSync.shared.refreshLibrary(library) }
            .onChange(of: player.isPlaying && isInSight, initial: true) { _, isListening in
                outputs?.isListening = isListening
            }
            #if os(iOS)
            .task(id: library.server.id) { await SiriMedia.shared.teachNames(from: library) }
            #endif
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    player.saveNow()
                    WidgetSync.shared.playerChanged(player, library: library)
                } else {
                    Task { await WidgetSync.shared.refreshLibrary(library) }
                }
            }
            .onDisappear { player.stop() }
    }

    /// A Mac's window is in sight behind another app's too.
    private var isInSight: Bool {
        #if os(macOS)
        scenePhase != .background
        #else
        scenePhase == .active
        #endif
    }
}

/// Points the player and the downloads at the library's server and restores the queue.
/// From the tabs as they appear, or from a widget's button before any window exists.
@MainActor
enum PlaybackWiring {
    static func wire(player: PlayerModel, library: Library, downloads: DownloadManager, settings: AppSettings, network: NetworkMonitor) async {
        downloads.attach(to: library.server)
        player.attach(to: library.server)
        player.sourceResolver = { [downloads, settings, network, weak player, server = library.server] track in
            // Downloaded beats streaming; otherwise the quality for the current network.
            if let local = downloads.localFile(for: track) {
                return .init(open: server.audioSource(for: track, quality: local.quality, localFile: local.url), quality: local.quality, isLocal: true)
            }
            let quality = network.isExpensive ? settings.cellularQuality : settings.wifiQuality
            // The original only as far as the output can follow it.
            let limit = settings.adaptsToOutput && quality == .original ? player?.outputRateLimit(on: settings.outputDevices.current?.kind) : nil
            return .init(open: server.audioSource(for: track, quality: quality, localFile: nil), quality: quality, rateLimit: limit)
        }
        player.options = { [settings, network] in (settings.normalizesVolume, settings.crossfade, !network.isExpensive && network.isConnected) }
        await player.restoreQueue(for: library.server.id)
    }
}

extension View {
    /// Mini player, Now Playing and queue confirmations around a tab shell.
    func playerChrome() -> some View {
        modifier(PlayerChrome())
    }
}

#if os(iOS)
/// iPhone: the mini player's text takes the scheme of the glass it's on. Over dark covers the
/// system hands it the dark one while the glass stays light: white on white.
private struct FollowsBarGlass: ViewModifier {
    let scheme: ColorScheme

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            content.environment(\.colorScheme, scheme)
        } else {
            content
        }
    }
}
#endif

private struct PlayerChrome: ViewModifier {
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(Library.self) private var library
    @Environment(AppModel.self) private var app
    @Environment(PageRouter.self) private var router: PageRouter?
    @Environment(DownloadManager.self) private var downloads
    #if os(iOS)
    @Environment(\.colorScheme) private var colorScheme
    /// The tinted pages on the iPhone; the iPad keeps its own (`FollowsPageScheme`).
    @State private var schemes = PageSchemes()
    #endif
    @State private var showsNowPlaying = false
    /// Failed downloads already told about.
    @State private var toldFailures = 0
    /// The player zooms out of the mini player and back into it.
    @Namespace private var playerZoom

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .background(BarSchemeRefresh(scheme: colorScheme, isTinted: schemes.current != nil))
            .tabBarMinimizeBehavior(settings.look.tabCollapse == .never ? .never : .onScrollDown)
            .tabViewBottomAccessory {
                MiniPlayerView { showsNowPlaying = true }
                    .modifier(FollowsBarGlass(scheme: schemes.current ?? colorScheme))
                    .matchedTransitionSource(id: "nowPlaying", in: playerZoom)
            }
            .fullScreenCover(isPresented: $showsNowPlaying) {
                NowPlayingView(palette: PaletteCache.shared.immediate(player.current?.artworkPath))
                    .turnsWithPhone(
                        settings.playerRotates,
                        color: (PaletteCache.shared.immediate(player.current?.artworkPath) ?? .neutral).playerColor
                    )
                    .navigationTransition(.zoom(sourceID: "nowPlaying", in: playerZoom))
            }
            .environment(schemes)
            #endif
            // On the Mac the player is a bar of its own (`MacPlayerBar`); only the HUD is shared.
            .overlay { noticeHUD }
            // Once the downloads are over, not at each song that fails.
            .onChange(of: downloads.pending.isEmpty) { _, isOver in
                guard isOver else { return }
                if downloads.failedCount > toldFailures { player.showNotice(.downloadFailed) }
                toldFailures = downloads.failedCount
            }
            .presentsDeviceNotices()
            .presentsStudio()
            // Widgets: an album, an artist, or the player.
            .task(id: app.pendingLink) {
                guard let link = app.pendingLink else { return }
                app.pendingLink = nil
                open(link)
            }
    }

    private func open(_ link: DeepLink) {
        switch link {
        case .nowPlaying:
            #if os(iOS)
            if player.current != nil { showsNowPlaying = true }
            #endif
        case .album(let key), .artist(let key):
            #if os(iOS)
            showsNowPlaying = false
            #endif
            Task {
                guard let item = try? await library.server.item(key) else { return }
                router?.open(item.kind == .artist ? .artist(ArtistPage(artist: item, fallbackArtwork: nil)) : .item(item))
            }
        }
    }

    /// Brief confirmation after Play Next / Add to Queue, then fades away.
    private var noticeHUD: some View {
        ZStack {
            if let notice = player.notice {
                QueueNoticeHUD(notice: notice)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                    .id(notice.id)
                    .task {
                        try? await Task.sleep(for: .seconds(1.4))
                        player.dismissNotice(notice.id)
                    }
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.25), value: player.notice)
        .sensoryFeedback(.success, trigger: player.notice?.id) { _, new in new != nil }
        .allowsHitTesting(false)
    }
}
