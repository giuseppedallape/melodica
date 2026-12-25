import Foundation

/// A Subsonic server (Navidrome first of all) as a `MusicServer`.
///
/// Subsonic counts plays per song and album, with no history; ratings are 1–5 stars plus
/// a separate "starred" flag, which Orfea treats as a favourite.
public struct SubsonicMusicServer: MusicServer {
    public let client: SubsonicClient
    public let name: String
    private let scrobbler = SubsonicScrobbler()

    public init(client: SubsonicClient, serverName: String) {
        self.client = client
        self.name = serverName
    }

    public var id: String { "subsonic-\(client.baseURL.host() ?? "")-\(client.credentials.user)" }
    /// Subsonic has no named libraries Orfea picks from: the server's address stands in.
    public var libraryName: String { client.baseURL.host() ?? name }
    public var libraryID: String { "all" }
    public var capabilities: ServerCapabilities { [.starRatings, .lyrics, .loudness, .transcoding, .popularTracks] }

    // MARK: Browsing

    public func artists(limit: Int?) async throws -> [PlexMetadata] {
        let all = try await client.call("getArtists").artists?.index?.flatMap { $0.artist ?? [] } ?? []
        return (limit.map { Array(all.prefix($0)) } ?? all).map(\.metadata)
    }

    private func albumList(_ type: String, size: Int, offset: Int = 0, _ extra: [String: String] = [:]) async throws -> [SubsonicAlbum] {
        try await client.call("getAlbumList2", ["type": type, "size": String(min(size, 500)), "offset": String(offset)]
            .merging(extra) { $1 }).albumList2?.album ?? []
    }

    public func albums(start: Int, limit: Int?) async throws -> [PlexMetadata] {
        guard let limit else {
            // Everything, 500 at a time (the most Subsonic gives in one answer).
            var all: [SubsonicAlbum] = []
            while true {
                let page = try await albumList("alphabeticalByName", size: 500, offset: start + all.count)
                all += page
                if page.count < 500 { break }
            }
            return all.map(\.metadata)
        }
        return try await albumList("alphabeticalByName", size: limit, offset: start).map(\.metadata)
    }

    public func albumCount() async throws -> Int {
        try await client.call("getArtists").artists?.index?
            .flatMap { $0.artist ?? [] }.reduce(0) { $0 + ($1.albumCount ?? 0) } ?? 0
    }

    public func tracks() async throws -> [PlexMetadata] {
        // An empty search finds every song (Navidrome and most servers).
        var songs: [SubsonicSong] = []
        while true {
            let page = try await client.call("search3", ["query": "", "artistCount": "0", "albumCount": "0",
                                                         "songCount": "500", "songOffset": String(songs.count)])
                .searchResult3?.song ?? []
            songs += page
            if page.count < 500 { break }
        }
        return songs.map(\.metadata)
    }

    public func children(of id: String) async throws -> [PlexMetadata] {
        // Ids don't say what they are: an album's songs, or else an artist's albums.
        if let album = try? await client.call("getAlbum", ["id": id]).album {
            return (album.song ?? []).map(\.metadata)
        }
        let albums = try await client.call("getArtist", ["id": id]).artist?.album ?? []
        return albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }.map(\.metadata)
    }

    public func albums(ofArtist id: String) async throws -> [PlexMetadata] {
        try await children(of: id)
    }

    public func allTracks(of artistID: String) async throws -> [PlexMetadata] {
        let albums = try await client.call("getArtist", ["id": artistID]).artist?.album ?? []
        return try await songs(ofAlbums: albums.map(\.id)).map(\.metadata)
    }

    /// The songs of several albums, in the albums' order.
    private func songs(ofAlbums ids: [String]) async throws -> [SubsonicSong] {
        try await withThrowingTaskGroup(of: (Int, [SubsonicSong]).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask { (index, try await client.call("getAlbum", ["id": id]).album?.song ?? []) }
            }
            var found: [(Int, [SubsonicSong])] = []
            for try await result in group { found.append(result) }
            return found.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }

    public func item(_ id: String) async throws -> PlexMetadata? {
        await find(id, withBiography: true)
    }

    private func find(_ id: String, withBiography: Bool = false) async -> PlexMetadata? {
        if let song = try? await client.call("getSong", ["id": id]).song { return song.metadata }
        if let album = try? await client.call("getAlbum", ["id": id]).album { return album.metadata }
        if let artist = try? await client.call("getArtist", ["id": id]).artist {
            // Only when it's the one asked for: the server may have to look it up on the internet.
            let info = withBiography ? try? await client.call("getArtistInfo2", ["id": id]).artistInfo2 : nil
            return artist.metadata(biography: info?.biography)
        }
        if let playlist = try? await client.call("getPlaylist", ["id": id]).playlist { return playlist.metadata }
        return nil
    }

    public func items(_ ids: [String]) async throws -> [PlexMetadata] {
        try await withThrowingTaskGroup(of: (Int, PlexMetadata?).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask { (index, await find(id)) }
            }
            var found: [(Int, PlexMetadata?)] = []
            for try await result in group { found.append(result) }
            return found.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
    }

    public func playlists() async throws -> [PlexMetadata] {
        try await client.call("getPlaylists").playlists?.playlist?.map(\.metadata) ?? []
    }

    public func playlistItems(_ id: String) async throws -> [PlexMetadata] {
        try await client.call("getPlaylist", ["id": id]).playlist?.entry?.map(\.metadata) ?? []
    }

    private static func songs(_ name: String, _ ids: [String]) -> [URLQueryItem] {
        ids.map { URLQueryItem(name: name, value: $0) }
    }

    public func createPlaylist(title: String, trackIDs: [String]) async throws -> PlexMetadata? {
        try await client.call("createPlaylist", items: [URLQueryItem(name: "name", value: title)]
            + Self.songs("songId", trackIDs)).playlist?.metadata
    }

    public func addToPlaylist(_ id: String, trackIDs: [String]) async throws {
        guard !trackIDs.isEmpty else { return }
        _ = try await client.call("updatePlaylist", items: [URLQueryItem(name: "playlistId", value: id)]
            + Self.songs("songIdToAdd", trackIDs))
    }

    public func removeFromPlaylist(_ id: String, at positions: IndexSet) async throws {
        guard !positions.isEmpty else { return }
        _ = try await client.call("updatePlaylist", items: [URLQueryItem(name: "playlistId", value: id)]
            + Self.songs("songIndexToRemove", positions.map(String.init)))
    }

    public func movePlaylistItem(_ id: String, from: Int, to: Int) async throws {
        // Subsonic can't move a song: the playlist is written again in its new order.
        var songs = try await playlistItems(id).map(\.ratingKey)
        guard songs.indices.contains(from), from != to else { return }
        songs.insert(songs.remove(at: from), at: max(0, min(to, songs.count)))
        _ = try await client.call("createPlaylist", items: [URLQueryItem(name: "playlistId", value: id)]
            + Self.songs("songId", songs))
    }

    public func renamePlaylist(_ id: String, title: String) async throws {
        _ = try await client.call("updatePlaylist", ["playlistId": id, "name": title])
    }

    public func deletePlaylist(_ id: String) async throws {
        _ = try await client.call("deletePlaylist", ["id": id])
    }

    public func search(_ query: String, limit: Int) async throws -> [PlexHub] {
        let result = try await client.call("search3", ["query": query, "artistCount": String(limit),
                                                       "albumCount": String(limit), "songCount": String(limit)])
            .searchResult3
        let playlists = (try? await self.playlists())?
            .filter { $0.title.localizedStandardContains(query) } ?? []
        let groups: [(String, String, [PlexMetadata])] = [
            ("artist", "Artists", result?.artist?.map(\.metadata) ?? []),
            ("album", "Albums", result?.album?.map(\.metadata) ?? []),
            ("track", "Songs", result?.song?.map(\.metadata) ?? []),
            ("playlist", "Playlists", Array(playlists.prefix(limit))),
        ]
        return groups.filter { !$0.2.isEmpty }.map { type, title, items in
            PlexHub(identifier: "subsonic.\(type)", title: String(localized: String.LocalizationValue(title), bundle: .main),
                    type: type, items: items)
        }
    }

    // MARK: Shelves

    public func albums(_ shelf: AlbumShelf, limit: Int) async throws -> [PlexMetadata] {
        switch shelf {
        case .recentlyPlayed:
            return try await albumList("recent", size: limit).map(\.metadata)
        case .rediscover:
            // The ones played longest ago: the end of the "recent" list.
            let played = try await albumList("recent", size: 500)
            return played.suffix(limit).reversed().map(\.metadata)
        case .recentlyAdded:
            return try await albumList("newest", size: limit).map(\.metadata)
        case .random:
            return try await albumList("random", size: limit).map(\.metadata)
        case .neverPlayed:
            let albums = try await albumList("random", size: max(limit * 4, 100))
            return albums.filter { ($0.playCount ?? 0) == 0 }.prefix(limit).map(\.metadata)
        case .filtered(.genre, let value):
            return try await albumList("byGenre", size: limit, ["genre": value.key]).shuffled().map(\.metadata)
        case .filtered(.decade, let value):
            let start = Int(value.key) ?? 0
            return try await albumList("byYear", size: 500, ["fromYear": String(start), "toYear": String(start + 9)])
                .shuffled().prefix(limit).map(\.metadata)
        }
    }

    public func favoriteTracks(limit: Int) async throws -> [PlexMetadata] {
        let songs = try await client.call("getStarred2").starred2?.song ?? []
        return songs.prefix(limit).map(\.metadata)
    }

    public func topArtists(limit: Int) async throws -> [PlexMetadata] {
        try await mostPlayed(.artist, limit: limit)
    }

    public func mostPlayed(_ kind: PlexMetadataKind, limit: Int) async throws -> [PlexMetadata] {
        switch kind {
        case .album:
            return try await albumList("frequent", size: limit).map(\.metadata)
        case .artist:
            // The plays of each artist's most played albums, added up.
            let albums = try await albumList("frequent", size: 200)
            var counts: [String: Int] = [:]
            var order: [String] = []
            for album in albums {
                guard let artist = album.artistId else { continue }
                if counts[artist] == nil { order.append(artist) }
                counts[artist, default: 0] += album.playCount ?? 0
            }
            let top = order.sorted { counts[$0]! > counts[$1]! }.prefix(limit)
            return try await items(Array(top)).map { $0.with(viewCount: counts[$0.ratingKey]) }
        default:
            // Songs: those of the most played albums, by their own count.
            let albums = try await albumList("frequent", size: max(limit / 2, 10))
            let songs = try await songs(ofAlbums: albums.map(\.id))
            return songs.filter { ($0.playCount ?? 0) > 0 }
                .sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
                .prefix(limit).map(\.metadata)
        }
    }

    public func popularTracks(of artistID: String, limit: Int) async throws -> [PlexMetadata] {
        // The artist's own most played songs (Last.fm's top songs need an API key on the server).
        let tracks = try await allTracks(of: artistID)
        return tracks.filter { ($0.viewCount ?? 0) > 0 }
            .sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
            .prefix(limit).map { $0 }
    }

    public func filterValues(_ filter: AlbumFilter) async throws -> [PlexFilterValue] {
        switch filter {
        case .genre:
            let genres = (try await client.call("getGenres").genres?.genre ?? []).filter { ($0.albumCount ?? 0) > 0 }
            // Genres with a handful of albums make a shelf worth showing; tiny ones only if that's all there is.
            let full = genres.filter { ($0.albumCount ?? 0) >= 4 }
            return (full.isEmpty ? genres : full)
                .sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
                .map { PlexFilterValue(key: $0.value, title: $0.value) }
        case .decade:
            // The oldest and newest album say which decades there are.
            async let oldest = albumList("byYear", size: 1, ["fromYear": "1", "toYear": "9999"])
            async let newest = albumList("byYear", size: 1, ["fromYear": "9999", "toYear": "1"])
            guard let first = try await oldest.first?.year, let last = try await newest.first?.year else { return [] }
            return stride(from: last / 10 * 10, through: first / 10 * 10, by: -10)
                .map { PlexFilterValue(key: String($0), title: String($0)) }
        }
    }

    public func plays(since: Date, until: Date?, limit: Int) async throws -> [PlexPlay] { [] }

    // MARK: Actions

    public func rate(_ id: String, stars: Double?) async throws {
        let stars = Int((stars ?? 0).rounded())
        _ = try await client.call("setRating", ["id": id, "rating": String(stars)])
        // Five stars is also a favourite, as other Subsonic apps show it.
        _ = try await client.call(stars >= 5 ? "star" : "unstar", ["id": id])
    }

    public func reportPlayback(_ track: PlexMetadata, state: PlaybackReport, position: TimeInterval) async throws {
        try await scrobbler.report(track, state: state, position: position, client: client)
    }

    // MARK: Media

    public func imageURL(for path: String?, size: Int) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return client.url("getCoverArt", ["id": path, "size": String(size)])
    }

    public func lyrics(for track: PlexMetadata) async throws -> Lyrics? {
        let structured = try? await client.call("getLyricsBySongId", ["id": track.ratingKey]).lyricsList?.structuredLyrics
        if let best = structured?.first(where: \.synced) ?? structured?.first, let lines = best.line, !lines.isEmpty {
            let parsed = lines.enumerated().map { index, line in
                Lyrics.Line(id: index, time: best.synced ? line.start.map { TimeInterval($0) / 1000 } : nil,
                            text: line.value.trimmingCharacters(in: .whitespaces))
            }
            let lyrics = Lyrics(lines: parsed, isTimed: best.synced, credits: nil)
            return lyrics.isEmpty ? nil : lyrics
        }
        // Older servers: plain text by artist and title.
        guard let text = try? await client.call("getLyrics", ["artist": track.artistName ?? "", "title": track.title]).lyrics?.value,
              !text.isEmpty else { return nil }
        let lyrics = Lyrics.parse(text, timed: false)
        return lyrics.isEmpty ? nil : lyrics
    }

    public func loudness(for track: PlexMetadata) async -> TrackLoudness? {
        try? await client.call("getSong", ["id": track.ratingKey]).song?.loudness
    }

    public func waveform(for track: PlexMetadata, samples: Int) async -> [Double]? { nil }

    private func originalURL(_ track: PlexMetadata) -> URL? {
        client.url("stream", ["id": track.ratingKey, "format": "raw"])
    }

    private func transcodeURL(_ track: PlexMetadata, bitrate: Int, offset: TimeInterval) -> URL? {
        var query = ["id": track.ratingKey, "format": "mp3", "maxBitRate": String(bitrate)]
        if offset > 0 { query["timeOffset"] = String(Int(offset)) }
        return client.url("stream", query)
    }

    public func downloadURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL? {
        guard let bitrate = quality.bitrate else { return client.url("download", ["id": track.ratingKey]) }
        return transcodeURL(track, bitrate: bitrate, offset: 0)
    }

    public func streamURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL? {
        guard let bitrate = quality.bitrate else { return originalURL(track) }
        return transcodeURL(track, bitrate: bitrate, offset: 0)
    }

    #if !os(watchOS)
    public func audioSource(for track: PlexMetadata, quality: PlaybackQuality, localFile: URL?)
        -> @Sendable () async throws -> any AudioTrackSource {
        if let localFile { return AudioSources.file(localFile) }
        let session = client.http.session
        let bitrate = quality.bitrate ?? 320
        let server = self
        let converted: @Sendable () async throws -> any AudioTrackSource = {
            ProgressiveTrackSource.plexTranscode(session: session) { offset in
                server.transcodeURL(track, bitrate: bitrate, offset: offset)
            } prepare: { _ in }
        }
        guard quality.bitrate == nil, let url = originalURL(track) else { return converted }
        return AudioSources.original(track, url: url, session: session,
                                     lossless: { server.tailoredSource(for: track, sampleRate: $0) }, converted: converted)
    }

    public func tailoredSource(for track: PlexMetadata, sampleRate: Int) -> (@Sendable () async throws -> any AudioTrackSource)? {
        let client = client
        return {
            try await ProgressiveTrackSource.flacTranscode(session: client.http.session, sampleRate: sampleRate) { offset in
                try await client.flacStreamURL(for: track.ratingKey, sampleRate: sampleRate, offset: offset)
            } prepare: { _ in }
        }
    }
    #endif
}

/// Subsonic's "now playing" and scrobble: a song counts once half of it (or four minutes)
/// has been heard, as Last.fm counts.
actor SubsonicScrobbler {
    private var current: (id: String, position: TimeInterval, duration: TimeInterval, counted: Bool)?

    func report(_ track: PlexMetadata, state: PlaybackReport, position: TimeInterval, client: SubsonicClient) async throws {
        if let current, current.id != track.ratingKey {
            self.current = nil
            try? await countIfHeard(current, client: client)
        }
        if current == nil, state != .stopped {
            current = (track.ratingKey, position, TimeInterval(track.duration ?? 0) / 1000, false)
            _ = try await client.call("scrobble", ["id": track.ratingKey, "submission": "false"])
        }
        guard var entry = current else { return }
        entry.position = position
        current = entry
        if state == .stopped {
            current = nil
            try await countIfHeard(entry, client: client)
        } else if !entry.counted, Self.heard(entry) {
            current?.counted = true
            _ = try await client.call("scrobble", ["id": entry.id, "submission": "true"])
        }
    }

    private static func heard(_ entry: (id: String, position: TimeInterval, duration: TimeInterval, counted: Bool)) -> Bool {
        let needed = entry.duration > 0 ? min(entry.duration / 2, 240) : 30
        return entry.position >= needed
    }

    private func countIfHeard(_ entry: (id: String, position: TimeInterval, duration: TimeInterval, counted: Bool),
                              client: SubsonicClient) async throws {
        guard !entry.counted, Self.heard(entry) else { return }
        _ = try await client.call("scrobble", ["id": entry.id, "submission": "true"])
    }
}
