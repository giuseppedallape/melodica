import SwiftUI
import PlexKit

/// How the library's lists look: how tall the rows are, and for artists and albums
/// whether they're a list, a grid or a wall of covers, in which order, with which filter.
/// Part of `Look`; every field decodes on its own.
nonisolated struct LibraryLook: Codable, Equatable {
    /// Rows of songs everywhere (albums, playlists, Songs) and of the lists.
    var density = RowDensity.standard
    /// The Library tab's own page, on the iPhone (the iPad and the Mac have the sidebar).
    var home = LibraryHome.tiles
    var artists = CollectionOptions(layout: .list, sort: .name)
    var albums = CollectionOptions(layout: .grid, sort: .name)
    var songs = CollectionOptions(layout: .list, sort: .name)
    /// The Library tab as a wall: by year, so it falls into decades.
    var wall = CollectionOptions(layout: .wall, sort: .year, size: .small)

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = LibraryLook()
        density = (try? c.decodeIfPresent(RowDensity.self, forKey: .density)) ?? base.density
        home = (try? c.decodeIfPresent(LibraryHome.self, forKey: .home)) ?? base.home
        wall = (try? c.decodeIfPresent(CollectionOptions.self, forKey: .wall)) ?? base.wall
        artists = (try? c.decodeIfPresent(CollectionOptions.self, forKey: .artists)) ?? base.artists
        albums = (try? c.decodeIfPresent(CollectionOptions.self, forKey: .albums)) ?? base.albums
        songs = (try? c.decodeIfPresent(CollectionOptions.self, forKey: .songs)) ?? base.songs
    }
}

/// What the Library tab opens on.
nonisolated enum LibraryHome: String, LookOption {
    /// A coloured tile for each section, with covers from the library.
    case tiles
    /// The music at once; the sections are buttons along the top.
    case tabs
    /// Every cover, decade by decade.
    case wall

    var title: LocalizedStringKey {
        switch self {
        case .tiles: "Tiles"
        case .tabs: "Tabs"
        case .wall: "Wall"
        }
    }

    var systemImage: String {
        switch self {
        case .tiles: "rectangle.grid.2x2.fill"
        case .tabs: "rectangle.topthird.inset.filled"
        case .wall: "square.grid.3x3.fill"
        }
    }
}

/// One list's choices.
nonisolated struct CollectionOptions: Codable, Equatable {
    var layout: CollectionLayout
    var size = GridSize.medium
    var sort: LibrarySort
    /// The other way round from the sort's natural order (A→Z, newest first…).
    var reversed = false
    var filter = LibraryFilter.all
    /// Albums of one decade only (its first year), or of one genre.
    var decade: Int?
    var genre: String?

    init(layout: CollectionLayout, sort: LibrarySort, size: GridSize = .medium) {
        self.layout = layout
        self.size = size
        self.sort = sort
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layout = (try? c.decodeIfPresent(CollectionLayout.self, forKey: .layout)) ?? .list
        size = (try? c.decodeIfPresent(GridSize.self, forKey: .size)) ?? .medium
        sort = (try? c.decodeIfPresent(LibrarySort.self, forKey: .sort)) ?? .name
        reversed = (try? c.decodeIfPresent(Bool.self, forKey: .reversed)) ?? false
        filter = (try? c.decodeIfPresent(LibraryFilter.self, forKey: .filter)) ?? .all
        decade = try? c.decodeIfPresent(Int.self, forKey: .decade)
        genre = try? c.decodeIfPresent(String.self, forKey: .genre)
    }

    /// Something is hidden: the list says so, with a way back to everything.
    var isFiltered: Bool { filter != .all || decade != nil || genre != nil }

    mutating func clearFilters() {
        filter = .all
        decade = nil
        genre = nil
    }

    /// The items to show, filtered and in order. `isFavorite` knows this session's stars.
    func apply(to items: [PlexMetadata], seed: UInt64, isFavorite: (PlexMetadata) -> Bool) -> [PlexMetadata] {
        let kept = items.filter { item in
            switch filter {
            case .all: break
            case .favorites: if !isFavorite(item) { return false }
            case .played: if (item.viewCount ?? 0) == 0 { return false }
            case .neverPlayed: if (item.viewCount ?? 0) > 0 { return false }
            }
            if let decade, (item.year ?? item.parentYear).map({ $0 / 10 * 10 }) != decade { return false }
            if let genre, item.genres?.contains(where: { $0.tag == genre }) != true { return false }
            return true
        }
        return sort.sorted(kept, reversed: reversed, seed: seed)
    }
}

nonisolated enum RowDensity: String, LookOption {
    case compact, standard, roomy

    var title: LocalizedStringKey {
        switch self {
        case .compact: "Compact"
        case .standard: "Standard"
        case .roomy: "Roomy"
        }
    }

    var systemImage: String {
        switch self {
        case .compact: "line.3.horizontal"
        case .standard: "list.bullet"
        case .roomy: "rectangle.grid.1x2"
        }
    }

    /// Covers in song rows and list rows.
    var artwork: CGFloat {
        switch self {
        case .compact: 34
        case .standard: 44
        case .roomy: 60
        }
    }

    /// Space above and below each row in a list.
    var rowInset: CGFloat {
        switch self {
        case .compact: 3
        case .standard: 8
        case .roomy: 13
        }
    }

    /// The title in rows with a cover.
    var titleFont: Font {
        switch self {
        case .compact: .callout
        case .standard: .body
        case .roomy: .headline
        }
    }

    /// Rows with nothing but a number and a title (an album's songs).
    var minRowHeight: CGFloat {
        #if os(macOS)
        // A pointer needs less than a finger: Mac lists are denser, as Music's are.
        switch self {
        case .compact: 24
        case .standard: 32
        case .roomy: 44
        }
        #else
        switch self {
        case .compact: 30
        case .standard: 44
        case .roomy: 56
        }
        #endif
    }
}

nonisolated enum CollectionLayout: String, LookOption {
    case list, grid, wall

    var title: LocalizedStringKey {
        switch self {
        case .list: "List"
        case .grid: "Grid"
        case .wall: "Wall"
        }
    }

    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .grid: "square.grid.2x2"
        case .wall: "square.grid.3x3.fill"
        }
    }
}

nonisolated enum GridSize: String, LookOption {
    case small, medium, large

    var title: LocalizedStringKey {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    var systemImage: String {
        switch self {
        case .small: "square.grid.4x3.fill"
        case .medium: "square.grid.3x2.fill"
        case .large: "square.grid.2x2.fill"
        }
    }

    /// Narrowest a grid cell gets; the columns fill the width.
    func minimumWidth(wall: Bool) -> CGFloat {
        #if os(macOS)
        let widths: [CGFloat] = wall ? [90, 130, 190] : [130, 170, 230]
        #else
        let widths: [CGFloat] = wall ? [72, 110, 170] : [100, 150, 240]
        #endif
        return switch self {
        case .small: widths[0]
        case .medium: widths[1]
        case .large: widths[2]
        }
    }
}

nonisolated enum LibrarySort: String, LookOption {
    case name, artist, album, year, recentlyAdded, recentlyPlayed, mostPlayed, random

    /// What each list can be sorted by.
    static let forArtists: [LibrarySort] = [.name, .recentlyAdded, .recentlyPlayed, .mostPlayed, .random]
    static let forAlbums: [LibrarySort] = [.name, .artist, .year, .recentlyAdded, .recentlyPlayed, .mostPlayed, .random]
    static let forSongs: [LibrarySort] = [.name, .artist, .album, .recentlyAdded, .recentlyPlayed, .mostPlayed, .random]

    var title: LocalizedStringKey {
        switch self {
        case .name: "Title"
        case .artist: "Artist"
        case .album: "Album"
        case .year: "Release Year"
        case .recentlyAdded: "Recently Added"
        case .recentlyPlayed: "Recently Played"
        case .mostPlayed: "Most Played"
        case .random: "Shuffled"
        }
    }

    var systemImage: String {
        switch self {
        case .name: "textformat"
        case .artist: "music.microphone"
        case .album: "square.stack"
        case .year: "calendar"
        case .recentlyAdded: "plus.circle"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .mostPlayed: "flame"
        case .random: "shuffle"
        }
    }

    /// The two directions, natural one first ("A to Z", "Z to A"); none for shuffled.
    var directions: (LocalizedStringKey, LocalizedStringKey)? {
        switch self {
        case .name, .artist, .album: ("A to Z", "Z to A")
        case .year: ("Newest First", "Oldest First")
        case .recentlyAdded, .recentlyPlayed: ("Latest First", "Earliest First")
        case .mostPlayed: ("Most First", "Least First")
        case .random: nil
        }
    }

    /// Alphabetical lists get letter sections and the index down the side.
    var isAlphabetical: Bool { self == .name }

    func sorted(_ items: [PlexMetadata], reversed: Bool, seed: UInt64) -> [PlexMetadata] {
        if self == .random {
            var generator = SeededGenerator(seed: seed)
            return items.shuffled(using: &generator)
        }
        func text(_ value: String?) -> String { value ?? "" }
        let ordered: [PlexMetadata] = switch self {
        case .name:
            items.sorted { Self.ascending(text($0.titleSort ?? $0.title), text($1.titleSort ?? $1.title)) }
        case .artist:
            items.sorted {
                let l = text($0.artistName ?? $0.grandparentTitle), r = text($1.artistName ?? $1.grandparentTitle)
                return l == r ? ($0.year ?? 0, $0.title) < ($1.year ?? 0, $1.title) : Self.ascending(l, r)
            }
        case .album:
            items.sorted {
                let l = text($0.parentTitle), r = text($1.parentTitle)
                return l == r ? ($0.index ?? 0) < ($1.index ?? 0) : Self.ascending(l, r)
            }
        case .year:
            items.sorted { ($0.year ?? $0.parentYear ?? 0) > ($1.year ?? $1.parentYear ?? 0) }
        case .recentlyAdded:
            items.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        case .recentlyPlayed:
            items.sorted { ($0.lastViewedAt ?? 0) > ($1.lastViewedAt ?? 0) }
        case .mostPlayed:
            items.sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
        case .random:
            items
        }
        return reversed ? ordered.reversed() : ordered
    }

    /// As Finder sorts: case and accents ignored, numbers by value.
    private static func ascending(_ lhs: String, _ rhs: String) -> Bool {
        lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
}

nonisolated enum LibraryFilter: String, LookOption {
    case all, favorites, played, neverPlayed

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .favorites: "Favorites"
        case .played: "Played"
        case .neverPlayed: "Never Played"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "music.note.list"
        case .favorites: "star"
        case .played: "play.circle"
        case .neverPlayed: "sparkles"
        }
    }
}

/// The same shuffle while a list stays open (and a new one next time).
nonisolated struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}
