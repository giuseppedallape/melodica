import SwiftUI
import PlexKit

// MARK: Artists

/// Every artist as a list, a grid of portraits or a wall of photos, in the order and
/// with the filter chosen in the page's options.
struct ArtistsView: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @State private var seed = UInt64.random(in: .min ... .max)

    private let list: WritableKeyPath<LibraryLook, CollectionOptions> = \.artists

    var body: some View {
        CachedList(name: "artists") {
            try await library.server.artists(limit: nil)
        } content: { all in
            let options = settings.look.library.artists
            let artists = options.apply(to: all, seed: seed, isFavorite: library.isFavorite)
            Group {
                switch options.layout {
                case .list:
                    List {
                        if hasTop(options) {
                            top(shown: artists.count, total: all.count)
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                                .listRowSeparator(.hidden)
                        }
                        LetterSections(items: artists, enabled: options.sort.isAlphabetical, reversed: options.reversed) { artist in
                            ArtistListRow(artist: artist)
                                #if os(macOS)
                                .listRowInsets(.horizontal, ShelfMetrics.margin)
                                #endif
                        }
                    }
                    .listStyle(.plain)
                    .densityRows()
                case .grid, .wall:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            top(shown: artists.count, total: all.count)
                            ArtistGrid(artists: artists, size: options.size, isWall: options.layout == .wall)
                        }
                        .padding(.vertical)
                    }
                }
            }
            .overlay {
                if artists.isEmpty, !all.isEmpty { NothingMatches(list: list) }
            }
        }
        .tabTitle("Artists")
        .libraryOptions { menu }
    }

    private var menu: some View {
        LibraryOptionsMenu(list: list, sorts: LibrarySort.forArtists)
    }

    @ViewBuilder
    private func top(shown: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(macOS)
            LibraryPageTitle(title: "Artists") { menu }
            #endif
            ActiveFilters(list: list, shown: shown, total: total)
        }
    }
}

struct ArtistListRow: View {
    @Environment(AppSettings.self) private var settings
    let artist: PlexMetadata

    var body: some View {
        let density = settings.look.library.density
        PlexLink(item: artist, context: "artists") {
            HStack(spacing: 12) {
                ArtworkView(path: artist.thumb, size: density.artwork, isCircle: true)
                    .frame(width: density.artwork)
                    .zoomSourceHere()
                VStack(alignment: .leading, spacing: 1) {
                    Text(artist.title)
                        .font(density.titleFont)
                    if density == .roomy, let plays = artist.viewCount, plays > 0 {
                        Text("\(plays) plays")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .playbackContextMenu(for: artist)
        .listRowInsets(.vertical, density.rowInset)
    }
}

/// Portraits in circles with the name below, as Apple Music; or a wall of square
/// photos, edge to edge, the name across the bottom of each.
private struct ArtistGrid: View {
    let artists: [PlexMetadata]
    let size: GridSize
    let isWall: Bool

    var body: some View {
        let spacing: CGFloat = isWall ? 3 : 16
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.minimumWidth(wall: isWall)), spacing: spacing)], spacing: isWall ? spacing : spacing + 4) {
            ForEach(artists) { artist in
                PlexLink(item: artist, context: "artists") {
                    if isWall { tile(artist) } else { portrait(artist) }
                }
                .buttonStyle(.pressableCard)
                .playbackContextMenu(for: artist)
            }
        }
        .padding(.horizontal, isWall ? 3 : ShelfMetrics.margin)
    }

    private func portrait(_ artist: PlexMetadata) -> some View {
        VStack(spacing: 8) {
            ArtworkView(path: artist.thumb, size: size.minimumWidth(wall: false) * 1.3, isCircle: true)
                .zoomSourceHere()
            Text(artist.title)
                .font(AlbumCard.font)
                .lineLimit(1)
        }
        .contentShape(.rect)
    }

    private func tile(_ artist: PlexMetadata) -> some View {
        ArtworkView(path: artist.thumb, size: size.minimumWidth(wall: true) * 1.4, cornerRadius: 2, showsBorder: false, cropAlignment: .top)
            .zoomSourceHere()
            .overlay(alignment: .bottomLeading) {
                Text(artist.title)
                    .font(size == .small ? .caption2.weight(.semibold) : .footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(size == .small ? 5 : 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .bottom) {
                        LinearGradient(gradient: .fade(to: .black, opacity: 0.7), startPoint: .top, endPoint: .bottom)
                            .padding(.top, -20)
                    }
            }
            .clipShape(.rect(cornerRadius: 2))
    }
}

// MARK: Albums

/// Every album as a grid, a list or a wall of covers.
struct AlbumsView: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @State private var seed = UInt64.random(in: .min ... .max)

    private let list: WritableKeyPath<LibraryLook, CollectionOptions> = \.albums

    var body: some View {
        CachedList(name: "albums") {
            try await library.server.albums(start: 0, limit: nil)
        } content: { all in
            let options = settings.look.library.albums
            let albums = options.apply(to: all, seed: seed, isFavorite: library.isFavorite)
            Group {
                switch options.layout {
                case .list:
                    List {
                        if hasTop(options) {
                            top(all: all, shown: albums.count)
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                                .listRowSeparator(.hidden)
                        }
                        LetterSections(items: albums, enabled: options.sort.isAlphabetical, reversed: options.reversed) { album in
                            AlbumListRow(album: album)
                                #if os(macOS)
                                .listRowInsets(.horizontal, ShelfMetrics.margin)
                                #endif
                        }
                    }
                    .listStyle(.plain)
                    .densityRows()
                case .grid, .wall:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            top(all: all, shown: albums.count)
                            if options.layout == .wall {
                                CoverWall(albums: albums, size: options.size)
                            } else {
                                AlbumGrid(albums: albums, context: "albums", minimumWidth: options.size.minimumWidth(wall: false))
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .overlay {
                if albums.isEmpty, !all.isEmpty { NothingMatches(list: list) }
            }
            .libraryOptions { menu(all) }
        }
        .tabTitle("Albums")
    }

    private func menu(_ all: [PlexMetadata]) -> some View {
        LibraryOptionsMenu(list: list, sorts: LibrarySort.forAlbums, decades: Self.decades(in: all), genres: Self.genres(in: all))
    }

    @ViewBuilder
    private func top(all: [PlexMetadata], shown: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(macOS)
            LibraryPageTitle(title: "Albums") { menu(all) }
            #endif
            ActiveFilters(list: list, shown: shown, total: all.count)
        }
    }

    /// The decades the library has albums from, newest first.
    static func decades(in albums: [PlexMetadata]) -> [Int] {
        Set(albums.compactMap { $0.year.map { $0 / 10 * 10 } }).sorted(by: >)
    }

    /// Genres on at least two albums, the commonest first.
    static func genres(in albums: [PlexMetadata]) -> [String] {
        var counts: [String: Int] = [:]
        for album in albums { for genre in album.genres ?? [] { counts[genre.tag, default: 0] += 1 } }
        return counts.filter { $0.value > 1 }.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }.map(\.key)
    }
}

struct AlbumListRow: View {
    @Environment(AppSettings.self) private var settings
    let album: PlexMetadata

    var body: some View {
        let density = settings.look.library.density
        PlexLink(item: album, context: "albums") {
            HStack(spacing: 12) {
                ArtworkView(path: album.artworkPath, size: density.artwork, cornerRadius: density == .compact ? 4 : 6)
                    .frame(width: density.artwork)
                    .zoomSourceHere()
                VStack(alignment: .leading, spacing: density == .compact ? 0 : 2) {
                    Text(album.title)
                        .font(density.titleFont)
                        .lineLimit(1)
                    Text(subtitle(density))
                        .font(density == .compact ? .caption : .subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .playbackContextMenu(for: album)
        .listRowInsets(.vertical, density.rowInset)
    }

    /// "Artist", "Artist · 1983", "Artist · 1983 · 9 songs" as the row gets taller.
    private func subtitle(_ density: RowDensity) -> String {
        var parts = [album.artistName].compactMap { $0 }
        if density != .compact, let year = album.year { parts.append(String(year)) }
        if density == .roomy, let count = album.leafCount {
            parts.append(String(localized: "\(count) songs"))
        }
        return parts.joined(separator: " · ")
    }
}

/// Covers and nothing else, nearly touching: the record shop's wall. In one run, or in
/// parts with a name each.
struct CoverWall: View {
    struct Part: Identifiable {
        let id: Int
        var title: Text?
        var albums: [PlexMetadata]
    }

    let parts: [Part]
    let size: GridSize

    init(albums: [PlexMetadata], size: GridSize) {
        self.init(parts: [Part(id: 0, albums: albums)], size: size)
    }

    init(parts: [Part], size: GridSize) {
        self.parts = parts
        self.size = size
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.minimumWidth(wall: true)), spacing: 3)], spacing: 3) {
            ForEach(parts) { part in
                Section {
                    ForEach(part.albums) { cover($0) }
                } header: {
                    if let title = part.title {
                        title
                            .font(.title2.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, ShelfMetrics.margin - 3)
                            .padding(.top, 18)
                            .padding(.bottom, 6)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
        }
        .padding(.horizontal, 3)
    }

    private func cover(_ album: PlexMetadata) -> some View {
        PlexLink(item: album, context: "albums") {
            ArtworkView(path: album.artworkPath, size: size.minimumWidth(wall: true) * 1.4, cornerRadius: 2, showsBorder: false)
                .zoomSourceHere()
                .cardHoverControls(for: album)
        }
        .buttonStyle(.pressableCard)
        .playbackContextMenu(for: album)
        .accessibilityLabel(Text(album.title))
    }
}

// MARK: Songs

struct SongsView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.isWide) private var isWide
    @State private var seed = UInt64.random(in: .min ... .max)

    private let list: WritableKeyPath<LibraryLook, CollectionOptions> = \.songs

    var body: some View {
        CachedList(name: "songs") {
            try await library.server.tracks()
        } content: { all in
            let tracks = settings.look.library.songs.apply(to: all, seed: seed, isFavorite: library.isFavorite)
            if isWide {
                SongsTable(tracks: tracks)
            } else {
                List {
                    if settings.look.library.songs.isFiltered {
                        ActiveFilters(list: list, shown: tracks.count, total: all.count)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                    }
                    PlayShuffleButtons {
                        player.play(tracks)
                    } shuffle: {
                        player.play(tracks, shuffled: true)
                    }
                    .listRowSeparator(.hidden)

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
                    if tracks.isEmpty, !all.isEmpty { NothingMatches(list: list) }
                }
            }
        }
        .tabTitle("Songs")
        .libraryOptions {
            if !isWide {
                LibraryOptionsMenu(list: list, sorts: LibrarySort.forSongs, layouts: [.list])
            }
        }
    }
}

// MARK: Pieces

/// Whether a list has a first row: the Mac's title and options, any active filters.
private func hasTop(_ options: CollectionOptions) -> Bool {
    #if os(macOS)
    true
    #else
    options.isFiltered
    #endif
}

/// Alphabetical lists in letter sections with the index down the side, as Contacts;
/// any other order as one plain run.
struct LetterSections<Row: View>: View {
    let items: [PlexMetadata]
    let enabled: Bool
    let reversed: Bool
    @ViewBuilder let row: (PlexMetadata) -> Row

    var body: some View {
        if enabled {
            ForEach(groups, id: \.letter) { group in
                Section(group.letter) {
                    ForEach(group.items) { row($0) }
                }
                .sectionIndexLabel(group.letter)
            }
        } else {
            ForEach(items) { row($0) }
        }
    }

    /// Runs of the same first letter, in the items' order; "#" (numbers, symbols) last
    /// from A to Z, first from Z to A.
    private var groups: [(letter: String, items: [PlexMetadata])] {
        var groups: [(letter: String, items: [PlexMetadata])] = []
        var symbols: [PlexMetadata] = []
        for item in items {
            let first = (item.titleSort ?? item.title)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .prefix(1).uppercased()
            guard first.first?.isLetter == true else {
                symbols.append(item)
                continue
            }
            if groups.last?.letter == first {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append((first, [item]))
            }
        }
        guard !symbols.isEmpty else { return groups }
        return reversed ? [("#", symbols)] + groups : groups + [("#", symbols)]
    }
}

extension View {
    /// Rows as tall as the chosen density: shorter than a List's usual minimum when compact.
    func densityRows() -> some View {
        modifier(DensityRows())
    }
}

private struct DensityRows: ViewModifier {
    @Environment(AppSettings.self) private var settings

    func body(content: Content) -> some View {
        content.environment(\.defaultMinListRowHeight, settings.look.library.density.minRowHeight)
    }
}
