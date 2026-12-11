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
    @Environment(Library.self) private var library

    @State private var selection: AppTab = .home
    @State private var playlists: [PlexMetadata] = []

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
            if !playlists.isEmpty {
                TabSection("Playlists") {
                    ForEach(playlists) { playlist in
                        Tab(playlist.title, systemImage: "music.note.list", value: AppTab.playlist(playlist.id)) {
                            PlexStack { PlaylistDetailView(playlist: playlist) }
                        }
                        .tabPlacement(.sidebarOnly)
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .playerChrome()
        .connectsPlayback()
        .task {
            playlists = (try? await library.server.playlists()) ?? []
        }
    }
}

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
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task {
                downloads.attach(to: library.server)
                player.attach(to: library.server)
                player.sourceResolver = { [downloads, settings, network, server = library.server] track in
                    // Downloaded beats streaming; otherwise the quality for the current network.
                    if let local = downloads.localFile(for: track) {
                        return .init(open: server.audioSource(for: track, quality: local.quality, localFile: local.url), quality: local.quality)
                    }
                    let quality = network.isExpensive ? settings.cellularQuality : settings.wifiQuality
                    return .init(open: server.audioSource(for: track, quality: quality, localFile: nil), quality: quality)
                }
                player.options = { [settings] in (settings.normalizesVolume, settings.crossfade) }
                await player.restoreQueue(for: library.server.machineIdentifier)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { player.saveNow() }
            }
            .onDisappear { player.stop() }
    }
}

extension View {
    /// Mini player, Now Playing and queue confirmations around a tab shell.
    func playerChrome() -> some View {
        modifier(PlayerChrome())
    }
}

private struct PlayerChrome: ViewModifier {
    @Environment(PlayerModel.self) private var player
    @State private var showsNowPlaying = false
    /// The player zooms out of the mini player and back into it.
    @Namespace private var playerZoom

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .tabBarMinimizeBehavior(.onScrollDown)
            .tabViewBottomAccessory {
                MiniPlayerView { showsNowPlaying = true }
                    .matchedTransitionSource(id: "nowPlaying", in: playerZoom)
            }
            .fullScreenCover(isPresented: $showsNowPlaying) {
                NowPlayingView(palette: PaletteCache.shared.immediate(player.current?.artworkPath))
                    .navigationTransition(.zoom(sourceID: "nowPlaying", in: playerZoom))
            }
            #endif
            // On the Mac the player is in the toolbar (`MacRootView`); only the HUD is shared.
            .overlay { noticeHUD }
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
