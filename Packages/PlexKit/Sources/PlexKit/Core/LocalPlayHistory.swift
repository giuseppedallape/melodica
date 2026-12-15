import Foundation

/// One song heard to the end (or most of it), as kept on this device.
public struct LocalPlay: Codable, Sendable, Hashable {
    public let track: String
    public let album: String?
    public let artist: String?
    public let at: Date

    public init(track: String, album: String?, artist: String?, at: Date) {
        self.track = track
        self.album = album
        self.artist = artist
        self.at = at
    }

    public init(_ track: PlexMetadata, at: Date = .now) {
        self.init(track: track.ratingKey, album: track.parentRatingKey, artist: track.grandparentRatingKey, at: at)
    }

    var play: PlexPlay {
        PlexPlay(ratingKey: track, parentRatingKey: album, grandparentRatingKey: artist,
                 type: "track", viewedAt: Int(at.timeIntervalSince1970))
    }
}

/// The listening history of servers that keep none we can ask for (Jellyfin, Subsonic):
/// every song heard on this device, or on the Watch through it, one file per server.
/// It gives Home's "This Month's Albums" and "On This Day" what Plex's history gives them.
public actor LocalPlayHistory {
    public static let shared = LocalPlayHistory()

    private let folder: URL
    /// By server, oldest first.
    private var loaded: [String: [LocalPlay]] = [:]

    public init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "History", directoryHint: .isDirectory)
    }

    public func record(_ plays: [LocalPlay], server: String) {
        guard !plays.isEmpty else { return }
        var all = load(server)
        let known = Set(all)
        all += plays.filter { !known.contains($0) }
        all.sort { $0.at < $1.at }
        loaded[server] = all
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = try? encoder.encode(all) { try? data.write(to: file(server), options: .atomic) }
    }

    /// Plays between two moments, newest first, as Plex's history gives them.
    public func plays(server: String, since: Date, until: Date? = nil, limit: Int) -> [PlexPlay] {
        load(server)
            .reversed()
            .lazy
            .filter { $0.at >= since && $0.at < (until ?? .distantFuture) }
            .prefix(limit)
            .map(\.play)
    }

    public func count(server: String) -> Int { load(server).count }

    public func remove(server: String) {
        loaded[server] = []
        try? FileManager.default.removeItem(at: file(server))
    }

    private func load(_ server: String) -> [LocalPlay] {
        if let plays = loaded[server] { return plays }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let plays = (try? Data(contentsOf: file(server))).flatMap { try? decoder.decode([LocalPlay].self, from: $0) } ?? []
        loaded[server] = plays
        return plays
    }

    private func file(_ server: String) -> URL {
        let name = String(server.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "_" }.prefix(120))
        return folder.appending(path: name + ".json")
    }
}

/// Decides when a song counts as played: half of it or four minutes, whichever comes
/// first (Last.fm's rule, and Subsonic's scrobbles), once per time it's played.
public struct PlayCounter: Sendable {
    private var trackID: String?
    private var counted = false

    public init() {}

    /// True the first time `position` reaches enough of `track`.
    public mutating func heard(_ track: PlexMetadata, at position: TimeInterval) -> Bool {
        if track.ratingKey != trackID {
            trackID = track.ratingKey
            counted = false
        } else if counted, position < 3 {
            counted = false // Played again from the start (repeat one).
        }
        guard !counted else { return false }
        let duration = TimeInterval(track.duration ?? 0) / 1000
        guard position >= (duration > 0 ? min(duration / 2, 240) : 30) else { return false }
        counted = true
        return true
    }
}
