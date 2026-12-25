#if os(macOS) || os(iOS)
import SwiftUI
import PlexKit

/// A section of albums from the sidebar (Recently Added, Recently Played, Most
/// Played…), as a grid.
struct MacAlbumsPage: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player

    let title: LocalizedStringKey
    let context: String
    let load: (any MusicServer) async throws -> [PlexMetadata]

    var body: some View {
        AsyncContent {
            try await load(library.server)
        } content: { albums in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .firstTextBaseline) {
                        PageTitle(title)
                            .fixedSize()
                        if !albums.isEmpty {
                            Text("\(albums.count) albums")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Play", systemImage: "play.fill") { play(albums, shuffled: false) }
                                .buttonStyle(.glassProminent)
                            Button("Shuffle", systemImage: "shuffle") { play(albums, shuffled: true) }
                                .buttonStyle(.glass)
                        }
                    }
                    .controlSize(.large)
                    .padding(.trailing, ShelfMetrics.margin)
                    if albums.isEmpty {
                        ContentUnavailableView("Nothing Here Yet", systemImage: "square.stack")
                            .padding(.top, 60)
                    } else {
                        AlbumGrid(albums: albums, context: context)
                    }
                }
                .padding(.vertical, 20)
            }
        }
        .tabTitle(title)
    }

    /// The songs of the albums shown (the first 60), album after album, or all mixed.
    private func play(_ albums: [PlexMetadata], shuffled: Bool) {
        let library = library
        Task {
            var tracks: [PlexMetadata] = []
            for album in albums.prefix(60) {
                tracks += (try? await library.tracks(for: album)) ?? []
            }
            guard !tracks.isEmpty else { return }
            player.play(tracks, shuffled: shuffled)
        }
    }
}

extension MacAlbumsPage {
    static func recentlyAdded() -> Self {
        Self(title: "Recently Added", context: "recentlyAddedPage") { try await $0.albums(.recentlyAdded, limit: 300) }
    }
    static func recentlyPlayed() -> Self {
        Self(title: "Recently Played", context: "recentlyPlayedPage") { try await $0.albums(.recentlyPlayed, limit: 300) }
    }
    static func mostPlayed() -> Self {
        Self(title: "Most Played", context: "mostPlayedPage") { try await $0.mostPlayed(.album, limit: 300) }
    }
    static func rediscover() -> Self {
        Self(title: "Rediscover", context: "rediscoverPage") { try await $0.albums(.rediscover, limit: 300) }
    }
    static func neverPlayed() -> Self {
        Self(title: "Never Played", context: "neverPlayedPage") { try await $0.albums(.neverPlayed, limit: 300) }
    }
}

/// Library ▸ Favorite Songs: the five-star songs in the Songs table.
struct MacFavoritesView: View {
    @Environment(Library.self) private var library

    var body: some View {
        AsyncContent {
            try await library.server.favoriteTracks(limit: 2000)
        } content: { tracks in
            SongsTable(tracks: tracks, title: "Favorite Songs")
                .overlay {
                    if tracks.isEmpty {
                        ContentUnavailableView(
                            "No Favorite Songs",
                            systemImage: "star",
                            description: Text("Songs you mark as favorites show up here.")
                        )
                    }
                }
        }
        .tabTitle("Favorite Songs")
    }
}

/// Library ▸ Genres (or Decades): the values in a column, the albums of the one chosen
/// beside it, as the artists.
struct MacFilterBrowser: View {
    @Environment(Library.self) private var library

    let filter: AlbumFilter

    @State private var values: [PlexFilterValue]?
    @State private var query = ""
    @SceneStorage("mac.filter.selected") private var selectedGenre: String?
    @SceneStorage("mac.decade.selected") private var selectedDecade: String?

    private var selection: Binding<String?> {
        filter == .genre ? $selectedGenre : $selectedDecade
    }

    @State private var loadedFor: ObjectIdentifier?
    #if os(iOS)
    @State private var width: CGFloat?
    #endif

    var body: some View {
        #if os(iOS)
        // Too narrow for the column beside the albums: the values alone, each opening
        // its albums.
        Group {
            if let width, width < MacColumns.from {
                narrowList
            } else {
                browser
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #else
        browser
        #endif
    }

    #if os(iOS)
    private var narrowList: some View {
        let shown = (values ?? []).filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
        }
        return List(shown) { value in
            NavigationLink {
                MacFilteredAlbums(filter: filter, value: value)
                    .detectsWideLayout()
            } label: {
                Text(value.title)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .searchable(text: $query, prompt: filter == .genre ? "Filter Genres" : "Filter Decades")
        .tabTitle(filter == .genre ? "Genres" : "Decades")
        .overlay {
            if values == nil { ProgressView() }
        }
        .task(id: ObjectIdentifier(library)) { await load() }
    }
    #endif

    private var browser: some View {
        HStack(spacing: 0) {
            column
                .frame(width: 230)
            if let key = selection.wrappedValue, let value = values?.first(where: { $0.key == key }) {
                MacFilteredAlbums(filter: filter, value: value)
                    .id(key)
                    .detectsWideLayout()
            } else {
                ContentUnavailableView(
                    filter == .genre ? "Choose a Genre" : "Choose a Decade",
                    systemImage: filter == .genre ? "guitars" : "calendar"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: ObjectIdentifier(library)) { await load() }
    }

    /// Once per library: the column and the narrow list share what's loaded.
    private func load() async {
        let id = ObjectIdentifier(library)
        guard loadedFor != id else { return }
        loadedFor = id
        let all = (try? await library.server.filterValues(filter)) ?? []
        values = filter == .decade ? all.sorted { $0.title > $1.title } : all
        if selection.wrappedValue == nil || !all.contains(where: { $0.key == selection.wrappedValue }) {
            selection.wrappedValue = values?.first?.key
        }
    }

    private var column: some View {
        let shown = (values ?? []).filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
        }
        return VStack(spacing: 0) {
            if filter == .genre {
                ColumnFilterField(prompt: "Filter Genres", text: $query)
            }
            // Only a click changes it: the list clears it when a page covers it.
            List(selection: Binding(get: { selection.wrappedValue }, set: { if let new = $0 { selection.wrappedValue = new } })) {
                ForEach(shown) { value in
                    Text(value.title)
                        .lineLimit(1)
                        .tag(value.key)
                        .desktopSidebarRow(isSelected: selection.wrappedValue == value.key)
                }
            }
            .listStyle(.sidebar)
            #if os(iOS)
            // Out of a split view the style leaves a band empty above the first row.
            .contentMargins(.top, 4, for: .scrollContent)
            #endif
            .scrollContentBackground(.hidden)
            .overlay {
                if values == nil { ProgressView() }
            }
        }
    }
}

private struct MacFilteredAlbums: View {
    @Environment(Library.self) private var library
    let filter: AlbumFilter
    let value: PlexFilterValue

    var body: some View {
        AsyncContent {
            try await library.server.albums(.filtered(filter, value), limit: 400)
                .sorted { ($0.parentTitle ?? "", $0.title) < ($1.parentTitle ?? "", $1.title) }
        } content: { albums in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .firstTextBaseline) {
                        PageTitle(LocalizedStringKey(value.title))
                            .fixedSize()
                        Text("\(albums.count) albums")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    AlbumGrid(albums: albums, context: "filter-\(value.key)")
                }
                .padding(.vertical, 20)
            }
        }
        .navigationTitle(Text(value.title))
    }
}

/// Results while typing in the sidebar's search: artists, albums and playlists in
/// shelves, songs in a two-column list, as Music's search on the Mac.
struct MacSearchResults: View {
    @Environment(Library.self) private var library

    let query: String
    let recents: RecentSearches

    @State private var search = LibrarySearch()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 12) {
                    PageTitle("Results for “\(query.trimmingCharacters(in: .whitespaces))”")
                    SearchKindPicker(kind: $search.kind, margin: ShelfMetrics.margin)
                }
                .padding(.bottom, -12)
                ForEach(search.results) { results in
                    if search.kind == .all { shelf(results) } else { page(results) }
                }
            }
            .padding(.vertical, 20)
        }
        .overlay { SearchStatus(search: search, query: query) }
        .tabTitle("Search")
        .task(id: search.request(query)) {
            await search.run(search.request(query), server: library.server, recents: recents)
        }
    }

    /// A few of a kind, among the others.
    @ViewBuilder
    private func shelf(_ results: LibrarySearch.Results) -> some View {
        switch results.kind {
        case .artist:
            ArtistShelf(title: results.kind.title, artists: results.items)
        case .track:
            VStack(alignment: .leading, spacing: 8) {
                Text(results.kind.title)
                    .font(.title2.bold())
                    .padding(.horizontal, ShelfMetrics.margin)
                songs(results.items)
            }
        default:
            AlbumShelf(title: results.kind.title, context: "search-\(results.kind.rawValue)", albums: results.items)
        }
    }

    /// All of the kind chosen.
    @ViewBuilder
    private func page(_ results: LibrarySearch.Results) -> some View {
        switch results.kind {
        case .artist:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 20, alignment: .top)], spacing: 24) {
                ForEach(results.items) { artist in
                    PlexLink(item: artist, context: "search-artists") {
                        VStack(spacing: 8) {
                            ArtworkView(path: artist.thumb, size: 120, isCircle: true)
                                .frame(width: 120)
                                .zoomSourceHere()
                            Text(artist.title)
                                .font(.subheadline)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressableCard)
                    .playbackContextMenu(for: artist)
                }
            }
            .padding(.horizontal, ShelfMetrics.margin)
        case .track:
            songs(results.items)
        default:
            AlbumGrid(albums: results.items, context: "search-\(results.kind.rawValue)")
        }
    }

    private func songs(_ tracks: [PlexMetadata]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 24)], spacing: 0) {
            ForEach(tracks) { track in
                TrackListRow(track: track, tracks: tracks, showsArtwork: true)
            }
        }
        .padding(.horizontal, ShelfMetrics.margin)
    }
}

// MARK: Hover

/// Over a cover on hover, as in Music: the cover dims a little, a play button in the
/// corner plays it at once, and "…" has the rest of the playback actions.
struct MacCardHoverControls: ViewModifier {
    @Environment(Library.self) private var library: Library?
    @Environment(PlayerModel.self) private var player
    let item: PlexMetadata

    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isHovered {
                    ZStack(alignment: .bottom) {
                        Color.black.opacity(0.18)
                        HStack {
                            Button { play() } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(width: 34, height: 34)
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .help(Text("Play"))
                            .accessibilityLabel(Text("Play"))
                            Spacer()
                            Menu { PlaybackMenu(item: item) } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(width: 34, height: 34)
                                    .contentShape(.circle)
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .fixedSize()
                            .accessibilityLabel(Text("More"))
                        }
                        .foregroundStyle(.white)
                        .padding(10)
                    }
                    .environment(\.colorScheme, .dark)
                    .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
            }
    }

    private func play() {
        guard let library else { return }
        let item = item
        Task {
            let tracks = (try? await library.tracks(for: item)) ?? []
            player.play(tracks)
        }
    }
}

// MARK: Shelves

/// A horizontal shelf with Music's page arrows at its edges on hover.
struct MacShelfScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @State private var position = ScrollPosition()
    @State private var geometry: ScrollGeometry?
    @State private var isHovered = false

    var body: some View {
        ScrollView(.horizontal) {
            content()
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, new in geometry = new }
        .overlay(alignment: .leading) {
            arrow(-1, symbol: "chevron.left", label: "Previous Page")
        }
        .overlay(alignment: .trailing) {
            arrow(1, symbol: "chevron.right", label: "Next Page")
        }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
    }

    @ViewBuilder
    private func arrow(_ direction: CGFloat, symbol: String, label: LocalizedStringKey) -> some View {
        if isHovered, let geometry, canScroll(direction, in: geometry) {
            Button { page(direction, in: geometry) } label: {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.horizontal, 6)
            .help(Text(label))
            .accessibilityLabel(Text(label))
            .transition(.opacity)
        }
    }

    private func bounds(_ geometry: ScrollGeometry) -> ClosedRange<CGFloat> {
        let lower = -geometry.contentInsets.leading
        let upper = max(lower, geometry.contentSize.width + geometry.contentInsets.trailing - geometry.containerSize.width)
        return lower...upper
    }

    private func canScroll(_ direction: CGFloat, in geometry: ScrollGeometry) -> Bool {
        let range = bounds(geometry)
        let x = geometry.contentOffset.x
        return direction < 0 ? x > range.lowerBound + 1 : x < range.upperBound - 1
    }

    private func page(_ direction: CGFloat, in geometry: ScrollGeometry) {
        let range = bounds(geometry)
        let target = geometry.contentOffset.x + direction * (geometry.containerSize.width - 120)
        withAnimation(.smooth(duration: 0.45)) {
            position.scrollTo(x: min(max(target, range.lowerBound), range.upperBound))
        }
    }
}
#endif

import SwiftUI
import PlexKit

/// Side margin of Home's shelves: the page's on the Mac, the iPhone's 16 elsewhere.
enum ShelfMetrics {
    #if os(macOS)
    static let margin: CGFloat = 28
    static let featuredMargin: CGFloat = 28
    #else
    static let margin: CGFloat = 16
    static let featuredMargin: CGFloat = 20
    #endif
}

/// A shelf's horizontal scroll view: on the Mac, with page arrows on hover.
struct ShelfScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            #if os(macOS)
            MacShelfScrollView(content: content)
            #else
            ScrollView(.horizontal, content: content)
            #endif
        }
        .scrollClipDisabled()
        #if os(macOS)
        .shelfEdges(vertical: 40)
        #else
        .clipShape(ShelfClip())
        #endif
    }
}

private struct ShelfEdges: ViewModifier {
    let vertical: CGFloat
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.mask {
                HStack(spacing: 0) {
                    LinearGradient(gradient: .fade(to: .black), startPoint: .leading, endPoint: .trailing)
                        .frame(width: 24)
                    Rectangle()
                }
                .padding(.vertical, -vertical)
            }
        } else {
            content
        }
    }
}

/// Cuts a shelf at its sides only: the cards' shadows go on above and below it.
nonisolated private struct ShelfClip: Shape {
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: 0, dy: -40)) }
}

extension View {
    /// Cuts a shelf at its sides only (its shadows go on `vertical` points above and
    /// below), fading towards the sidebar: with no panel there, a sharp cut would look
    /// like a mistake. At rest the first card starts after the fade. Off, nothing changes.
    func shelfEdges(vertical: CGFloat, isOn: Bool = true) -> some View {
        modifier(ShelfEdges(vertical: vertical, isOn: isOn))
    }

    /// Play and "…" over a cover on hover (Mac only).
    func cardHoverControls(for item: PlexMetadata) -> some View {
        #if os(macOS)
        modifier(MacCardHoverControls(item: item))
        #else
        self
        #endif
    }
}
