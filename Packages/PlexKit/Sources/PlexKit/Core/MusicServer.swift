import Foundation

/// One music library on a server, whatever the server is (Plex today; Jellyfin and
/// Navidrome/Subsonic to come).
///
/// The app asks it questions ("recently played albums", "albums of this genre") instead of
/// building one server's queries. Items come back as `PlexMetadata`, the app's model for
/// artists, albums, tracks and playlists: ids are opaque strings, artwork paths are opaque
/// and turned into URLs by `imageURL(for:size:)`.
public protocol MusicServer: Sendable {
    /// Stable across launches and connections: keys caches, downloads and the saved queue.
    var id: String { get }
    /// Shown in Settings.
    var name: String { get }
    /// The music library's name, shown in Settings.
    var libraryName: String { get }
    /// Stable id of the music library on the server, for cache file names.
    var libraryID: String { get }
    var capabilities: ServerCapabilities { get }

    // MARK: Browsing

    func artists(limit: Int?) async throws -> [PlexMetadata]
    /// By title.
    func albums(start: Int, limit: Int?) async throws -> [PlexMetadata]
    func albumCount() async throws -> Int
    /// By title.
    func tracks() async throws -> [PlexMetadata]
    /// An artist's albums, an album's tracks.
    func children(of id: String) async throws -> [PlexMetadata]
    /// Everything an artist released, singles and live records too, with `releaseKind`
    /// told when the server knows it.
    func albums(ofArtist id: String) async throws -> [PlexMetadata]
    /// Every track of an artist.
    func allTracks(of artistID: String) async throws -> [PlexMetadata]
    /// One item with all its details (media, streams, genres…).
    func item(_ id: String) async throws -> PlexMetadata?
    /// Several items; the order isn't kept.
    func items(_ ids: [String]) async throws -> [PlexMetadata]
    func playlists() async throws -> [PlexMetadata]
    func playlistItems(_ id: String) async throws -> [PlexMetadata]
    /// Results grouped by type (artists, albums, tracks…).
    func search(_ query: String, limit: Int) async throws -> [PlexHub]

    // MARK: Shelves

    func albums(_ shelf: AlbumShelf, limit: Int) async throws -> [PlexMetadata]
    func favoriteTracks(limit: Int) async throws -> [PlexMetadata]
    /// Most played artists first, only those played.
    func topArtists(limit: Int) async throws -> [PlexMetadata]
    /// Most played of a kind over all time, with `viewCount` filled.
    func mostPlayed(_ kind: PlexMetadataKind, limit: Int) async throws -> [PlexMetadata]
    /// An artist's best known tracks; empty when the server doesn't know.
    func popularTracks(of artistID: String, limit: Int) async throws -> [PlexMetadata]
    /// Values to pick a shelf from: genres or decades.
    func filterValues(_ filter: AlbumFilter) async throws -> [PlexFilterValue]
    /// Plays newest first. Only with `capabilities.playHistory`.
    func plays(since: Date, until: Date?, limit: Int) async throws -> [PlexPlay]

    // MARK: Playlists

    /// A new playlist holding these tracks, maybe none; returned as the server lists it.
    func createPlaylist(title: String, trackIDs: [String]) async throws -> PlexMetadata?
    /// Adds tracks at the end.
    func addToPlaylist(_ id: String, trackIDs: [String]) async throws
    /// Removes the entries at these positions, as `playlistItems` lists them.
    func removeFromPlaylist(_ id: String, at positions: IndexSet) async throws
    /// Moves the entry at `from` so it ends up at `to`, positions as `playlistItems` lists them.
    func movePlaylistItem(_ id: String, from: Int, to: Int) async throws
    func renamePlaylist(_ id: String, title: String) async throws
    func deletePlaylist(_ id: String) async throws

    // MARK: Actions

    /// 0…5 stars; nil clears. A favourite is 5 stars.
    func rate(_ id: String, stars: Double?) async throws
    /// What is playing, so play counts and "recently played" stay current.
    func reportPlayback(_ track: PlexMetadata, state: PlaybackReport, position: TimeInterval) async throws

    // MARK: Media

    func imageURL(for path: String?, size: Int) -> URL?
    /// Lyrics, timed when available; nil when there are none.
    func lyrics(for track: PlexMetadata) async throws -> Lyrics?
    /// The server's loudness analysis, for volume levelling; nil when there is none.
    func loudness(for track: PlexMetadata) async -> TrackLoudness?
    /// Loudness over the song in dB, `samples` points, for the waveform seek bar.
    func waveform(for track: PlexMetadata, samples: Int) async -> [Double]?
    /// A URL to download `track` at `quality` over plain HTTP, ready to fetch.
    func downloadURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL?
    /// A URL `AVPlayer` can stream `track` from at `quality` (the Watch's player), ready to play.
    func streamURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL?
    #if !os(watchOS)
    /// How `AudioEnginePlayer` opens `track`: a downloaded file, the original or a transcode.
    func audioSource(for track: PlexMetadata, quality: PlaybackQuality, localFile: URL?)
        -> @Sendable () async throws -> any AudioTrackSource
    /// How to open `track` converted to a FLAC at `sampleRate`, for an output that can't use
    /// more; `nil` when this kind of server can't. Opening throws when it wouldn't.
    func tailoredSource(for track: PlexMetadata, sampleRate: Int) -> (@Sendable () async throws -> any AudioTrackSource)?
    #endif
}

#if !os(watchOS)
extension MusicServer {
    public func tailoredSource(for track: PlexMetadata, sampleRate: Int) -> (@Sendable () async throws -> any AudioTrackSource)? { nil }
}
#endif

/// Albums for one of Home's shelves.
public enum AlbumShelf: Hashable, Sendable {
    case recentlyPlayed
    case recentlyAdded
    case random
    /// Played before, not for the longest time.
    case rediscover
    case neverPlayed
    /// Random albums with one value of a filter.
    case filtered(AlbumFilter, PlexFilterValue)
}

public enum AlbumFilter: String, Hashable, Sendable {
    case genre, decade
}

public enum PlaybackReport: String, Sendable {
    case playing, paused, stopped
}

/// What a server can do beyond browsing and playing; the app hides the rest.
public struct ServerCapabilities: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Every play with its date: "most played this month", "on this day", statistics.
    public static let playHistory = Self(rawValue: 1 << 0)
    /// 1-5 stars (not just favourites).
    public static let starRatings = Self(rawValue: 1 << 1)
    public static let lyrics = Self(rawValue: 1 << 2)
    /// Loudness analysis: volume levelling and the waveform seek bar.
    public static let loudness = Self(rawValue: 1 << 3)
    /// Converts to a lower bitrate on the fly.
    public static let transcoding = Self(rawValue: 1 << 4)
    public static let popularTracks = Self(rawValue: 1 << 5)
}
