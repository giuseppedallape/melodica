#if os(iOS)
import SwiftUI
import PlexKit

/// A part of the library: a tile, a button along the top or an entry in the wall's menu,
/// and the page behind it.
enum LibrarySection: String, CaseIterable, Identifiable {
    case albums, artists, songs, playlists, favorites, genres, decades, downloaded

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .albums: "Albums"
        case .artists: "Artists"
        case .songs: "Songs"
        case .playlists: "Playlists"
        case .favorites: "Favorite Songs"
        case .genres: "Genres"
        case .decades: "Decades"
        case .downloaded: "Downloaded"
        }
    }

    var systemImage: String {
        switch self {
        case .albums: "square.stack"
        case .artists: "music.microphone"
        case .songs: "music.note"
        case .playlists: "music.note.list"
        case .favorites: "star"
        case .genres: "guitars"
        case .decades: "calendar"
        case .downloaded: "arrow.down.circle"
        }
    }

    /// The tile's: deep enough for white words, by day and by night.
    var color: Color {
        switch self {
        case .albums: Color(red: 0.36, green: 0.30, blue: 0.78)
        case .artists: Color(red: 0.78, green: 0.25, blue: 0.40)
        case .songs: Color(red: 0.15, green: 0.42, blue: 0.78)
        case .playlists: Color(red: 0.03, green: 0.48, blue: 0.47)
        case .favorites: Color(red: 0.74, green: 0.38, blue: 0.05)
        case .genres: Color(red: 0.55, green: 0.26, blue: 0.68)
        case .decades: Color(red: 0.53, green: 0.35, blue: 0.25)
        case .downloaded: Color(red: 0.14, green: 0.46, blue: 0.30)
        }
    }

    /// The same page as a tab of its own, when it can be one.
    var barTab: BarTab? {
        switch self {
        case .albums: .albums
        case .artists: .artists
        case .songs: .songs
        case .playlists: .playlists
        case .downloaded: .downloaded
        case .favorites, .genres, .decades: nil
        }
    }

    @ViewBuilder var page: some View {
        switch self {
        case .albums: AlbumsView()
        case .artists: ArtistsView()
        case .songs: SongsView()
        case .playlists: PlaylistsView()
        case .favorites: FavoriteSongsView()
        case .genres: AlbumGroupsView(kind: .genres)
        case .decades: AlbumGroupsView(kind: .decades)
        case .downloaded: DownloadedView()
        }
    }
}

enum LibraryDestination: Hashable {
    case section(LibrarySection)
    case group(AlbumGroup.Key)
}

/// The Library tab, in the form chosen in Personalization ▸ Library.
struct LibraryView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Group {
            switch settings.look.library.home {
            case .tiles: LibraryTiles()
            case .tabs: LibraryTabs()
            case .wall: LibraryWall()
            }
        }
        .navigationDestination(for: LibraryDestination.self) { destination in
            switch destination {
            case .section(let section): section.page
            case .group(let key): AlbumGroupPage(key: key)
            }
        }
    }
}

// MARK: Tiles

/// A coloured tile for each section, those with covers showing the library's own.
private struct LibraryTiles: View {
    @Environment(Library.self) private var library
    @Environment(DownloadManager.self) private var downloads

    @State private var albums: [PlexMetadata] = []
    @State private var artists: [PlexMetadata] = []

    private let spacing: CGFloat = 12

    var body: some View {
        ScrollView {
            VStack(spacing: spacing) {
                tile(.albums, height: 176, count: albums.count) {
                    fan(newest, side: 122, step: 58)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .padding(.trailing, 26)
                }
                HStack(spacing: spacing) {
                    tile(.artists, height: 156) {
                        HStack(spacing: -20) {
                            ForEach(favoriteArtists) { artist in
                                ArtworkView(path: artist.thumb, size: 70, isCircle: true, showsBorder: false)
                                    .frame(width: 70)
                                    .overlay { Circle().strokeBorder(LibrarySection.artists.color, lineWidth: 2.5) }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    tile(.playlists, height: 156) {
                        let covers = library.playlists.compactMap(\.artworkPath).prefix(2)
                        if covers.isEmpty {
                            symbol(.playlists)
                        } else {
                            fan(covers, side: 80, step: 40)
                                .padding(.top, 14)
                                .padding(.trailing, 18)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        }
                    }
                }
                HStack(spacing: spacing) {
                    symbolTile(.songs)
                    symbolTile(.favorites)
                }
                HStack(spacing: spacing) {
                    symbolTile(.genres)
                    symbolTile(.decades)
                }
                let kept = downloads.albums
                tile(.downloaded, height: 96, count: kept.count) {
                    if kept.isEmpty {
                        symbol(.downloaded)
                    } else {
                        fan(kept.compactMap(\.artworkPath).prefix(3), side: 64, step: 40)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .padding(.trailing, 20)
                    }
                }
            }
            .padding(.horizontal, ShelfMetrics.margin)
            .padding(.vertical, 8)
        }
        .tabTitle("Library")
        .task(id: ObjectIdentifier(library)) { await load() }
    }

    /// The last ones to arrive, so the tile changes as the library grows.
    private var newest: ArraySlice<String> {
        albums.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }.compactMap(\.artworkPath).prefix(3)
    }

    private var favoriteArtists: ArraySlice<PlexMetadata> {
        artists.filter { $0.thumb != nil }.sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }.prefix(3)
    }

    /// Last time's covers at once, the fresh ones after; both lists are then ready for
    /// the pages behind the tiles.
    private func load() async {
        let server = library.server
        let albumsFile = ListCache.file("albums", server: server), artistsFile = ListCache.file("artists", server: server)
        if let saved = await ListCache.read(albumsFile) { albums = saved }
        if let saved = await ListCache.read(artistsFile) { artists = saved }
        async let freshAlbums = try? server.albums(start: 0, limit: nil)
        async let freshArtists = try? server.artists(limit: nil)
        if let fresh = await freshAlbums {
            withAnimation(.smooth) { albums = fresh }
            ListCache.write(fresh, to: albumsFile)
        }
        if let fresh = await freshArtists {
            withAnimation(.smooth) { artists = fresh }
            ListCache.write(fresh, to: artistsFile)
        }
        await library.reloadPlaylists()
    }

    private func tile<Art: View>(_ section: LibrarySection, height: CGFloat, count: Int = 0, @ViewBuilder art: () -> Art) -> some View {
        NavigationLink(value: LibraryDestination.section(section)) {
            Rectangle()
                .fill(section.color.gradient)
                .overlay { art().accessibilityHidden(true) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(section.title)
                            .font(.title3.bold())
                        if count > 1 {
                            Text("\(count) albums")
                                .font(.subheadline)
                                .opacity(0.85)
                        }
                    }
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(14)
                }
                .frame(height: height)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.pressableCard)
    }

    private func symbolTile(_ section: LibrarySection) -> some View {
        tile(section, height: 96) { symbol(section) }
    }

    private func symbol(_ section: LibrarySection) -> some View {
        Image(systemName: section.systemImage)
            .symbolVariant(.fill)
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(.white.opacity(0.35))
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    /// Covers held like cards, the first on top at the right.
    private func fan(_ paths: ArraySlice<String>, side: CGFloat, step: CGFloat) -> some View {
        let paths = Array(paths)
        return ZStack(alignment: .trailing) {
            ForEach(Array(paths.enumerated().reversed()), id: \.offset) { index, path in
                ArtworkView(path: path, size: side, cornerRadius: side * 0.09)
                    .frame(width: side)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
                    .rotationEffect(.degrees(6 - Double(index) * 9))
                    .offset(x: -CGFloat(index) * step)
            }
        }
    }
}

// MARK: Tabs

/// The music at once, the sections along the top: a tap changes the page in place, and
/// the last one is there next time.
private struct LibraryTabs: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage("library.section") private var saved = LibrarySection.albums.rawValue

    var body: some View {
        // What has a tab of its own in the bar isn't repeated here.
        let bar = settings.look.tabBar.shown
        let sections = LibrarySection.allCases.filter { section in
            section.barTab.map { !bar.contains($0) } ?? true
        }
        let current = sections.first { $0.rawValue == saved } ?? sections[0]
        // The row outlives the page it changes, so it keeps its place.
        ZStack {
            current.page
                .id(current)
                .environment(\.enclosingTitle, "Library")
        }
        .safeAreaBar(edge: .top) { SectionButtons(sections: sections, current: current, saved: $saved) }
    }
}

private struct SectionButtons: View {
    let sections: [LibrarySection]
    let current: LibrarySection
    @Binding var saved: String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(sections) { section in
                        let isOn = section == current
                        Button { saved = section.rawValue } label: {
                            Text(section.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 38)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .id(section)
                    }
                }
                .padding(.horizontal, ShelfMetrics.margin)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: current)
            // To the middle, so the ones after it come into view.
            .task(id: current) {
                // Once it's laid out: before, there's nowhere to go.
                try? await Task.sleep(for: .milliseconds(50))
                withAnimation(.smooth) { proxy.scrollTo(current, anchor: .center) }
            }
        }
    }
}

// MARK: Wall

/// Every cover, nearly touching, decade by decade. The rest of the library is in a menu.
private struct LibraryWall: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.openPage) private var openPage
    @State private var seed = UInt64.random(in: .min ... .max)

    private let list: WritableKeyPath<LibraryLook, CollectionOptions> = \.wall

    var body: some View {
        CachedList(name: "albums") {
            try await library.server.albums(start: 0, limit: nil)
        } content: { all in
            let options = settings.look.library.wall
            let albums = options.apply(to: all, seed: seed, isFavorite: library.isFavorite)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ActiveFilters(list: list, shown: albums.count, total: all.count)
                    CoverWall(parts: parts(albums, byDecade: options.sort == .year), size: options.size)
                }
                .padding(.bottom)
            }
            .overlay {
                if albums.isEmpty, !all.isEmpty { NothingMatches(list: list) }
            }
            .libraryOptions {
                LibraryOptionsMenu(
                    list: list, sorts: LibrarySort.forAlbums, layouts: [.wall],
                    decades: AlbumsView.decades(in: all), genres: AlbumsView.genres(in: all)
                )
            }
        }
        .tabTitle("Library")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Browse", systemImage: "square.grid.2x2") {
                    ForEach(LibrarySection.allCases) { section in
                        Button(section.title, systemImage: section.systemImage) {
                            openPage(LibraryDestination.section(section))
                        }
                    }
                }
            }
        }
    }

    /// Sorted by year already: a new part each time the decade changes.
    private func parts(_ albums: [PlexMetadata], byDecade: Bool) -> [CoverWall.Part] {
        guard byDecade else { return [CoverWall.Part(id: -1, albums: albums)] }
        var parts: [CoverWall.Part] = []
        for album in albums {
            let decade = album.year.map { $0 / 10 * 10 } ?? 0
            if parts.last?.id == decade {
                parts[parts.count - 1].albums.append(album)
            } else {
                parts.append(CoverWall.Part(id: decade, title: decade > 0 ? HomeComponent.decadeName(decade) : Text("No Year"), albums: [album]))
            }
        }
        return parts
    }
}

// MARK: Genres and decades

/// The albums of a genre or of a decade.
struct AlbumGroup: Identifiable {
    enum Key: Hashable {
        case genre(String)
        case decade(Int)

        var title: Text {
            switch self {
            case .genre(let name): Text(verbatim: name)
            case .decade(let decade): HomeComponent.decadeName(decade)
            }
        }

        func contains(_ album: PlexMetadata) -> Bool {
            switch self {
            case .genre(let name): album.genres?.contains { $0.tag == name } == true
            case .decade(let decade): album.year.map { $0 / 10 * 10 } == decade
            }
        }
    }

    enum Kind { case genres, decades }

    let key: Key
    let artworkPath: String?

    var id: Key { key }

    /// Every genre (the commonest first) or decade (the newest first), each with the cover
    /// of its most played album that no tile before it shows.
    static func all(_ kind: Kind, in albums: [PlexMetadata]) -> [AlbumGroup] {
        let keys: [Key] = switch kind {
        case .genres: AlbumsView.genres(in: albums).map { .genre($0) }
        case .decades: AlbumsView.decades(in: albums).map { .decade($0) }
        }
        let covers = albums.filter { $0.artworkPath != nil }.sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
        var used: Set<String> = []
        return keys.map { key in
            let album = covers.first { !used.contains($0.id) && key.contains($0) } ?? covers.first { key.contains($0) }
            if let album { used.insert(album.id) }
            return AlbumGroup(key: key, artworkPath: album?.artworkPath)
        }
    }
}

/// Library ▸ Genres (or Decades): a tile each, on a cover from its albums.
private struct AlbumGroupsView: View {
    @Environment(Library.self) private var library
    let kind: AlbumGroup.Kind

    var body: some View {
        CachedList(name: "albums") {
            try await library.server.albums(start: 0, limit: nil)
        } content: { albums in
            AlbumGroupGrid(groups: AlbumGroup.all(kind, in: albums))
        }
        .tabTitle(kind == .genres ? "Genres" : "Decades")
    }
}

private struct AlbumGroupGrid: View {
    let groups: [AlbumGroup]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(groups) { group in
                    NavigationLink(value: LibraryDestination.group(group.key)) {
                        ArtworkView(path: group.artworkPath, size: 220, cornerRadius: 0, showsBorder: false, aspectRatio: 1.5)
                            .overlay {
                                LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                            }
                            .overlay(alignment: .bottomLeading) {
                                group.key.title
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .padding(12)
                            }
                            .clipShape(.rect(cornerRadius: 18, style: .continuous))
                            // The cover is taller than the tile: clipped, but it would still take taps.
                            .contentShape(.rect(cornerRadius: 18))
                    }
                    .buttonStyle(.pressableCard)
                }
            }
            .padding(.horizontal, ShelfMetrics.margin)
            .padding(.vertical, 8)
        }
        .overlay {
            if groups.isEmpty { ContentUnavailableView("Nothing Here Yet", systemImage: "square.stack") }
        }
    }
}

private struct AlbumGroupPage: View {
    @Environment(Library.self) private var library
    let key: AlbumGroup.Key

    var body: some View {
        CachedList(name: "albums") {
            try await library.server.albums(start: 0, limit: nil)
        } content: { all in
            let albums = LibrarySort.artist.sorted(all.filter(key.contains), reversed: false, seed: 0)
            ScrollView {
                AlbumGrid(albums: albums, context: "albumGroup")
                    .padding(.vertical, 8)
            }
        }
        .navigationTitle(key.title)
        .toolbarTitleDisplayMode(.inlineLarge)
    }
}

// MARK: Favorite songs

private struct FavoriteSongsView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings

    var body: some View {
        AsyncContent {
            try await library.server.favoriteTracks(limit: 2000)
        } content: { tracks in
            List {
                if !tracks.isEmpty {
                    PlayShuffleButtons {
                        player.play(tracks)
                    } shuffle: {
                        player.play(tracks, shuffled: true)
                    }
                    .listRowSeparator(.hidden)
                }
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    Button { player.play(tracks, startingAt: index) } label: {
                        TrackRow(track: track, showsArtwork: true)
                    }
                    .buttonStyle(.plain)
                    .playbackContextMenu(for: track)
                    .listRowInsets(.vertical, settings.look.library.density.rowInset)
                }
            }
            .listStyle(.plain)
            .densityRows()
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
#endif
