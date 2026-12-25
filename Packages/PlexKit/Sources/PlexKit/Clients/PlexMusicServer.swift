import Foundation

/// A Plex music library as a `MusicServer`: the client plus the library section it browses.
public struct PlexMusicServer: MusicServer {
    public let client: PlexServerClient
    public let section: PlexLibrarySection

    public init(client: PlexServerClient, section: PlexLibrarySection) {
        self.client = client
        self.section = section
    }

    public var id: String { client.machineIdentifier }
    public var name: String { client.name }
    public var libraryName: String { section.title }
    public var libraryID: String { section.key }
    public var capabilities: ServerCapabilities {
        [.playHistory, .starRatings, .lyrics, .loudness, .transcoding, .popularTracks]
    }

    // MARK: Browsing

    public func artists(limit: Int?) async throws -> [PlexMetadata] {
        try await client.artists(in: section, limit: limit)
    }

    public func albums(start: Int, limit: Int?) async throws -> [PlexMetadata] {
        try await client.albums(in: section, start: start, limit: limit)
    }

    public func albumCount() async throws -> Int {
        try await client.count(.album, in: section)
    }

    public func tracks() async throws -> [PlexMetadata] {
        try await client.tracks(in: section)
    }

    public func children(of id: String) async throws -> [PlexMetadata] {
        try await client.children(of: id)
    }

    public func albums(ofArtist id: String) async throws -> [PlexMetadata] {
        try await client.albums(ofArtist: id, in: section)
    }

    public func allTracks(of artistID: String) async throws -> [PlexMetadata] {
        try await client.allTracks(of: artistID)
    }

    public func item(_ id: String) async throws -> PlexMetadata? {
        try await client.metadata(id)
    }

    public func items(_ ids: [String]) async throws -> [PlexMetadata] {
        try await client.metadata(ratingKeys: ids)
    }

    public func playlists() async throws -> [PlexMetadata] {
        try await client.playlists()
    }

    public func playlistItems(_ id: String) async throws -> [PlexMetadata] {
        try await client.playlistItems(id)
    }

    public func createPlaylist(title: String, trackIDs: [String]) async throws -> PlexMetadata? {
        try await client.createPlaylist(title: title, trackIDs: trackIDs)
    }

    public func addToPlaylist(_ id: String, trackIDs: [String]) async throws {
        try await client.addToPlaylist(id, trackIDs: trackIDs)
    }

    public func removeFromPlaylist(_ id: String, at positions: IndexSet) async throws {
        try await client.removeFromPlaylist(id, at: positions)
    }

    public func movePlaylistItem(_ id: String, from: Int, to: Int) async throws {
        try await client.movePlaylistItem(id, from: from, to: to)
    }

    public func renamePlaylist(_ id: String, title: String) async throws {
        try await client.renamePlaylist(id, title: title)
    }

    public func deletePlaylist(_ id: String) async throws {
        try await client.deletePlaylist(id)
    }

    public func search(_ query: String, limit: Int) async throws -> [PlexHub] {
        try await client.search(query, in: section, limit: limit)
    }

    // MARK: Shelves

    public func albums(_ shelf: AlbumShelf, limit: Int) async throws -> [PlexMetadata] {
        switch shelf {
        case .recentlyPlayed:
            try await client.recentlyPlayedAlbums(in: section, limit: limit)
        case .recentlyAdded:
            try await client.recentlyAddedAlbums(in: section, limit: limit)
        case .random:
            try await client.albums(in: section, sort: "random", limit: limit)
        case .rediscover:
            try await client.rediscoverAlbums(in: section, limit: limit)
        case .neverPlayed:
            try await client.items(.album, in: section, filters: [
                URLQueryItem(name: "viewCount<<", value: "1"),
            ], sort: "random", limit: limit)
        case .filtered(let filter, let value):
            try await client.items(.album, in: section, filters: [
                URLQueryItem(name: filter.rawValue, value: value.key),
            ], sort: "random", limit: limit)
        }
    }

    public func favoriteTracks(limit: Int) async throws -> [PlexMetadata] {
        try await client.favoriteTracks(in: section, limit: limit)
    }

    public func topArtists(limit: Int) async throws -> [PlexMetadata] {
        try await client.topArtists(in: section, limit: limit)
    }

    public func mostPlayed(_ kind: PlexMetadataKind, limit: Int) async throws -> [PlexMetadata] {
        try await client.items(kind, in: section, filters: [
            URLQueryItem(name: "viewCount>>", value: "0"),
        ], sort: "viewCount:desc", limit: limit)
    }

    public func popularTracks(of artistID: String, limit: Int) async throws -> [PlexMetadata] {
        try await client.popularTracks(of: artistID, in: section, limit: limit)
    }

    public func filterValues(_ filter: AlbumFilter) async throws -> [PlexFilterValue] {
        try await client.filterValues(filter.rawValue, in: section)
    }

    public func plays(since: Date, until: Date?, limit: Int) async throws -> [PlexPlay] {
        try await client.plays(in: section, since: since, until: until, limit: limit)
    }

    // MARK: Actions

    public func rate(_ id: String, stars: Double?) async throws {
        try await client.rate(id, stars: stars)
    }

    public func reportPlayback(_ track: PlexMetadata, state: PlaybackReport, position: TimeInterval) async throws {
        let state: PlexServerClient.PlaybackState = switch state {
        case .playing: .playing
        case .paused: .paused
        case .stopped: .stopped
        }
        try await client.reportTimeline(track: track, state: state, position: position)
    }

    // MARK: Media

    public func imageURL(for path: String?, size: Int) -> URL? {
        client.imageURL(for: path, size: size)
    }

    public func lyrics(for track: PlexMetadata) async throws -> Lyrics? {
        try await client.lyrics(for: track)
    }

    public func loudness(for track: PlexMetadata) async -> TrackLoudness? {
        await client.loudness(for: track)
    }

    public func waveform(for track: PlexMetadata, samples: Int) async -> [Double]? {
        let audioStream: (PlexMetadata?) -> Int? = { $0?.media?.first?.parts.first?.streams.first { $0.streamType == 2 }?.id }
        var streamID = audioStream(track)
        // Lists often leave the streams out: ask for the track itself.
        if streamID == nil { streamID = audioStream(try? await client.metadata(track.ratingKey)) }
        guard let streamID, let levels = try? await client.loudnessLevels(ofStream: streamID, samples: samples),
              !levels.isEmpty else { return nil }
        return levels
    }

    public func downloadURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL? {
        guard let url = client.streamURL(for: track, quality: quality, protocol: .http) else { return nil }
        // A transcode has to be started (its decision made) before the file can be fetched.
        if quality != .original { await client.prepareTranscode(url) }
        return url
    }

    public func streamURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL? {
        // HLS for transcodes: AVPlayer seeks in it, and Plex streams it as it converts.
        guard let url = client.streamURL(for: track, quality: quality) else { return nil }
        if quality != .original { await client.prepareTranscode(url) }
        return url
    }

    #if !os(watchOS)
    public func audioSource(for track: PlexMetadata, quality: PlaybackQuality, localFile: URL?)
        -> @Sendable () async throws -> any AudioTrackSource {
        client.audioSource(for: track, quality: quality, localFile: localFile)
    }

    public func tailoredSource(for track: PlexMetadata, sampleRate: Int) -> (@Sendable () async throws -> any AudioTrackSource)? {
        client.tailoredSource(for: track, sampleRate: sampleRate)
    }
    #endif
}
