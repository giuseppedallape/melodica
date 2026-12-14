import Foundation

/// What the widgets show, written by the app into the shared App Group container and
/// read by the widget extension. The widgets never talk to the server: everything they
/// need, covers included, is here, so they work offline and draw instantly.
nonisolated struct WidgetSnapshot: Codable, Sendable {
    var nowPlaying: WidgetTrack?
    var albumOfTheDay: WidgetAlbum?
    var recent: [WidgetAlbum] = []
    /// Most played this month, most first.
    var top: [WidgetAlbum] = []
    var favoritesCount: Int?
    /// Servers without a play history (Jellyfin, Subsonic) count every play, not the month's.
    var topIsAllTime: Bool?
    /// The server it all comes from: a switch of server starts a new snapshot.
    var serverID: String?
    var updated = Date.distantPast

    static let empty = WidgetSnapshot()
}

nonisolated struct WidgetAlbum: Codable, Hashable, Sendable, Identifiable {
    let key: String
    let title: String
    let artist: String?
    let year: Int?
    var plays: Int?
    var colors: WidgetColors?

    var id: String { key }
}

nonisolated struct WidgetTrack: Codable, Hashable, Sendable {
    let key: String
    let title: String
    let artist: String?
    let album: String?
    let albumKey: String?
    let artistKey: String?
    let duration: TimeInterval
    /// Where playback was at `at`; with `isPlaying`, the widgets work out the rest.
    let elapsed: TimeInterval
    let at: Date
    let isPlaying: Bool
    var colors: WidgetColors?

    /// When the song started, as if it had played without a pause: for live progress.
    var startDate: Date { at.addingTimeInterval(-elapsed) }
    var endDate: Date { startDate.addingTimeInterval(max(duration, 1)) }
    var progress: Double { duration > 0 ? min(max(elapsed / duration, 0), 1) : 0 }
}

/// A cover's colours, for widget backgrounds that match it.
nonisolated struct WidgetColors: Codable, Hashable, Sendable {
    /// sRGB, 0…1.
    let background: [Double]
    let corners: [[Double]]
    let isLight: Bool
}

/// The App Group container: the snapshot and small covers.
nonisolated enum WidgetStore {
    static let group = "group.dev.melodica.Melodica"

    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    private static var snapshotFile: URL? { container?.appending(path: "Widgets.json") }

    static var coversFolder: URL? {
        guard let folder = container?.appending(path: "Covers", directoryHint: .isDirectory) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func read() -> WidgetSnapshot {
        guard let file = snapshotFile, let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        else { return .empty }
        return snapshot
    }

    static func write(_ snapshot: WidgetSnapshot) {
        guard let file = snapshotFile, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// An album's cover, by its id (Plex's digits, Jellyfin's hex, Navidrome's letters…):
    /// anything outside letters, digits and dashes becomes "_" in the file name.
    static func cover(for albumKey: String?) -> URL? {
        guard let albumKey, !albumKey.isEmpty, albumKey.count <= 120 else { return nil }
        let name = String(albumKey.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "_" })
        return coversFolder?.appending(path: name + ".jpg")
    }
}

/// The widgets, by kind (what the app asks WidgetKit to reload).
nonisolated enum WidgetKinds {
    static let nowPlaying = "NowPlaying"
    static let albumOfTheDay = "AlbumOfTheDay"
    static let recent = "RecentlyPlayed"
    static let top = "TopAlbums"
    static let favorites = "Favorites"
    static let playPauseControl = "PlayPauseControl"
}

/// `melodica://` links from widgets into the app.
nonisolated enum DeepLink: Equatable {
    case album(String)
    case artist(String)
    case nowPlaying

    var url: URL {
        switch self {
        case .album(let key): URL(string: "melodica://album/\(key)")!
        case .artist(let key): URL(string: "melodica://artist/\(key)")!
        case .nowPlaying: URL(string: "melodica://nowplaying")!
        }
    }

    init?(_ url: URL) {
        guard url.scheme == "melodica" else { return nil }
        let key = url.pathComponents.dropFirst().first ?? ""
        switch url.host() {
        case "album" where !key.isEmpty: self = .album(key)
        case "artist" where !key.isEmpty: self = .artist(key)
        case "nowplaying": self = .nowPlaying
        default: return nil
        }
    }
}
