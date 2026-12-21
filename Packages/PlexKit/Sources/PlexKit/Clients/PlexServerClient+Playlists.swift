import Foundation

/// Making and changing playlists. Plex names the library's items by a `server://` URI,
/// and each entry of a playlist by its own `playlistItemID`.
extension PlexServerClient {
    private func itemsURI(_ trackIDs: [String]) -> String {
        "server://\(machineIdentifier)/com.plexapp.plugins.library/library/metadata/"
            + trackIDs.joined(separator: ",")
    }

    @discardableResult
    private func send(_ method: String, _ path: String, query: [URLQueryItem] = []) async throws -> Data {
        try await http.data(for: HTTPClient.request(try url(path, query: query), method: method,
                                                    headers: client.headers(token: token)))
    }

    public func createPlaylist(title: String, trackIDs: [String]) async throws -> PlexMetadata? {
        var query = [
            URLQueryItem(name: "type", value: "audio"),
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "smart", value: "0"),
        ]
        // Plex makes no playlist from nothing: an empty one starts from the library's URI.
        query.append(URLQueryItem(name: "uri", value: trackIDs.isEmpty
            ? "server://\(machineIdentifier)/com.plexapp.plugins.library"
            : itemsURI(trackIDs)))
        let data = try await send("POST", "/playlists", query: query)
        return try? HTTPClient.decoder.decode(MediaContainerResponse.self, from: data).mediaContainer.metadata.first
    }

    public func addToPlaylist(_ id: String, trackIDs: [String]) async throws {
        guard !trackIDs.isEmpty else { return }
        try await send("PUT", "/playlists/\(id)/items", query: [URLQueryItem(name: "uri", value: itemsURI(trackIDs))])
    }

    /// The playlist's entries in order, by their own ids.
    private func entryIDs(_ id: String) async throws -> [Int] {
        struct Response: Decodable {
            struct Container: Decodable {
                struct Entry: Decodable { let playlistItemID: Int? }
                let Metadata: [Entry]?
            }
            let MediaContainer: Container
        }
        let request = HTTPClient.request(try url("/playlists/\(id)/items"), headers: client.headers(token: token))
        return try await http.decode(Response.self, from: request).MediaContainer.Metadata?.compactMap(\.playlistItemID) ?? []
    }

    public func removeFromPlaylist(_ id: String, at positions: IndexSet) async throws {
        let entries = try await entryIDs(id)
        for position in positions where entries.indices.contains(position) {
            try await send("DELETE", "/playlists/\(id)/items/\(entries[position])")
        }
    }

    public func movePlaylistItem(_ id: String, from: Int, to: Int) async throws {
        var entries = try await entryIDs(id)
        guard entries.indices.contains(from), from != to else { return }
        let moved = entries.remove(at: from)
        let destination = min(max(to, 0), entries.count)
        // Plex places an entry after another; at the top, after none.
        var query: [URLQueryItem] = []
        if destination > 0 { query.append(URLQueryItem(name: "after", value: String(entries[destination - 1]))) }
        try await send("PUT", "/playlists/\(id)/items/\(moved)/move", query: query)
    }

    public func renamePlaylist(_ id: String, title: String) async throws {
        try await send("PUT", "/playlists/\(id)", query: [URLQueryItem(name: "title", value: title)])
    }

    public func deletePlaylist(_ id: String) async throws {
        try await send("DELETE", "/playlists/\(id)")
    }
}
