import SwiftUI

/// Everything about how Orfea looks that the user can change, Plexamp style: the
/// player's background, cover, seek bar, visualizer, controls and type, the lyrics,
/// the accent colour and the Home shelves. Saved as one value in `AppSettings`.
///
/// Every field decodes on its own with a fallback, so adding an option later never
/// resets the rest.
nonisolated struct Look: Codable, Equatable {
    var background = PlayerBackground.mesh
    var artwork = ArtworkStyle.rounded
    var seekBar = SeekBarStyle.bar
    var visualizer = VisualizerStyle.off
    var controls = ControlsStyle.classic
    var typeface = Typeface.standard
    var titleAlignment = TitleAlignment.leading
    /// The star beside the title. Not part of a theme: picking one leaves it as it is.
    var showsFavorite = true
    var lyricsSize = LyricsSize.large
    var accent = AccentChoice.system
    var homeComponents = HomeComponent.defaults
    var tabBar = TabBarLayout()
    var tabTint = TabTint.accent
    var tabSymbols = TabSymbols.filled
    var tabLabels = TabLabels.shown
    var tabCollapse = TabCollapse.onScroll
    var library = LibraryLook()
    var sidebar = SidebarLook()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Look()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        background = value(.background, base.background)
        artwork = value(.artwork, base.artwork)
        seekBar = value(.seekBar, base.seekBar)
        visualizer = value(.visualizer, base.visualizer)
        controls = value(.controls, base.controls)
        typeface = value(.typeface, base.typeface)
        titleAlignment = value(.titleAlignment, base.titleAlignment)
        showsFavorite = value(.showsFavorite, base.showsFavorite)
        lyricsSize = value(.lyricsSize, base.lyricsSize)
        accent = value(.accent, base.accent)
        homeComponents = (try? c.decodeIfPresent([HomeComponent].self, forKey: .homeComponents))
            ?? Self.migrated(from: decoder)
            ?? base.homeComponents
        tabBar = value(.tabBar, base.tabBar)
        tabTint = value(.tabTint, base.tabTint)
        tabSymbols = value(.tabSymbols, base.tabSymbols)
        tabLabels = value(.tabLabels, base.tabLabels)
        tabCollapse = value(.tabCollapse, base.tabCollapse)
        library = value(.library, base.library)
        sidebar = value(.sidebar, base.sidebar)
    }

    /// Home before components (shelves in an order, some hidden): a Home left as it
    /// came gets the new one; a customised one keeps its shelves and order.
    private static func migrated(from decoder: any Decoder) -> [HomeComponent]? {
        enum Legacy: String, CodingKey { case home }
        guard let c = try? decoder.container(keyedBy: Legacy.self),
              let layout = try? c.decodeIfPresent(HomeLayout.self, forKey: .home),
              layout != HomeLayout()
        else { return nil }
        let shown = layout.all.map { section -> HomeComponent in
            let hidden = layout.hidden.contains(section)
            switch section {
            case .featured: return HomeComponent(.featured, isHidden: hidden)
            case .recentlyPlayed: return HomeComponent(.recentlyPlayed, isHidden: hidden)
            case .favorites: return HomeComponent(.favorites, style: .list, count: 12, isHidden: hidden)
            case .recentlyAdded: return HomeComponent(.recentlyAdded, isHidden: hidden)
            case .topArtists: return HomeComponent(.topArtists, isHidden: hidden)
            case .rediscover: return HomeComponent(.rediscover, isHidden: hidden)
            }
        }
        let old = Set(shown.map(\.kind))
        return shown + HomeComponent.defaults.filter { !old.contains($0.kind) }.map {
            var new = $0
            new.isHidden = true
            return new
        }
    }

    /// The player's look only (what a theme sets), leaving Home and the accent alone.
    var player: PlayerLook {
        get { PlayerLook(background: background, artwork: artwork, seekBar: seekBar, visualizer: visualizer, controls: controls, typeface: typeface, titleAlignment: titleAlignment) }
        set {
            background = newValue.background
            artwork = newValue.artwork
            seekBar = newValue.seekBar
            visualizer = newValue.visualizer
            controls = newValue.controls
            typeface = newValue.typeface
            titleAlignment = newValue.titleAlignment
        }
    }
}

/// The parts of the look a theme sets in one go.
nonisolated struct PlayerLook: Equatable {
    var background: PlayerBackground
    var artwork: ArtworkStyle
    var seekBar: SeekBarStyle
    var visualizer: VisualizerStyle
    var controls: ControlsStyle
    var typeface: Typeface
    var titleAlignment: TitleAlignment
}

// MARK: Options

/// Something the user picks from a row of tiles: a name and a symbol for each.
nonisolated protocol LookOption: CaseIterable, Hashable, Codable, Identifiable where AllCases: RandomAccessCollection {
    var title: LocalizedStringKey { get }
    var systemImage: String { get }
}

nonisolated extension LookOption where Self: RawRepresentable, RawValue == String {
    var id: String { rawValue }
}

nonisolated enum PlayerBackground: String, LookOption {
    /// The cover's colours drifting in a mesh, as Apple Music.
    case mesh
    /// The cover itself, hugely blurred, slowly breathing: Plexamp's UltraBlur.
    case ultraBlur
    /// Glowing blobs of the cover's colours wandering on black.
    case aurora
    /// The cover's main colour, flat.
    case solid
    /// Pure black, for OLED screens.
    case black

    var title: LocalizedStringKey {
        switch self {
        case .mesh: "Gradient"
        case .ultraBlur: "UltraBlur"
        case .aurora: "Aurora"
        case .solid: "Solid"
        case .black: "Black"
        }
    }

    var systemImage: String {
        switch self {
        case .mesh: "circle.lefthalf.filled.righthalf.striped.horizontal"
        case .ultraBlur: "drop.halffull"
        case .aurora: "sparkles"
        case .solid: "square.fill"
        case .black: "moon.fill"
        }
    }
}

nonisolated enum ArtworkStyle: String, LookOption {
    case rounded, square, circle
    /// A record turning while it plays, the cover as its label.
    case vinyl

    var title: LocalizedStringKey {
        switch self {
        case .rounded: "Rounded"
        case .square: "Square"
        case .circle: "Circle"
        case .vinyl: "Vinyl"
        }
    }

    var systemImage: String {
        switch self {
        case .rounded: "app.fill"
        case .square: "square.fill"
        case .circle: "circle.fill"
        case .vinyl: "record.circle"
        }
    }
}

nonisolated enum SeekBarStyle: String, LookOption {
    /// Apple Music's bar that swells when held.
    case bar
    /// The song's loudness over time, from the server's analysis, as in Plexamp.
    case waveform
    /// A hairline with a dot.
    case line

    var title: LocalizedStringKey {
        switch self {
        case .bar: "Bar"
        case .waveform: "Waveform"
        case .line: "Line"
        }
    }

    var systemImage: String {
        switch self {
        case .bar: "capsule.fill"
        case .waveform: "waveform"
        case .line: "line.diagonal"
        }
    }
}

nonisolated enum VisualizerStyle: String, LookOption {
    case off
    /// Spectrum bars rising from the bottom of the screen.
    case bars
    /// A smooth wave of the spectrum along the bottom.
    case wave
    /// The cover glows with the bass.
    case halo

    var title: LocalizedStringKey {
        switch self {
        case .off: "Off"
        case .bars: "Spectrum"
        case .wave: "Wave"
        case .halo: "Halo"
        }
    }

    var systemImage: String {
        switch self {
        case .off: "speaker.slash"
        case .bars: "chart.bar.fill"
        case .wave: "water.waves"
        case .halo: "sun.max.fill"
        }
    }
}

nonisolated enum ControlsStyle: String, LookOption {
    case classic
    /// Each button in a glass circle.
    case glass
    /// Smaller and lighter.
    case minimal

    var title: LocalizedStringKey {
        switch self {
        case .classic: "Classic"
        case .glass: "Glass"
        case .minimal: "Minimal"
        }
    }

    var systemImage: String {
        switch self {
        case .classic: "playpause.fill"
        case .glass: "play.circle.fill"
        case .minimal: "play"
        }
    }
}

nonisolated enum Typeface: String, LookOption {
    case standard, rounded, serif, mono

    var title: LocalizedStringKey {
        switch self {
        case .standard: "Default"
        case .rounded: "Round"
        case .serif: "Serif"
        case .mono: "Mono"
        }
    }

    var systemImage: String {
        switch self {
        case .standard: "textformat"
        case .rounded: "character.circle"
        case .serif: "character.book.closed"
        case .mono: "chevron.left.forwardslash.chevron.right"
        }
    }

    var design: Font.Design {
        switch self {
        case .standard: .default
        case .rounded: .rounded
        case .serif: .serif
        case .mono: .monospaced
        }
    }
}

nonisolated enum TitleAlignment: String, LookOption {
    case leading, center

    var title: LocalizedStringKey {
        switch self {
        case .leading: "Left"
        case .center: "Centered"
        }
    }

    var systemImage: String {
        switch self {
        case .leading: "text.alignleft"
        case .center: "text.aligncenter"
        }
    }
}

nonisolated enum LyricsSize: String, LookOption {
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
        case .small: "textformat.size.smaller"
        case .medium: "textformat.size"
        case .large: "textformat.size.larger"
        }
    }

    /// Applied to the lyrics' point sizes.
    var scale: CGFloat {
        switch self {
        case .small: 0.72
        case .medium: 0.86
        case .large: 1
        }
    }
}

/// The app's tint: the system's (Orfea's own) or one of a few colours.
nonisolated enum AccentChoice: String, CaseIterable, Codable, Identifiable {
    case system, red, orange, yellow, green, mint, teal, blue, indigo, purple, graphite

    var id: String { rawValue }

    /// `nil`: leave the app's accent colour.
    var color: Color? {
        switch self {
        case .system: nil
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .graphite: .gray
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "Orfea"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .mint: "Mint"
        case .teal: "Teal"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        case .graphite: "Graphite"
        }
    }
}

// MARK: Home

nonisolated enum HomeSection: String, CaseIterable, Codable, Identifiable {
    case featured, recentlyPlayed, favorites, recentlyAdded, topArtists, rediscover

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .featured: "Featured"
        case .recentlyPlayed: "Recently Played"
        case .favorites: "Favorite Songs"
        case .recentlyAdded: "Recently Added"
        case .topArtists: "Your Top Artists"
        case .rediscover: "Rediscover"
        }
    }

    var systemImage: String {
        switch self {
        case .featured: "rectangle.stack.fill"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .favorites: "star.fill"
        case .recentlyAdded: "sparkles"
        case .topArtists: "music.microphone"
        case .rediscover: "arrow.uturn.backward"
        }
    }
}

/// Home's shelves in the user's order, some perhaps hidden. Before components: only
/// read, to carry an old Home over.
nonisolated struct HomeLayout: Codable, Equatable {
    var order: [HomeSection] = HomeSection.allCases
    var hidden: Set<HomeSection> = []

    /// What Home shows, in order. Sections added in a later version appear at the end.
    var visible: [HomeSection] {
        let known = order.filter { HomeSection.allCases.contains($0) }
        let missing = HomeSection.allCases.filter { !known.contains($0) }
        return (known + missing).filter { !hidden.contains($0) }
    }

    /// Every section, in order, hidden ones included (for the editor).
    var all: [HomeSection] {
        order + HomeSection.allCases.filter { !order.contains($0) }
    }
}

// MARK: Tab bar

/// What can sit in the iPhone's tab bar, Search aside (always there, at the end).
nonisolated enum BarTab: String, CaseIterable, Codable, Identifiable {
    case home, library, playlists, artists, albums, songs, downloaded

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .library: "Library"
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .downloaded: "Downloaded"
        }
    }

    /// The outline symbol; the bar fills it when asked to.
    var systemImage: String {
        switch self {
        case .home: "house"
        case .library: "square.stack"
        case .playlists: "music.note.list"
        case .artists: "music.microphone"
        case .albums: "square.stack.3d.up"
        case .songs: "music.note"
        case .downloaded: "arrow.down.circle"
        }
    }
}

/// The tabs in the bar, in order: at least one, at most four, so there's never a More.
nonisolated struct TabBarLayout: Codable, Equatable {
    static let maxTabs = 4

    var tabs: [BarTab] = [.home, .library, .playlists]

    /// What the bar shows, cleaned up: known tabs, once each, within the limit.
    var shown: [BarTab] {
        var seen: Set<BarTab> = []
        let unique = tabs.filter { seen.insert($0).inserted }
        let result = Array(unique.prefix(Self.maxTabs))
        return result.isEmpty ? [.home] : result
    }

    /// The tabs that could still be added.
    var others: [BarTab] { BarTab.allCases.filter { !shown.contains($0) } }
}

nonisolated enum TabTint: String, LookOption {
    /// The app's accent colour.
    case accent
    /// The colour of the cover playing, changing with each song.
    case artwork
    /// Black or white, no colour.
    case neutral

    var title: LocalizedStringKey {
        switch self {
        case .accent: "Accent"
        case .artwork: "Cover"
        case .neutral: "Neutral"
        }
    }

    var systemImage: String {
        switch self {
        case .accent: "paintbrush.fill"
        case .artwork: "photo.fill"
        case .neutral: "circle.lefthalf.filled"
        }
    }
}

nonisolated enum TabSymbols: String, LookOption {
    case filled, outline

    var title: LocalizedStringKey {
        switch self {
        case .filled: "Filled"
        case .outline: "Outline"
        }
    }

    var systemImage: String {
        switch self {
        case .filled: "house.fill"
        case .outline: "house"
        }
    }
}

nonisolated enum TabLabels: String, LookOption {
    case shown, hidden

    var title: LocalizedStringKey {
        switch self {
        case .shown: "Icons and Names"
        case .hidden: "Icons Only"
        }
    }

    var systemImage: String {
        switch self {
        case .shown: "textformat"
        case .hidden: "square.grid.2x2"
        }
    }
}

nonisolated enum TabCollapse: String, LookOption {
    /// Shrinks while scrolling down, as Apple Music.
    case onScroll
    /// Always full size.
    case never

    var title: LocalizedStringKey {
        switch self {
        case .onScroll: "On Scroll"
        case .never: "Never"
        }
    }

    var systemImage: String {
        switch self {
        case .onScroll: "arrow.down.right.and.arrow.up.left"
        case .never: "rectangle.bottomthird.inset.filled"
        }
    }
}

// MARK: Themes

/// Ready-made looks for the player, one tap each.
nonisolated enum LookTheme: String, CaseIterable, Identifiable {
    case appleMusic, plexamp, vinyl, club, night, editorial

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .appleMusic: "Classic"
        case .plexamp: "UltraBlur"
        case .vinyl: "Vinyl"
        case .club: "Club"
        case .night: "Night"
        case .editorial: "Editorial"
        }
    }

    var player: PlayerLook {
        switch self {
        case .appleMusic:
            PlayerLook(background: .mesh, artwork: .rounded, seekBar: .bar, visualizer: .off, controls: .classic, typeface: .standard, titleAlignment: .leading)
        case .plexamp:
            PlayerLook(background: .ultraBlur, artwork: .rounded, seekBar: .waveform, visualizer: .halo, controls: .classic, typeface: .standard, titleAlignment: .center)
        case .vinyl:
            PlayerLook(background: .solid, artwork: .vinyl, seekBar: .line, visualizer: .off, controls: .glass, typeface: .serif, titleAlignment: .center)
        case .club:
            PlayerLook(background: .aurora, artwork: .circle, seekBar: .waveform, visualizer: .bars, controls: .glass, typeface: .rounded, titleAlignment: .center)
        case .night:
            PlayerLook(background: .black, artwork: .square, seekBar: .line, visualizer: .wave, controls: .minimal, typeface: .mono, titleAlignment: .leading)
        case .editorial:
            PlayerLook(background: .solid, artwork: .square, seekBar: .line, visualizer: .off, controls: .minimal, typeface: .serif, titleAlignment: .leading)
        }
    }
}
