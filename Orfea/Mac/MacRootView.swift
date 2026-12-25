#if os(macOS) || os(iOS)
import SwiftUI
import PlexKit

/// Where the main window is: a sidebar item, or a page opened from elsewhere (the menu's
/// Go to Current Song).
enum MacDestination: Hashable {
    case home, playlists
    case section(SidebarItem)
    case playlist(PlexMetadata)
    case album(PlexMetadata)
    /// From the sidebar's own section: not `.playlist`, or its row there would light up too.
    case pinned(PlexMetadata)
}

/// The main window's state that the menus act on too: what's shown, the search, and
/// the player's panels.
@Observable
final class MacWindowModel {
    var destination: MacDestination? = .home
    var searchText = ""
    var isSearchFocused = false
    @ObservationIgnored private var recentSearches: (serverID: String, searches: RecentSearches)?

    /// The searches made on a server, for the field and the results alike.
    func recents(of serverID: String) -> RecentSearches {
        if let recentSearches, recentSearches.serverID == serverID { return recentSearches.searches }
        let searches = RecentSearches(serverID: serverID)
        recentSearches = (serverID, searches)
        return searches
    }

    /// Where the page is, beside the sidebar: the player and the side panel float over it.
    /// In the window's coordinates.
    var pageFrame: CGRect?

    var isSidePanelShown = false
    var sideContent = MacSidePanel.Content.lyrics

    /// On the iPad: false when the window is too narrow for the sidebar beside the page
    /// (an iPad mini upright). Then the sidebar slides over the page on request.
    var isSidebarDocked = true
    var showsSidebar = false
    var showsNowPlaying = false

    /// The colours of the tinted pages on screen, the last opened at the end.
    private var washes: [(id: UUID, palette: ArtworkPalette)] = []

    /// The page's colour, for what stands beside it. None on the plain pages.
    var pagePalette: ArtworkPalette? { washes.last?.palette }

    func showWash(_ palette: ArtworkPalette, for id: UUID) {
        if let index = washes.firstIndex(where: { $0.id == id }) {
            washes[index].palette = palette
        } else {
            washes.append((id, palette))
        }
    }

    func removeWash(for id: UUID) {
        washes.removeAll { $0.id == id }
    }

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
/// the search at its top, the player floating over the page, lyrics and Up Next in a
/// card of the same glass, and a full-window Now Playing.
struct MacRootView: View {
    @Environment(Library.self) private var library
    @State private var window = MacWindowModel()
    /// Opens pages from outside the stacks: the player's bar and the widgets.
    @State private var router = PageRouter()
    #if os(iOS)
    @Environment(PlayerModel.self) private var player
    @Namespace private var playerZoom
    /// The Mac draws Now Playing in the window; the iPad covers it with a full-screen cover.
    private static let nowPlayingFillsWindow = false
    #else
    private static let nowPlayingFillsWindow = true
    #endif

    var body: some View {
        ZStack {
            columns
                // Under Now Playing, the library is out of reach for VoiceOver too.
                .accessibilityHidden(window.showsNowPlaying)

            if !window.showsNowPlaying || !Self.nowPlayingFillsWindow {
                MacSidePanel()
                    .transition(.opacity)
                MacPlayerBar()
                    .transition(.opacity)
            }

            #if os(iOS)
            // Over the page and the player, as a sidebar called up over the window.
            if !window.isSidebarDocked && window.showsSidebar && !window.showsNowPlaying {
                slidingSidebar
            }
            #endif

            #if os(macOS)
            if window.showsNowPlaying {
                MacNowPlayingView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
            #endif
        }
        .animation(.smooth(duration: 0.35), value: window.showsNowPlaying)
        .animation(.smooth(duration: 0.3), value: window.showsSidebar)
        #if os(iOS)
        // The iPad's player is Music's on the iPad: the iPhone's, with its wide layout,
        // sliding up over everything.
        .fullScreenCover(isPresented: $window.showsNowPlaying) {
            NowPlayingView(palette: PaletteCache.shared.immediate(player.current?.artworkPath))
                // Also what lets a swipe down anywhere close it.
                .navigationTransition(.zoom(sourceID: "nowPlaying", in: playerZoom))
        }
        .environment(\.playerZoom, playerZoom)
        #endif
        .playerChrome()
        .connectsPlayback()
        .environment(window)
        .environment(router)
        .focusedSceneValue(\.macWindow, window)
        #if os(macOS)
        .frame(minWidth: 900, minHeight: 580)
        #endif
        // Per library: a new connection (or server) brings its own list.
        .task(id: ObjectIdentifier(library)) {
            await library.reloadPlaylists()
            await library.pins.refresh(from: library.server, playlists: library.playlists)
        }
        // Typing a search leaves whatever page was open; clearing it goes back there.
        .onChange(of: window.destination) {
            if window.isSearching { window.searchText = "" }
        }
    }

    /// The sidebar and the page.
    @ViewBuilder
    private var columns: some View {
        @Bindable var window = window
        #if os(macOS)
        NavigationSplitView(columnVisibility: .constant(.all)) {
            MacSidebar(selection: $window.destination)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
                // Always there: it is how one moves around the app.
                .toolbar(removing: .sidebarToggle)
                .background { KeepsSidebarOpen() }
        } detail: {
            detail
                .navigationSplitViewColumnWidth(min: 540, ideal: 900)
        }
        .searchable(text: $window.searchText, isPresented: $window.isSearchFocused, placement: .sidebar, prompt: "Search")
        .searchSuggestions {
            let recents = window.recents(of: library.server.id)
            if !window.isSearching, !recents.items.isEmpty {
                Section("Recent Searches") {
                    ForEach(recents.items, id: \.self) { text in
                        Label(text, systemImage: "clock.arrow.circlepath").searchCompletion(text)
                    }
                }
                Button("Clear Recent Searches", role: .destructive) { recents.clear() }
            }
        }
        .onSubmit(of: .search) { window.recents(of: library.server.id).add(window.searchText) }
        // Behind another window the system would also paint a strip there, cutting the
        // page's colour.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #else
        // Laid out by hand on the iPad: iPadOS 26 draws a split view's sidebar as a card
        // floating over the page, and lays it over the page when the window is narrow.
        HStack(spacing: 0) {
            if window.isSidebarDocked {
                MacSidebar(selection: $window.destination)
                    .frame(width: Self.sidebarWidth)
            }
            detail
                .frame(maxWidth: .infinity)
                .environment(\.floatsSidebar, !window.isSidebarDocked)
                // The column, not the page: a page sliding in or out while it is pushed
                // would carry the bar along.
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { window.pageFrame = $0 }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.dockedFrom } action: { docked in
            window.isSidebarDocked = docked
            if docked { window.showsSidebar = false }
        }
        .onChange(of: window.destination) { window.showsSidebar = false }
        .onChange(of: window.isSearching) { _, searching in
            if searching { window.showsSidebar = false }
        }
        #endif
    }

    #if os(iOS)
    /// Narrower than this, the sidebar would squeeze the page: it slides over it instead.
    static let dockedFrom: CGFloat = 900

    /// The sidebar over a narrow window, a card of the page's own colours, as in Music on
    /// an iPad upright; a tap beside it closes it.
    private var slidingSidebar: some View {
        @Bindable var window = window
        return ZStack(alignment: .leading) {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
                .onTapGesture { window.showsSidebar = false }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(Text("Hide Sidebar"))
                .transition(.opacity)
            MacSidebar(selection: $window.destination)
                .frame(width: Self.sidebarWidth + 20)
                .clipShape(.rect(cornerRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 24, x: 6)
                .padding(8)
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }
    static let sidebarWidth: CGFloat = 290
    #endif

    @ViewBuilder
    private var detail: some View {
        if window.isSearching {
            PlexStack { MacSearchResults(query: window.searchText, recents: window.recents(of: library.server.id)) }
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
            case .pinned(let item):
                PlexStack {
                    Group {
                        switch item.kind {
                        case .artist: ArtistDetailView(artist: item)
                        case .playlist: PlaylistDetailView(playlist: item)
                        default: AlbumDetailView(album: item)
                        }
                    }
                    .toolbar(removing: .title)
                }
                .id(window.destination)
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

#if os(iOS)
/// The search field at the top of the iPad's sidebar, where the Mac's split view puts it.
private struct SidebarSearchField: View {
    @Environment(MacWindowModel.self) private var window
    @Environment(Library.self) private var library
    @FocusState private var isFocused: Bool

    var body: some View {
        let recents = window.recents(of: library.server.id)
        VStack(spacing: 0) {
            field(recents)
            // Before a letter is typed, what was looked for last.
            if isFocused, !window.isSearching, !recents.items.isEmpty { list(recents) }
        }
        .animation(.smooth(duration: 0.2), value: isFocused)
    }

    private func list(_ recents: RecentSearches) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent Searches")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { recents.clear() }
                    .font(.footnote)
            }
            .padding(.vertical, 8)
            ForEach(recents.items.prefix(6), id: \.self) { text in
                Button { window.searchText = text } label: {
                    Label(text, systemImage: "clock.arrow.circlepath")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 8)
        .transition(.opacity)
    }

    private func field(_ recents: RecentSearches) -> some View {
        @Bindable var window = window
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search", text: $window.searchText)
                .focused($isFocused)
                .submitLabel(.search)
                .onSubmit { recents.add(window.searchText) }
                .autocorrectionDisabled()
            if !window.searchText.isEmpty {
                Button { window.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .onChange(of: window.isSearchFocused) { _, focused in isFocused = focused }
        .onChange(of: isFocused) { _, focused in window.isSearchFocused = focused }
    }
}
#endif

/// The library's sections, what the user pinned and every playlist, the user's way:
/// sections shown and ordered as chosen (Edit on the Library header, or Personalize ▸
/// Sidebar), icons in the chosen style.
private struct MacSidebar: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: MacDestination?
    /// Read here, not handed in: playlists equal by key, so a renamed one would look
    /// unchanged and the row would keep its old title.
    private var playlists: [PlexMetadata] { library.playlists }

    @AppStorage("sidebar.libraryExpanded") private var libraryExpanded = true
    @AppStorage("sidebar.playlistsExpanded") private var playlistsExpanded = true
    @AppStorage("sidebar.pinsExpanded") private var pinsExpanded = true
    @State private var isEditing = false
    @State private var recents: [PlexMetadata] = []
    @Environment(MacWindowModel.self) private var window

    /// Where the window is. On the iPad, whose highlight is the app's own, nothing while
    /// the page shows a search's results (the Mac's list keeps its selection drawn).
    private func shows(_ destination: MacDestination) -> Bool {
        #if os(iOS)
        selection == destination && !window.isSearching
        #else
        selection == destination
        #endif
    }

    var body: some View {
        @Bindable var settings = settings
        let look = settings.look.sidebar
        List(selection: $selection) {
            SidebarRow(title: "Home", systemImage: "house", color: .red, icons: look.icons, isSelected: shows(.home))
                .tag(MacDestination.home)
                .desktopSidebarRow(isSelected: shows(.home))

            Section(isExpanded: $libraryExpanded) {
                if isEditing {
                    ForEach(look.all) { item in
                        Toggle(isOn: Binding(
                            get: { look.isShown(item) },
                            set: { settings.look.sidebar.setShown(item, $0) }
                        )) {
                            SidebarRow(title: item.title, systemImage: item.systemImage, color: item.color, icons: look.icons)
                        }
                        #if os(macOS)
                        .toggleStyle(.checkbox)
                        #endif
                        .selectionDisabled()
                        .desktopSidebarRow(isSelected: false)
                    }
                    .onMove { settings.look.sidebar.move(fromOffsets: $0, toOffset: $1) }
                } else {
                    ForEach(look.shown) { item in
                        SidebarRow(title: item.title, systemImage: item.systemImage, color: item.color, icons: look.icons, isSelected: shows(.section(item)))
                            .tag(MacDestination.section(item))
                            .desktopSidebarRow(isSelected: shows(.section(item)))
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

            if look.showsPins { pins }

            Section(isExpanded: $playlistsExpanded) {
                SidebarRow(title: "All Playlists", systemImage: "music.note.list", color: .pink, icons: look.icons, isSelected: shows(.playlists))
                    .tag(MacDestination.playlists)
                    .desktopSidebarRow(isSelected: shows(.playlists))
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
                    .desktopSidebarRow(isSelected: shows(.playlist(playlist)))
                    .contextMenu { PlaybackMenu(item: playlist) }
                }
            } header: {
                Text("Playlists").foregroundStyle(Color.primary.opacity(0.6))
            }
        }
        .listStyle(.sidebar)
            #if os(iOS)
            // Out of a split view the style leaves a band empty above the first row.
            .contentMargins(.top, 4, for: .scrollContent)
            #endif
        #if os(iOS)
        .safeAreaInset(edge: .top, spacing: 0) { SidebarSearchField() }
        #endif
        // One surface with the page: its background, and the colour that washes over it.
        .scrollContentBackground(.hidden)
        .background(alignment: .top) { MacWindowWash(isSidebar: true) }
        .task(id: RecentsID(library: ObjectIdentifier(library), album: player.current?.parentRatingKey)) {
            // A moment for the server to count the album just started.
            if !recents.isEmpty { try? await Task.sleep(for: .seconds(20)) }
            guard !Task.isCancelled,
                  let albums = try? await library.server.albums(.recentlyPlayed, limit: 5) else { return }
            withAnimation(.smooth) { recents = albums }
        }
        .environment(\.sidebarRowSize, look.rowSize.system)
        .animation(.smooth, value: look)
        .contextMenu {
            Button("Edit Sidebar", systemImage: "pencil") { isEditing = true }
            #if os(macOS)
            Button("Personalize Sidebar…", systemImage: "paintbrush") {
                openWindow(id: MacPersonalization.windowID)
            }
            #endif
        }
    }

    private struct RecentsID: Equatable {
        let library: ObjectIdentifier
        let album: String?
    }

    /// The pinned items; until there are any, the last albums played, a click from being
    /// pinned.
    @ViewBuilder
    private var pins: some View {
        let pinned = library.pins.items
        if !pinned.isEmpty || !recents.isEmpty {
            Section(isExpanded: $pinsExpanded) {
                if pinned.isEmpty {
                    ForEach(recents) { SidebarItemRow(item: $0, isSelected: shows(.pinned($0)), offersPin: true).desktopSidebarRow(isSelected: shows(.pinned($0))) }
                } else {
                    ForEach(pinned) { SidebarItemRow(item: $0, isSelected: shows(.pinned($0))).desktopSidebarRow(isSelected: shows(.pinned($0))) }
                        .onMove { library.pins.move(fromOffsets: $0, toOffset: $1) }
                }
            } header: {
                Text(pinned.isEmpty ? "Recently Played" : "Pinned").foregroundStyle(Color.primary.opacity(0.6))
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

/// A section's header; Edit/Done shows on hover (always while editing), as Music's.
private struct SidebarHeader: View {
    let title: LocalizedStringKey
    let isEditing: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack {
            Text(title).foregroundStyle(Color.primary.opacity(0.6))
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

/// An album, artist or playlist with its cover, its title and whose it is.
private struct SidebarItemRow: View {
    @Environment(Library.self) private var library
    @Environment(\.sidebarRowSize) private var rowSize
    let item: PlexMetadata
    let isSelected: Bool
    var offersPin = false

    @State private var isHovered = false

    private var side: CGFloat {
        switch rowSize {
        case .small: 26
        case .large: 38
        default: 32
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            ArtworkView(path: item.artworkPath, size: 64, cornerRadius: 5, isCircle: item.isArtist)
                .frame(width: side, height: side)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .fontWeight(isSelected ? .semibold : .regular)
                if let subtitle = item.cardSubtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if offersPin && isHovered {
                Button("Pin to Sidebar", systemImage: "pin") {
                    withAnimation(.smooth) { library.pins.toggle(item) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(Text("Pin to Sidebar"))
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .tag(MacDestination.pinned(item))
        .contextMenu { PlaybackMenu(item: item) }
    }
}

/// A section's row with its icon in the chosen style.
struct SidebarRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    let icons: SidebarIcons
    var isSelected = false

    var body: some View {
        Label {
            Text(title)
                .fontWeight(isSelected ? .semibold : .regular)
        } icon: {
            SidebarIcon(systemImage: systemImage, color: color, icons: icons, isSelected: isSelected)
        }
    }
}

/// Its own view: what the list says about a row's background is known only inside the row.
private struct SidebarIcon: View {
    let systemImage: String
    let color: Color
    let icons: SidebarIcons
    let isSelected: Bool

    @Environment(\.sidebarRowSize) private var rowSize
    @Environment(\.backgroundProminence) private var prominence

    private var isFilled: Bool { prominence == .increased }

    private var tile: (side: CGFloat, font: CGFloat) {
        switch rowSize {
        case .small: (16, 9)
        case .large: (24, 13)
        default: (20, 11)
        }
    }

    var body: some View {
        switch icons {
        // On the row in use, filled with the accent colour, coloured icons would vanish.
        case .accent where isFilled, .monochrome where isFilled, .colorful where isFilled:
            Image(systemName: systemImage)
                .symbolVariant(icons == .colorful ? .fill : .none)
                .foregroundStyle(.white)
        case .accent:
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
        case .monochrome:
            Image(systemName: systemImage)
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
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

#if os(macOS)
/// Dragging its edge all the way would still close the sidebar, with nothing left to
/// bring it back: SwiftUI has no switch for that, the split view underneath does.
private struct KeepsSidebarOpen: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.lock() }
        }

        private func lock() {
            var view = superview
            while let current = view {
                if let split = current as? NSSplitView,
                   let item = (split.delegate as? NSSplitViewController)?.splitViewItems.first {
                    item.canCollapse = false
                    item.canCollapseFromWindowResize = false
                    item.isCollapsed = false
                    return
                }
                view = current.superview
            }
        }
    }
}

#endif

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
