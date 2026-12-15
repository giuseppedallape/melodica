#if os(macOS)
import SwiftUI
import PlexKit

/// Where the main window is: a sidebar item, or a page opened from elsewhere (the menu's
/// Go to Current Song).
enum MacDestination: Hashable {
    case home, recentlyAdded, artists, albums, songs, playlists, downloaded
    case playlist(PlexMetadata)
    case album(PlexMetadata)
}

/// The main window's state that the menus act on too: what's shown, the search, and
/// the player's panels.
@Observable
final class MacWindowModel {
    var destination: MacDestination? = .home
    var searchText = ""
    var isSearchFocused = false

    var isSidePanelShown = false
    var sideContent = MacSidePanel.Content.lyrics
    var showsNowPlaying = false

    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Opens the side panel on this content, or closes it if it's already showing.
    func toggleSidePanel(_ content: MacSidePanel.Content) {
        if isSidePanelShown && sideContent == content {
            isSidePanelShown = false
        } else {
            sideContent = content
            isSidePanelShown = true
        }
    }

    func isShowing(_ content: MacSidePanel.Content) -> Bool {
        isSidePanelShown && sideContent == content
    }
}

extension FocusedValues {
    /// The key window's model, for the menu bar.
    @Entry var macWindow: MacWindowModel?
}

/// The Mac app, as Music on the Mac: a sidebar with the library and every playlist,
/// the search at its top, the player in the toolbar, lyrics and Up Next in an inspector,
/// and a full-window Now Playing.
struct MacRootView: View {
    @Environment(Library.self) private var library
    @State private var window = MacWindowModel()
    @State private var playlists: [PlexMetadata] = []
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        @Bindable var window = window
        ZStack {
            NavigationSplitView(columnVisibility: $columns) {
                MacSidebar(selection: $window.destination, playlists: playlists)
                    .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
            } detail: {
                detail
                    .inspector(isPresented: $window.isSidePanelShown) {
                        MacSidePanel(content: $window.sideContent)
                            .inspectorColumnWidth(min: 300, ideal: 350, max: 480)
                    }
            }
            .searchable(text: $window.searchText, isPresented: $window.isSearchFocused, placement: .sidebar, prompt: "Search")
            // Under Now Playing, the library is out of reach for VoiceOver too.
            .accessibilityHidden(window.showsNowPlaying)
            // Now Playing has the controls itself: the toolbar's player would repeat them.
            .toolbarVisibility(window.showsNowPlaying ? .hidden : .automatic, for: .windowToolbar)

            if window.showsNowPlaying {
                MacNowPlayingView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
        }
        .animation(.smooth(duration: 0.35), value: window.showsNowPlaying)
        .playerChrome()
        .connectsPlayback()
        .environment(window)
        .focusedSceneValue(\.macWindow, window)
        .frame(minWidth: 900, minHeight: 580)
        // Per library: a new connection (or server) brings its own list.
        .task(id: ObjectIdentifier(library)) {
            playlists = (try? await library.server.playlists()) ?? []
        }
        // Typing a search leaves whatever page was open; clearing it goes back there.
        .onChange(of: window.destination) {
            if window.isSearching { window.searchText = "" }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if window.isSearching {
            PlexStack { MacSearchResults(query: window.searchText) }
        } else {
            switch window.destination ?? .home {
            case .home: PlexStack { HomeView() }.id(MacDestination.home)
            case .recentlyAdded: PlexStack { MacRecentlyAddedView() }.id(MacDestination.recentlyAdded)
            case .artists: MacArtistsBrowser().id(MacDestination.artists)
            case .albums: PlexStack { AlbumsView() }.id(MacDestination.albums)
            case .songs: PlexStack { SongsView() }.id(MacDestination.songs)
            case .playlists: PlexStack { PlaylistsView() }.id(MacDestination.playlists)
            case .downloaded: PlexStack { DownloadedView() }.id(MacDestination.downloaded)
            case .playlist(let playlist):
                PlexStack { PlaylistDetailView(playlist: playlist).toolbar(removing: .title) }
                    .id(playlist.ratingKey)
            case .album(let album):
                PlexStack { AlbumDetailView(album: album).toolbar(removing: .title) }
                    .id(album.ratingKey)
            }
        }
    }
}

/// The library's sections and every playlist, as Music's sidebar.
private struct MacSidebar: View {
    @Binding var selection: MacDestination?
    let playlists: [PlexMetadata]

    @AppStorage("sidebar.playlistsExpanded") private var playlistsExpanded = true

    var body: some View {
        List(selection: $selection) {
            Label("Home", systemImage: "house")
                .tag(MacDestination.home)

            Section("Library") {
                Label("Recently Added", systemImage: "clock")
                    .tag(MacDestination.recentlyAdded)
                Label("Artists", systemImage: "music.microphone")
                    .tag(MacDestination.artists)
                Label("Albums", systemImage: "square.stack")
                    .tag(MacDestination.albums)
                Label("Songs", systemImage: "music.note")
                    .tag(MacDestination.songs)
                Label("Downloaded", systemImage: "arrow.down.circle")
                    .tag(MacDestination.downloaded)
            }

            Section("Playlists", isExpanded: $playlistsExpanded) {
                Label("All Playlists", systemImage: "square.grid.2x2")
                    .tag(MacDestination.playlists)
                ForEach(playlists) { playlist in
                    Label {
                        Text(playlist.title)
                    } icon: {
                        ArtworkView(path: playlist.artworkPath, size: 32, cornerRadius: 3)
                            .frame(width: 18, height: 18)
                    }
                    .tag(MacDestination.playlist(playlist))
                    .contextMenu { PlaybackMenu(item: playlist) }
                }
            }
        }
        .listStyle(.sidebar)
    }
}
#endif
