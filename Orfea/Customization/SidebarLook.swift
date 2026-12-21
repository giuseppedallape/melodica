import SwiftUI

/// The Mac's sidebar, the user's way: which sections of the library it lists and in
/// what order, how its icons look, how big its rows are.
nonisolated struct SidebarLook: Codable, Equatable {
    /// 2: grey icons, and the lists Home already has left out. Looks saved before take
    /// both once; the user's order and sizes stay.
    private static let current = 2

    private var version = Self.current
    /// Every section, in the user's order (new ones join at the end).
    var order: [SidebarItem] = SidebarItem.allCases
    var hidden: [SidebarItem] = SidebarItem.hiddenByDefault
    var icons = SidebarIcons.monochrome
    var rowSize = SidebarRowStyle.medium
    var showsPlaylistArtwork = true
    /// The pinned items (or the last albums played, until there are any).
    var showsPins = true

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = SidebarLook()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        // Unknown names (a later version's) are dropped, not fatal.
        order = (value(.order, [String]()) as [String]).compactMap(SidebarItem.init(rawValue:))
        if order.isEmpty { order = base.order }
        hidden = (value(.hidden, [String]()) as [String]).compactMap(SidebarItem.init(rawValue:))
        icons = value(.icons, base.icons)
        rowSize = value(.rowSize, base.rowSize)
        showsPlaylistArtwork = value(.showsPlaylistArtwork, base.showsPlaylistArtwork)
        showsPins = value(.showsPins, base.showsPins)
        if value(.version, 1) < Self.current {
            icons = base.icons
            hidden += base.hidden.filter { !hidden.contains($0) }
        }
    }

    /// Every section once, in order: the saved ones first, then any added since.
    var all: [SidebarItem] {
        var seen: Set<SidebarItem> = []
        let known = order.filter { seen.insert($0).inserted }
        return known + SidebarItem.allCases.filter { !seen.contains($0) }
    }

    /// The sections the sidebar lists.
    var shown: [SidebarItem] { all.filter { !hidden.contains($0) } }

    func isShown(_ item: SidebarItem) -> Bool { !hidden.contains(item) }

    mutating func setShown(_ item: SidebarItem, _ shown: Bool) {
        hidden.removeAll { $0 == item }
        if !shown { hidden.append(item) }
    }

    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var items = all
        items.move(fromOffsets: source, toOffset: destination)
        order = items
    }
}

/// A section of the library in the sidebar. Home stays on top, always.
nonisolated enum SidebarItem: String, Codable, CaseIterable, Identifiable {
    case recentlyAdded, recentlyPlayed, artists, albums, songs, favorites, genres
    case mostPlayed, decades, rediscover, neverPlayed, downloaded

    var id: Self { self }

    static let hiddenByDefault: [SidebarItem] = [.recentlyAdded, .recentlyPlayed, .mostPlayed, .decades, .rediscover, .neverPlayed]

    var title: LocalizedStringKey {
        switch self {
        case .recentlyAdded: "Recently Added"
        case .recentlyPlayed: "Recently Played"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .favorites: "Favorite Songs"
        case .genres: "Genres"
        case .mostPlayed: "Most Played"
        case .decades: "Decades"
        case .rediscover: "Rediscover"
        case .neverPlayed: "Never Played"
        case .downloaded: "Downloaded"
        }
    }

    var systemImage: String {
        switch self {
        case .recentlyAdded: "clock"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .artists: "music.microphone"
        case .albums: "square.stack"
        case .songs: "music.note"
        case .favorites: "star"
        case .genres: "guitars"
        case .mostPlayed: "chart.bar"
        case .decades: "calendar"
        case .rediscover: "arrow.uturn.backward.circle"
        case .neverPlayed: "sparkles"
        case .downloaded: "arrow.down.circle"
        }
    }

    /// For the Colorful and Tiles styles: each its own, as in System Settings.
    var color: Color {
        switch self {
        case .recentlyAdded: .orange
        case .recentlyPlayed: .teal
        case .artists: .pink
        case .albums: .red
        case .songs: .blue
        case .favorites: .yellow
        case .genres: .purple
        case .mostPlayed: .green
        case .decades: .brown
        case .rediscover: .mint
        case .neverPlayed: .indigo
        case .downloaded: .cyan
        }
    }
}

nonisolated enum SidebarIcons: String, LookOption {
    /// Grey: only the selected row stands out, in the accent colour.
    case monochrome
    /// In the app's accent colour, as Music.
    case accent
    /// Each section its own colour.
    case colorful
    /// White symbols on coloured squares, as System Settings.
    case tiles

    var title: LocalizedStringKey {
        switch self {
        case .accent: "Accent"
        case .monochrome: "Monochrome"
        case .colorful: "Colorful"
        case .tiles: "Tiles"
        }
    }

    var systemImage: String {
        switch self {
        case .accent: "paintbrush.fill"
        case .monochrome: "circle.lefthalf.filled"
        case .colorful: "paintpalette.fill"
        case .tiles: "app.fill"
        }
    }
}

nonisolated enum SidebarRowStyle: String, LookOption {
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
        case .small: "line.3.horizontal"
        case .medium: "list.bullet"
        case .large: "rectangle.grid.1x2"
        }
    }
}
