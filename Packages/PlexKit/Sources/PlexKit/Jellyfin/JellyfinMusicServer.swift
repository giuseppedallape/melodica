import Foundation

/// A Jellyfin music library as a `MusicServer`.
///
/// Jellyfin keeps plays per track (count and last date), with no history: "most played"
/// is for all time, and albums and artists add up their tracks.
public struct JellyfinMusicServer: MusicServer {
    public let client: JellyfinClient
    public let session: JellyfinClient.Session
    public let serverID: String
    public let name: String
    public let library: JellyfinClient.View
    private let reports = JellyfinPlaybackReports()

    public init(client: JellyfinClient, session: JellyfinClient.Session, serverID: String, serverName: String, library: JellyfinClient.View) {
        self.client = client.signedIn(token: session.token)
        self.session = session
        self.serverID = serverID
        self.name = serverName
        self.library = library
    }

    public var id: String { "jellyfin-\(serverID)" }
    public var libraryName: String { library.name }
    public var libraryID: String { library.id }
    public var capabilities: ServerCapabilities { [.lyrics, .loudness, .transcoding, .popularTracks] }

    // MARK: Queries

    private static let fields = "MediaSources,Genres,Overview,DateCreated,SortName,ChildCount,PremiereDate"

    private enum Kind: String {
        case artist = "MusicArtist", album = "MusicAlbum", track = "Audio", playlist = "Playlist"
    }

    /// `/Users/{id}/Items` with the usual fields; `query` adds or overrides.
    private func items(_ kind: Kind?, _ query: [String: String] = [:], inLibrary: Bool = true) async throws -> JellyfinItems {
        var parameters: [String: String] = ["Fields": Self.fields, "Recursive": "true", "EnableImageTypes": "Primary"]
        if let kind { parameters["IncludeItemTypes"] = kind.rawValue }
        if inLibrary { parameters["ParentId"] = library.id }
        parameters.merge(query) { $1 }
        return try await client.get(JellyfinItems.self, "/Users/\(session.userID)/Items",
                                    query: parameters.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    private func list(_ kind: Kind?, _ query: [String: String] = [:], inLibrary: Bool = true) async throws -> [PlexMetadata] {
        try await items(kind, query, inLibrary: inLibrary).items.map(\.metadata)
    }

    private static func page(_ start: Int, _ limit: Int?) -> [String: String] {
        var page = ["StartIndex": String(start)]
        if let limit { page["Limit"] = String(limit) }
        return page
    }

    // MARK: Browsing

    public func artists(limit: Int?) async throws -> [PlexMetadata] {
        var query = ["ParentId": library.id, "UserId": session.userID, "SortBy": "SortName",
                     "Fields": Self.fields, "EnableImageTypes": "Primary"]
        if let limit { query["Limit"] = String(limit) }
        return try await client.get(JellyfinItems.self, "/Artists/AlbumArtists",
                                    query: query.map { URLQueryItem(name: $0.key, value: $0.value) }).items.map(\.metadata)
    }

    public func albums(start: Int, limit: Int?) async throws -> [PlexMetadata] {
        try await list(.album, ["SortBy": "SortName"].merging(Self.page(start, limit)) { $1 })
    }

    public func albumCount() async throws -> Int {
        try await items(.album, ["Limit": "0", "Fields": ""]).totalRecordCount ?? 0
    }

    public func tracks() async throws -> [PlexMetadata] {
        try await list(.track, ["SortBy": "SortName"])
    }

    public func children(of id: String) async throws -> [PlexMetadata] {
        // An artist's albums, or else an album's tracks. (Asked the other way round,
        // Jellyfin answers an artist's id with all its tracks.)
        let albums = try await list(.album, ["AlbumArtistIds": id, "SortBy": "PremiereDate,ProductionYear,SortName",
                                             "SortOrder": "Descending"])
        if !albums.isEmpty { return albums }
        return try await list(.track, ["ParentId": id, "SortBy": "ParentIndexNumber,IndexNumber,SortName"], inLibrary: false)
    }

    /// Jellyfin lists them all, but doesn't say which are singles or live.
    public func albums(ofArtist id: String) async throws -> [PlexMetadata] {
        try await children(of: id)
    }

    public func allTracks(of artistID: String) async throws -> [PlexMetadata] {
        try await list(.track, ["ArtistIds": artistID, "SortBy": "Album,ParentIndexNumber,IndexNumber"])
    }

    public func item(_ id: String) async throws -> PlexMetadata? {
        try await items([id]).first
    }

    public func items(_ ids: [String]) async throws -> [PlexMetadata] {
        guard !ids.isEmpty else { return [] }
        return try await list(nil, ["Ids": ids.joined(separator: ",")], inLibrary: false)
    }

    public func playlists() async throws -> [PlexMetadata] {
        try await items(.playlist, ["SortBy": "SortName"], inLibrary: false).items
            .filter { $0.mediaType == nil || $0.mediaType == "Audio" }
            .map(\.metadata)
    }

    public func playlistItems(_ id: String) async throws -> [PlexMetadata] {
        try await client.get(JellyfinItems.self, "/Playlists/\(id)/Items", query: [
            URLQueryItem(name: "UserId", value: session.userID),
            URLQueryItem(name: "Fields", value: Self.fields),
        ]).items.map(\.metadata)
    }

    private struct Created: Decodable {
        let id: String
        enum CodingKeys: String, CodingKey { case id = "Id" }
    }

    private struct NewPlaylist: Encodable {
        let Name: String
        let Ids: [String]
        let UserId: String
        let MediaType = "Audio"
    }

    public func createPlaylist(title: String, trackIDs: [String]) async throws -> PlexMetadata? {
        let data = try await client.send("POST", "/Playlists",
                                         body: NewPlaylist(Name: title, Ids: trackIDs, UserId: session.userID))
        let id = try HTTPClient.decoder.decode(Created.self, from: data).id
        return try? await item(id)
    }

    public func addToPlaylist(_ id: String, trackIDs: [String]) async throws {
        guard !trackIDs.isEmpty else { return }
        _ = try await client.send("POST", "/Playlists/\(id)/Items", query: [
            URLQueryItem(name: "Ids", value: trackIDs.joined(separator: ",")),
            URLQueryItem(name: "UserId", value: session.userID),
        ])
    }

    /// The playlist's entries in order, by their own ids (a song can be there twice).
    private func entryIDs(_ id: String) async throws -> [String] {
        struct Entries: Decodable {
            struct Entry: Decodable {
                let entryID: String?
                enum CodingKeys: String, CodingKey { case entryID = "PlaylistItemId" }
            }
            let items: [Entry]
            enum CodingKeys: String, CodingKey { case items = "Items" }
        }
        return try await client.get(Entries.self, "/Playlists/\(id)/Items", query: [
            URLQueryItem(name: "UserId", value: session.userID),
        ]).items.compactMap(\.entryID)
    }

    public func removeFromPlaylist(_ id: String, at positions: IndexSet) async throws {
        let entries = try await entryIDs(id)
        let removed = positions.filter { entries.indices.contains($0) }.map { entries[$0] }
        guard !removed.isEmpty else { return }
        _ = try await client.send("DELETE", "/Playlists/\(id)/Items", query: [
            URLQueryItem(name: "EntryIds", value: removed.joined(separator: ",")),
        ])
    }

    public func movePlaylistItem(_ id: String, from: Int, to: Int) async throws {
        let entries = try await entryIDs(id)
        guard entries.indices.contains(from), from != to else { return }
        _ = try await client.send("POST", "/Playlists/\(id)/Items/\(entries[from])/Move/\(max(0, min(to, entries.count - 1)))")
    }

    private struct Rename: Encodable { let Name: String }

    public func renamePlaylist(_ id: String, title: String) async throws {
        _ = try await client.send("POST", "/Playlists/\(id)", body: Rename(Name: title))
    }

    public func deletePlaylist(_ id: String) async throws {
        _ = try await client.send("DELETE", "/Items/\(id)")
    }

    public func search(_ query: String, limit: Int) async throws -> [PlexHub] {
        async let artists = client.get(JellyfinItems.self, "/Artists", query: [
            URLQueryItem(name: "SearchTerm", value: query), URLQueryItem(name: "ParentId", value: library.id),
            URLQueryItem(name: "UserId", value: session.userID), URLQueryItem(name: "Limit", value: String(limit)),
        ]).items.map(\.metadata)
        async let albums = list(.album, ["SearchTerm": query, "Limit": String(limit)])
        async let tracks = list(.track, ["SearchTerm": query, "Limit": String(limit)])
        async let playlists = list(.playlist, ["SearchTerm": query, "Limit": String(limit)], inLibrary: false)
        let groups: [(String, String, [PlexMetadata])] = [
            ("artist", "Artists", (try? await artists) ?? []),
            // The rest may be missing, but no answer at all isn't "nothing found".
            ("album", "Albums", try await albums),
            ("track", "Songs", (try? await tracks) ?? []),
            ("playlist", "Playlists", (try? await playlists) ?? []),
        ]
        return groups.filter { !$0.2.isEmpty }.map { type, title, items in
            PlexHub(identifier: "jellyfin.\(type)", title: String(localized: String.LocalizationValue(title), bundle: .main),
                    type: type, items: items)
        }
    }

    // MARK: Shelves

    public func albums(_ shelf: AlbumShelf, limit: Int) async throws -> [PlexMetadata] {
        switch shelf {
        case .recentlyPlayed:
            return try await albumsOfTracks(["SortBy": "DatePlayed", "SortOrder": "Descending", "Filters": "IsPlayed"], limit: limit)
        case .rediscover:
            return try await albumsOfTracks(["SortBy": "DatePlayed", "SortOrder": "Ascending", "Filters": "IsPlayed"], limit: limit)
        case .recentlyAdded:
            return try await list(.album, ["SortBy": "DateCreated,SortName", "SortOrder": "Descending", "Limit": String(limit)])
        case .random:
            return try await list(.album, ["SortBy": "Random", "Limit": String(limit)])
        case .neverPlayed:
            return try await list(.album, ["SortBy": "Random", "Filters": "IsUnplayed", "Limit": String(limit)])
        case .filtered(.genre, let value):
            return try await list(.album, ["SortBy": "Random", "GenreIds": value.key, "Limit": String(limit)])
        case .filtered(.decade, let value):
            let start = Int(value.key) ?? 0
            let years = (start..<start + 10).map(String.init).joined(separator: ",")
            return try await list(.album, ["SortBy": "Random", "Years": years, "Limit": String(limit)])
        }
    }

    /// Albums of the tracks a query finds, in the tracks' order, each once.
    private func albumsOfTracks(_ query: [String: String], limit: Int) async throws -> [PlexMetadata] {
        let tracks = try await list(.track, query.merging(["Limit": String(limit * 8), "Fields": ""]) { $1 })
        var seen = Set<String>()
        let keys = tracks.compactMap(\.parentRatingKey).filter { seen.insert($0).inserted }.prefix(limit)
        let albums = Dictionary(try await items(Array(keys)).map { ($0.ratingKey, $0) }) { first, _ in first }
        return keys.compactMap { albums[$0] }
    }

    public func favoriteTracks(limit: Int) async throws -> [PlexMetadata] {
        try await list(.track, ["Filters": "IsFavorite", "SortBy": "DatePlayed,SortName", "SortOrder": "Descending",
                                "Limit": String(limit)])
    }

    public func topArtists(limit: Int) async throws -> [PlexMetadata] {
        try await mostPlayed(.artist, limit: limit)
    }

    public func mostPlayed(_ kind: PlexMetadataKind, limit: Int) async throws -> [PlexMetadata] {
        let query = ["SortBy": "PlayCount,DatePlayed", "SortOrder": "Descending", "Filters": "IsPlayed"]
        if kind == .track { return try await list(.track, query.merging(["Limit": String(limit)]) { $1 }) }
        // Albums and artists: the plays of their tracks, added up.
        let tracks = try await list(.track, query.merging(["Limit": "2000", "Fields": ""]) { $1 })
        var counts: [String: Int] = [:]
        var order: [String] = []
        for track in tracks {
            guard let key = kind == .artist ? track.grandparentRatingKey : track.parentRatingKey else { continue }
            if counts[key] == nil { order.append(key) }
            counts[key, default: 0] += track.viewCount ?? 0
        }
        let top = order.sorted { counts[$0]! > counts[$1]! }.prefix(limit)
        let found = Dictionary(try await items(Array(top)).map { ($0.ratingKey, $0) }) { first, _ in first }
        return top.compactMap { found[$0]?.with(viewCount: counts[$0]) }
    }

    public func popularTracks(of artistID: String, limit: Int) async throws -> [PlexMetadata] {
        try await list(.track, ["ArtistIds": artistID, "SortBy": "PlayCount,DatePlayed", "SortOrder": "Descending",
                                "Filters": "IsPlayed", "Limit": String(limit)])
    }

    private struct Filters: Decodable {
        let years: [Int]?
        let genres: [String]?
        enum CodingKeys: String, CodingKey { case years = "Years", genres = "Genres" }
    }

    /// The years and genres the library's albums have.
    private func albumFilters() async throws -> Filters {
        try await client.get(Filters.self, "/Items/Filters", query: [
            URLQueryItem(name: "ParentId", value: library.id), URLQueryItem(name: "UserId", value: session.userID),
            URLQueryItem(name: "IncludeItemTypes", value: Kind.album.rawValue),
        ])
    }

    public func filterValues(_ filter: AlbumFilter) async throws -> [PlexFilterValue] {
        switch filter {
        case .genre:
            async let all = client.get(JellyfinItems.self, "/MusicGenres", query: [
                URLQueryItem(name: "ParentId", value: library.id), URLQueryItem(name: "UserId", value: session.userID),
                URLQueryItem(name: "SortBy", value: "SortName"),
            ]).items
            // It lists those of songs and artists too: only the albums' have something to show.
            let used = Set(((try? await albumFilters())?.genres ?? []).map { $0.lowercased() })
            return try await all.filter { used.isEmpty || used.contains(($0.name ?? "").lowercased()) }
                .map { PlexFilterValue(key: $0.id, title: $0.name ?? "") }
        case .decade:
            let years = try await albumFilters().years ?? []
            let decades = Set(years.filter { $0 > 0 }.map { $0 / 10 * 10 }).sorted(by: >)
            return decades.map { PlexFilterValue(key: String($0), title: String($0)) }
        }
    }

    public func plays(since: Date, until: Date?, limit: Int) async throws -> [PlexPlay] { [] }

    // MARK: Actions

    public func rate(_ id: String, stars: Double?) async throws {
        // Jellyfin has favourites, not stars: 5 stars is a favourite.
        let path = "/Users/\(session.userID)/FavoriteItems/\(id)"
        _ = try await client.send((stars ?? 0) >= 5 ? "POST" : "DELETE", path)
    }

    public func reportPlayback(_ track: PlexMetadata, state: PlaybackReport, position: TimeInterval) async throws {
        try await reports.report(track, state: state, position: position, client: client)
    }

    // MARK: Media

    public func imageURL(for path: String?, size: Int) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return try? client.url("/Items/\(path)/Images/Primary", query: [
            URLQueryItem(name: "fillWidth", value: String(size)),
            URLQueryItem(name: "fillHeight", value: String(size)),
            URLQueryItem(name: "quality", value: "90"),
        ])
    }

    public func lyrics(for track: PlexMetadata) async throws -> Lyrics? {
        struct Response: Decodable {
            struct Line: Decodable {
                let text: String?
                let start: Int64?
                enum CodingKeys: String, CodingKey { case text = "Text", start = "Start" }
            }
            let lyrics: [Line]
            enum CodingKeys: String, CodingKey { case lyrics = "Lyrics" }
        }
        let response: Response
        do {
            response = try await client.get(Response.self, "/Audio/\(track.ratingKey)/Lyrics")
        } catch PlexError.http(status: 404) {
            return nil
        }
        let timed = response.lyrics.contains { $0.start != nil }
        let lines = response.lyrics.enumerated().map { index, line in
            Lyrics.Line(id: index, time: timed ? line.start.map { TimeInterval($0) / 10_000_000 } : nil,
                        text: (line.text ?? "").trimmingCharacters(in: .whitespaces))
        }
        let lyrics = Lyrics(lines: lines, isTimed: timed, credits: nil)
        return lyrics.isEmpty ? nil : lyrics
    }

    public func loudness(for track: PlexMetadata) async -> TrackLoudness? {
        guard let item = try? await client.get(JellyfinItems.self, "/Users/\(session.userID)/Items", query: [
            URLQueryItem(name: "Ids", value: track.ratingKey),
        ]).items.first, let gain = item.normalizationGain else { return nil }
        // Jellyfin's gain brings the track to -18 LUFS.
        return TrackLoudness(loudness: -18 - gain, gain: 0)
    }

    public func waveform(for track: PlexMetadata, samples: Int) async -> [Double]? { nil }

    /// The original file, as stored.
    private func originalURL(_ track: PlexMetadata) -> URL? {
        client.mediaURL("/Audio/\(track.ratingKey)/stream", query: [URLQueryItem(name: "static", value: "true")])
    }

    /// An MP3 conversion at `bitrate` kbps, from `offset` seconds.
    private func transcodeURL(_ track: PlexMetadata, bitrate: Int, offset: TimeInterval) -> URL? {
        conversionURL(track, to: "mp3", URLQueryItem(name: "audioBitRate", value: String(bitrate * 1000)), offset: offset)
    }

    func conversionURL(_ track: PlexMetadata, to format: String, _ limit: URLQueryItem, offset: TimeInterval) -> URL? {
        client.mediaURL("/Audio/\(track.ratingKey)/stream.\(format)", query: [
            URLQueryItem(name: "audioCodec", value: format),
            limit,
            URLQueryItem(name: "maxAudioChannels", value: "2"),
            URLQueryItem(name: "deviceId", value: client.deviceID),
            // Its own each time: Jellyfin names the converted file after it, and would send
            // the one it has again, from the start, whatever else is asked.
            URLQueryItem(name: "playSessionId", value: UUID().uuidString),
            URLQueryItem(name: "startTimeTicks", value: String(Int64(offset * 10_000_000))),
        ])
    }

    public func downloadURL(for track: PlexMetadata, quality: PlaybackQuality) async -> URL? {
        guard let bitrate = quality.bitrate else { return originalURL(track) }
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
        let server = self
        return {
            try await ProgressiveTrackSource.flacTranscode(session: server.client.http.session, sampleRate: sampleRate) { offset in
                server.conversionURL(track, to: "flac", URLQueryItem(name: "audioSampleRate", value: String(sampleRate)), offset: offset)
            } prepare: { _ in }
        }
    }
    #endif
}

/// Jellyfin wants a start, progress and a stop for each track; the player only says
/// "playing", "paused" or "stopped", so this remembers which track was started.
actor JellyfinPlaybackReports {
    private var current: (id: String, position: TimeInterval)?

    func report(_ track: PlexMetadata, state: PlaybackReport, position: TimeInterval, client: JellyfinClient) async throws {
        struct Body: Encodable {
            let ItemId: String
            let PositionTicks: Int64
            let IsPaused: Bool
            let PlayMethod = "DirectPlay"
            let CanSeek = true
        }
        let body = Body(ItemId: track.ratingKey, PositionTicks: Int64(position * 10_000_000), IsPaused: state == .paused)
        if let current, current.id != track.ratingKey {
            // Another track: the last one ended where it was last seen.
            self.current = nil
            _ = try? await client.send("POST", "/Sessions/Playing/Stopped", body: Body(
                ItemId: current.id, PositionTicks: Int64(current.position * 10_000_000), IsPaused: false))
        }
        switch state {
        case .stopped:
            current = nil
            _ = try await client.send("POST", "/Sessions/Playing/Stopped", body: body)
        case .playing, .paused:
            let isNew = current == nil
            current = (track.ratingKey, position)
            _ = try await client.send("POST", isNew ? "/Sessions/Playing" : "/Sessions/Playing/Progress", body: body)
        }
    }
}
