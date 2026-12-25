import Foundation

/// Lyrics kept on disk once loaded, one small file per song and server: Plex lists some
/// it then won't hand over for hours at a time.
public struct LyricsStore: Sendable {
    private struct Entry: Codable {
        /// Checked when reading: a rebuilt library may give the same key to another song.
        let title: String
        let artist: String?
        let lyrics: Lyrics
    }

    private let root: URL
    private let folder: URL

    public init(serverID: String, root: URL = LyricsStore.defaultRoot) {
        self.root = root
        folder = root.appending(path: Self.fileName(serverID), directoryHint: .isDirectory)
    }

    public static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(path: "Lyrics", directoryHint: .isDirectory)
    }

    @concurrent
    public func read(for track: PlexMetadata) async -> Lyrics? {
        guard let data = try? Data(contentsOf: file(for: track)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.title == track.title, entry.artist == track.artistName else { return nil }
        return entry.lyrics
    }

    /// Failing to write only means asking the server again next time.
    @concurrent
    public func write(_ lyrics: Lyrics, for track: PlexMetadata) async {
        let entry = Entry(title: track.title, artist: track.artistName, lyrics: lyrics)
        save(entry, to: file(for: track))
    }

    /// Translations made on the device, by original text: a corrected line simply isn't
    /// there. `key` is a song's or, for a biography, any other of the caller's.
    @concurrent
    public func readTranslations(of key: String, into language: String) async -> [String: String] {
        guard let data = try? Data(contentsOf: translationsFile(key, language)) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    @concurrent
    public func writeTranslations(_ translations: [String: String], of key: String, into language: String) async {
        save(translations, to: translationsFile(key, language))
    }

    private func save(_ value: some Encodable, to file: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // They can be loaded again: no need for them in the device's backup.
        var root = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        try? data.write(to: file, options: .atomic)
    }

    /// Forgets every server's lyrics (signing out).
    public static func clear(root: URL = LyricsStore.defaultRoot) {
        try? FileManager.default.removeItem(at: root)
    }

    private func file(for track: PlexMetadata) -> URL {
        folder.appending(path: Self.fileName(track.ratingKey) + ".json")
    }

    /// The names' own dots are encoded, so this never meets a song's file.
    private func translationsFile(_ key: String, _ language: String) -> URL {
        folder.appending(path: Self.fileName(key) + "." + Self.fileName(language) + ".json")
    }

    /// Reversible, so two keys never share a file.
    private static func fileName(_ key: String) -> String {
        key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
    }
}
