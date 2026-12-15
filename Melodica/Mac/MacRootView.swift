#if os(macOS)
import SwiftUI
import PlexKit

/// Where the main window is: a sidebar item, or a page opened from elsewhere (the menu's
/// Go to Current Song).
enum MacDestination: Hashable {
    case home, playlists
    case section(SidebarItem)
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
            .toolbarBackgroundVisibility(window.showsNowPlaying ? .hidden : .automatic, for: .windowToolbar)
            .modifier(HidesSidebarToggle(isOn: window.showsNowPlaying))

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
            case .playlists: PlexStack { PlaylistsView() }.id(MacDestination.playlists)
            case .section(let item): section(item).id(MacDestination.section(item))
            case .playlist(let playlist):
                PlexStack { PlaylistDetailView(playlist: playlist).toolbar(removing: .title) }
                    .id(playlist.ratingKey)
            case .album(let album):
                PlexStack { AlbumDetailView(album: album).toolbar(removing: .title) }
                    .id(album.ratingKey)
            }
        }
    }

    @ViewBuilder
    private func section(_ item: SidebarItem) -> some View {
        switch item {
        case .recentlyAdded: PlexStack { MacAlbumsPage.recentlyAdded() }
        case .recentlyPlayed: PlexStack { MacAlbumsPage.recentlyPlayed() }
        case .artists: PlexStack { MacArtistsBrowser() }
        case .albums: PlexStack { AlbumsView() }
        case .songs: PlexStack { SongsView() }
        case .favorites: PlexStack { MacFavoritesView() }
        case .genres: PlexStack { MacFilterBrowser(filter: .genre) }
        case .mostPlayed: PlexStack { MacAlbumsPage.mostPlayed() }
        case .decades: PlexStack { MacFilterBrowser(filter: .decade) }
        case .rediscover: PlexStack { MacAlbumsPage.rediscover() }
        case .neverPlayed: PlexStack { MacAlbumsPage.neverPlayed() }
        case .downloaded: PlexStack { DownloadedView() }
        }
    }
}

/// The library's sections and every playlist, as Music's sidebar, the user's way:
/// sections shown and ordered as chosen (Edit on the Library header, or Personalize ▸
/// Sidebar), icons in the chosen style.
private struct MacSidebar: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: MacDestination?
    let playlists: [PlexMetadata]

    @AppStorage("sidebar.libraryExpanded") private var libraryExpanded = true
    @AppStorage("sidebar.playlistsExpanded") private var playlistsExpanded = true
    @State private var isEditing = false

    var body: some View {
        @Bindable var settings = settings
        let look = settings.look.sidebar
        List(selection: $selection) {
            SidebarRow(title: "Home", systemImage: "house", color: .red, icons: look.icons)
                .tag(MacDestination.home)

            Section(isExpanded: $libraryExpanded) {
                if isEditing {
                    ForEach(look.all) { item in
                        Toggle(isOn: Binding(
                            get: { look.isShown(item) },
                            set: { settings.look.sidebar.setShown(item, $0) }
                        )) {
                            SidebarRow(title: item.title, systemImage: item.systemImage, color: item.color, icons: look.icons)
                        }
                        .toggleStyle(.checkbox)
                        .selectionDisabled()
                    }
                    .onMove { settings.look.sidebar.move(fromOffsets: $0, toOffset: $1) }
                } else {
                    ForEach(look.shown) { item in
                        SidebarRow(title: item.title, systemImage: item.systemImage, color: item.color, icons: look.icons)
                            .tag(MacDestination.section(item))
                            .contextMenu {
                                Button("Hide from Sidebar", systemImage: "eye.slash") {
                                    withAnimation { settings.look.sidebar.setShown(item, false) }
                                    if selection == .section(item) { selection = .home }
                                }
                                Button("Edit Sidebar", systemImage: "pencil") { isEditing = true }
                            }
                    }
                }
            } header: {
                SidebarHeader(title: "Library", isEditing: isEditing) {
                    withAnimation(.smooth) { isEditing.toggle() }
                }
            }

            Section(isExpanded: $playlistsExpanded) {
                SidebarRow(title: "All Playlists", systemImage: "music.note.list", color: .pink, icons: look.icons)
                    .tag(MacDestination.playlists)
                ForEach(playlists) { playlist in
                    Label {
                        Text(playlist.title)
                    } icon: {
                        if look.showsPlaylistArtwork {
                            ArtworkView(path: playlist.artworkPath, size: 40, cornerRadius: 3)
                                .frame(width: iconSide, height: iconSide)
                        } else {
                            Image(systemName: "music.note.list")
                        }
                    }
                    .tag(MacDestination.playlist(playlist))
                    .contextMenu { PlaybackMenu(item: playlist) }
                }
            } header: {
                Text("Playlists")
            }
        }
        .listStyle(.sidebar)
        .environment(\.sidebarRowSize, look.rowSize.system)
        .animation(.smooth, value: look)
        .contextMenu {
            Button("Edit Sidebar", systemImage: "pencil") { isEditing = true }
            Button("Personalize Sidebar…", systemImage: "paintbrush") {
                openWindow(id: MacPersonalization.windowID)
            }
        }
    }

    private var iconSide: CGFloat {
        switch settings.look.sidebar.rowSize {
        case .small: 16
        case .medium: 20
        case .large: 26
        }
    }
}

/// Over Now Playing the sidebar's button has nothing to show or hide.
private struct HidesSidebarToggle: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.toolbar(removing: .sidebarToggle)
        } else {
            content
        }
    }
}

/// A section's header; Edit/Done shows on hover (always while editing), as Music's.
private struct SidebarHeader: View {
    let title: LocalizedStringKey
    let isEditing: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if isHovered || isEditing {
                Button(isEditing ? "Done" : "Edit", action: toggle)
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isEditing ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
    }
}

/// A section's row with its icon in the chosen style.
struct SidebarRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    let icons: SidebarIcons

    @Environment(\.sidebarRowSize) private var rowSize

    private var tile: (side: CGFloat, font: CGFloat) {
        switch rowSize {
        case .small: (16, 9)
        case .large: (24, 13)
        default: (20, 11)
        }
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            switch icons {
            case .accent:
                Image(systemName: systemImage)
                    .foregroundStyle(.tint)
            case .monochrome:
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
            case .colorful:
                Image(systemName: systemImage)
                    .symbolVariant(.fill)
                    .foregroundStyle(color)
            case .tiles:
                Image(systemName: systemImage)
                    .symbolVariant(.fill)
                    .font(.system(size: tile.font, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: tile.side, height: tile.side)
                    .background(color.gradient, in: .rect(cornerRadius: tile.side / 4, style: .continuous))
            }
        }
    }
}

extension SidebarRowStyle {
    var system: SidebarRowSize {
        switch self {
        case .small: .small
        case .medium: .medium
        case .large: .large
        }
    }
}
#endif
