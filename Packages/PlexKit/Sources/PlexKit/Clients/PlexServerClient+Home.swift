import Foundation

/// One play in the server's listening history.
public struct PlexPlay: Decodable, Sendable, Hashable {
    public let ratingKey: String?
    public let parentRatingKey: String?
    public let grandparentRatingKey: String?
    /// `/library/metadata/123`: history gives these rather than the rating keys.
    public let parentKey: String?
    public let grandparentKey: String?
    public let type: String?
    /// Seconds since 1970.
    public let viewedAt: Int?

    /// The album, for a track.
    public var albumKey: String? { parentRatingKey ?? Self.ratingKey(in: parentKey) }
    /// The artist, for a track.
    public var artistKey: String? { grandparentRatingKey ?? Self.ratingKey(in: grandparentKey) }

    public init(ratingKey: String?, parentRatingKey: String?, grandparentRatingKey: String?,
                parentKey: String? = nil, grandparentKey: String? = nil, type: String?, viewedAt: Int?) {
        self.ratingKey = ratingKey
        self.parentRatingKey = parentRatingKey
        self.grandparentRatingKey = grandparentRatingKey
        self.parentKey = parentKey
        self.grandparentKey = grandparentKey
        self.type = type
        self.viewedAt = viewedAt
    }

    static func ratingKey(in key: String?) -> String? {
        guard let key, key.hasPrefix("/library/metadata/") else { return nil }
        let id = key.dropFirst("/library/metadata/".count)
        return id.isEmpty || id.contains("/") ? nil : String(id)
    }
}

/// A value a library can be filtered by (a genre, a decade), as the server lists them.
public struct PlexFilterValue: Decodable, Sendable, Hashable, Identifiable {
    /// What goes in the filter (a tag id for genres, the year for decades).
    public let key: String
    public let title: String

    public var id: String { key }

    public init(key: String, title: String) {
        self.key = key
        self.title = title
    }

    enum CodingKeys: String, CodingKey { case key, title }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Some servers send the key as a number.
        if let string = try? c.decode(String.self, forKey: .key) {
            key = string
        } else {
            key = String(try c.decode(Int.self, forKey: .key))
        }
        title = try c.decode(String.self, forKey: .title)
    }
}

extension PlexServerClient {
    // MARK: History

    /// The library's plays between two moments, newest first. Each entry is decoded on
    /// its own: history keeps rows for items deleted since, and one of them mustn't
    /// lose the rest.
    public func plays(in section: PlexLibrarySection, since: Date, until: Date? = nil, limit: Int = 1000) async throws -> [PlexPlay] {
        var query = [
            URLQueryItem(name: "sort", value: "viewedAt:desc"),
            URLQueryItem(name: "librarySectionID", value: section.key),
            URLQueryItem(name: "viewedAt>", value: String(Int(since.timeIntervalSince1970))),
            URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
            URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)),
        ]
        if let until {
            query.append(URLQueryItem(name: "viewedAt<", value: String(Int(until.timeIntervalSince1970))))
        }
        let data = try await rawData("/status/sessions/history/all", query: query, accept: "application/json")
        return try Self.decodePlays(data)
    }

    static func decodePlays(_ data: Data) throws -> [PlexPlay] {
        struct Lenient: Decodable {
            let play: PlexPlay?
            init(from decoder: any Decoder) throws { play = try? PlexPlay(from: decoder) }
        }
        struct Container: Decodable {
            let metadata: [Lenient]?
            enum CodingKeys: String, CodingKey { case metadata = "Metadata" }
        }
        struct Response: Decodable {
            let container: Container
            enum CodingKeys: String, CodingKey { case container = "MediaContainer" }
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        return response.container.metadata?.compactMap(\.play) ?? []
    }

    // MARK: Filters

    /// The values the albums of a library can be filtered by for `field`
    /// ("genre", "decade"), as the server lists them.
    public func filterValues(_ field: String, in section: PlexLibrarySection) async throws -> [PlexFilterValue] {
        let data = try await rawData("/library/sections/\(section.key)/\(field)", query: [
            URLQueryItem(name: "type", value: String(PlexMetadataKind.album.rawValue)),
        ], accept: "application/json")
        return try Self.decodeFilterValues(data)
    }

    static func decodeFilterValues(_ data: Data) throws -> [PlexFilterValue] {
        struct Container: Decodable {
            let directories: [PlexFilterValue]?
            enum CodingKeys: String, CodingKey { case directories = "Directory" }
        }
        struct Response: Decodable {
            let container: Container
            enum CodingKeys: String, CodingKey { case container = "MediaContainer" }
        }
        return try JSONDecoder().decode(Response.self, from: data).container.directories ?? []
    }

    // MARK: Queries

    /// Items of a kind with any filters (`genre=12`, `decade=1980`, `viewCount>>=0`…).
    public func items(
        _ kind: PlexMetadataKind,
        in section: PlexLibrarySection,
        filters: [URLQueryItem] = [],
        sort: String,
        start: Int = 0,
        limit: Int
    ) async throws -> [PlexMetadata] {
        try await container("/library/sections/\(section.key)/all", query: [
            URLQueryItem(name: "type", value: String(kind.rawValue)),
            URLQueryItem(name: "sort", value: sort),
            URLQueryItem(name: "X-Plex-Container-Start", value: String(start)),
            URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)),
        ] + filters).metadata
    }

    /// How many items of a kind the library has, without fetching them.
    public func count(_ kind: PlexMetadataKind, in section: PlexLibrarySection) async throws -> Int {
        let result = try await container("/library/sections/\(section.key)/all", query: [
            URLQueryItem(name: "type", value: String(kind.rawValue)),
            URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
            URLQueryItem(name: "X-Plex-Container-Size", value: "0"),
        ])
        return result.totalSize ?? result.size
    }
}
