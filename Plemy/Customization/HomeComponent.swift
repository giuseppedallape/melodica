import SwiftUI

/// One block of Home: what it shows (`kind`, with its own options) and how (`style`,
/// `size`, `count`). Home is a list of these, in order; the same kind can appear more
/// than once (two genres, two decades, this month's albums and this year's artists).
///
/// Every field decodes on its own with a fallback, so options added later never reset
/// the user's Home.
nonisolated struct HomeComponent: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var kind: HomeKind
    var style: HomeStyle
    var size = HomeSize.medium
    /// How many items, at most.
    var count = 12
    /// The user's own title; empty for the automatic one.
    var name = ""
    var isHidden = false

    // Options, each used by some kinds.
    var period = HomePeriod.month
    var content = HomeContent.albums
    /// A genre's title; `nil` picks one a day from what you listen to.
    var genre: String?
    /// A decade's first year (1980); `nil` picks one a day from the library.
    var decade: Int?

    static let counts = [6, 12, 24]

    init(_ kind: HomeKind, style: HomeStyle? = nil, size: HomeSize = .medium, count: Int = 12,
         period: HomePeriod = .month, content: HomeContent = .albums, isHidden: Bool = false) {
        self.kind = kind
        self.style = style ?? kind.defaultStyle
        self.size = size
        self.count = count
        self.period = period
        self.content = content
        self.isHidden = isHidden
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        id = value(.id, UUID())
        kind = try c.decode(HomeKind.self, forKey: .kind)
        style = value(.style, kind.defaultStyle)
        size = value(.size, .medium)
        count = value(.count, 12)
        name = value(.name, "")
        isHidden = value(.isHidden, false)
        period = value(.period, .month)
        content = value(.content, .albums)
        genre = try? c.decodeIfPresent(String.self, forKey: .genre)
        decade = try? c.decodeIfPresent(Int.self, forKey: .decade)
        // A style this kind can't show (after an update): its own default.
        if !styles.contains(style) { style = kind.defaultStyle }
    }

    /// What the items are: albums, artists, songs or playlists.
    var itemKind: HomeContent {
        switch kind {
        case .mostPlayed: content
        case .favorites: .songs
        case .topArtists: .artists
        case .playlists: .playlists
        default: .albums
        }
    }

    /// The styles this component can be shown in.
    var styles: [HomeStyle] {
        switch kind {
        case .featured: [.hero]
        case .albumOfTheDay: [.spotlight]
        default: itemKind.styles
        }
    }

    /// Which options its page offers.
    var hasSize: Bool { [.carousel, .coverFlow, .grid, .vinyl].contains(style) }
    var hasCount: Bool { ![.hero, .spotlight, .mosaic].contains(style) }

    /// The fresh Home: the old shelves plus the new ones, a mix of styles to show off.
    static let defaults: [HomeComponent] = [
        HomeComponent(.featured),
        HomeComponent(.recentlyPlayed, style: .carousel),
        HomeComponent(.mostPlayed, style: .coverFlow, period: .month, content: .albums),
        HomeComponent(.favorites, style: .list, count: 6),
        HomeComponent(.albumOfTheDay),
        HomeComponent(.recentlyAdded, style: .carousel),
        HomeComponent(.genre, style: .mosaic),
        HomeComponent(.topArtists, style: .carousel),
        HomeComponent(.onThisDay, style: .carousel),
        HomeComponent(.decade, style: .vinyl),
        HomeComponent(.rediscover, style: .carousel),
        HomeComponent(.mostPlayed, style: .list, count: 6, period: .year, content: .artists, isHidden: true),
        HomeComponent(.neverPlayed, style: .grid, size: .small, count: 6, isHidden: true),
        HomeComponent(.playlists, style: .carousel, isHidden: true),
    ]
}

// MARK: Kinds

/// What a Home component shows.
nonisolated enum HomeKind: String, Codable, CaseIterable, Identifiable {
    case featured
    case recentlyPlayed
    case recentlyAdded
    case mostPlayed
    case favorites
    case topArtists
    case albumOfTheDay
    case onThisDay
    case genre
    case decade
    case rediscover
    case neverPlayed
    case playlists

    var id: String { rawValue }

    /// Picked at random by the server: kept for the day instead of reshuffled.
    var isShuffled: Bool {
        self == .genre || self == .decade || self == .neverPlayed
    }

    var title: LocalizedStringKey {
        switch self {
        case .featured: "Featured"
        case .recentlyPlayed: "Recently Played"
        case .recentlyAdded: "Recently Added"
        case .mostPlayed: "Most Played"
        case .favorites: "Favorite Songs"
        case .topArtists: "Your Top Artists"
        case .albumOfTheDay: "Album of the Day"
        case .onThisDay: "On This Day"
        case .genre: "Genre"
        case .decade: "Decade"
        case .rediscover: "Rediscover"
        case .neverPlayed: "Never Played"
        case .playlists: "Your Playlists"
        }
    }

    /// One line on what it is, for the "Add" gallery.
    var blurb: LocalizedStringKey {
        switch self {
        case .featured: "Big cards: what you were listening to, what's new, what to rediscover."
        case .recentlyPlayed: "Albums you played lately."
        case .recentlyAdded: "The newest albums in your library."
        case .mostPlayed: "Your top albums, artists or songs of the week, month, year or ever."
        case .favorites: "Your five-star songs."
        case .topArtists: "The artists you play the most."
        case .albumOfTheDay: "One album from your library, a new one every day."
        case .onThisDay: "What you were listening to on this date in years past."
        case .genre: "Albums of one genre: yours to pick, or a different one each day."
        case .decade: "Albums of one decade: yours to pick, or a different one each day."
        case .rediscover: "Albums you played once and haven't for the longest time."
        case .neverPlayed: "Albums you've never played, a new pick each time."
        case .playlists: "Your playlists."
        }
    }

    var systemImage: String {
        switch self {
        case .featured: "rectangle.stack.fill"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .recentlyAdded: "sparkles"
        case .mostPlayed: "chart.bar.fill"
        case .favorites: "star.fill"
        case .topArtists: "music.microphone"
        case .albumOfTheDay: "sun.max.fill"
        case .onThisDay: "calendar"
        case .genre: "guitars.fill"
        case .decade: "hourglass"
        case .rediscover: "arrow.uturn.backward"
        case .neverPlayed: "questionmark.circle.fill"
        case .playlists: "music.note.list"
        }
    }

    var color: Color {
        switch self {
        case .featured: .pink
        case .recentlyPlayed: .blue
        case .recentlyAdded: .yellow
        case .mostPlayed: .orange
        case .favorites: .red
        case .topArtists: .purple
        case .albumOfTheDay: .orange
        case .onThisDay: .teal
        case .genre: .indigo
        case .decade: .brown
        case .rediscover: .green
        case .neverPlayed: .mint
        case .playlists: .cyan
        }
    }

    var defaultStyle: HomeStyle {
        switch self {
        case .featured: .hero
        case .albumOfTheDay: .spotlight
        case .favorites: .list
        default: .carousel
        }
    }
}

// MARK: Styles

/// How a component lays its items out.
nonisolated enum HomeStyle: String, LookOption {
    /// A row of cards to swipe through.
    case carousel
    /// Covers turned in 3D around the one in the middle, with reflections.
    case coverFlow
    /// Covers in columns.
    case grid
    /// One big cover beside small ones, tightly packed.
    case mosaic
    /// Numbered rows, like a chart.
    case list
    /// Records sliding out of their sleeves as they reach the middle.
    case vinyl
    /// Big cards in the cover's colour.
    case hero
    /// One album, large, with its record and buttons.
    case spotlight

    var title: LocalizedStringKey {
        switch self {
        case .carousel: "Carousel"
        case .coverFlow: "Cover Flow"
        case .grid: "Grid"
        case .mosaic: "Mosaic"
        case .list: "Ranked List"
        case .vinyl: "Vinyl"
        case .hero: "Large"
        case .spotlight: "Spotlight"
        }
    }

    var systemImage: String {
        switch self {
        case .carousel: "rectangle.split.3x1.fill"
        case .coverFlow: "rectangle.portrait.on.rectangle.portrait.angled.fill"
        case .grid: "square.grid.2x2.fill"
        case .mosaic: "square.grid.3x1.fill.below.line.grid.1x2"
        case .list: "list.number"
        case .vinyl: "record.circle"
        case .hero: "rectangle.fill"
        case .spotlight: "sun.max.fill"
        }
    }
}

nonisolated enum HomeSize: String, LookOption {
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
        case .small: "square.resize.down"
        case .medium: "square"
        case .large: "square.resize.up"
        }
    }

    /// Multiplies card widths.
    var scale: CGFloat {
        switch self {
        case .small: 0.75
        case .medium: 1
        case .large: 1.35
        }
    }
}

nonisolated enum HomePeriod: String, LookOption {
    case week, month, year, allTime

    var title: LocalizedStringKey {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        case .allTime: "All Time"
        }
    }

    var systemImage: String {
        switch self {
        case .week: "7.square.fill"
        case .month: "calendar"
        case .year: "calendar.circle.fill"
        case .allTime: "infinity"
        }
    }

    /// How far back it looks; `nil` for ever.
    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .year: 365
        case .allTime: nil
        }
    }
}

nonisolated enum HomeContent: String, LookOption {
    case albums, artists, songs, playlists

    /// What "Most Played" can rank.
    static let ranked: [HomeContent] = [.albums, .artists, .songs]

    var title: LocalizedStringKey {
        switch self {
        case .albums: "Albums"
        case .artists: "Artists"
        case .songs: "Songs"
        case .playlists: "Playlists"
        }
    }

    var systemImage: String {
        switch self {
        case .albums: "square.stack.fill"
        case .artists: "music.microphone"
        case .songs: "music.note"
        case .playlists: "music.note.list"
        }
    }

    var styles: [HomeStyle] {
        switch self {
        case .albums: [.carousel, .coverFlow, .grid, .mosaic, .list, .vinyl, .hero]
        case .artists: [.carousel, .grid, .list]
        case .songs: [.list, .carousel, .coverFlow, .grid]
        case .playlists: [.carousel, .grid, .list, .coverFlow]
        }
    }
}
