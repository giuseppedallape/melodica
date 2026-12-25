import SwiftUI
import PlexKit

/// The connected server and its music library. Injected into the environment once ready.
@Observable
final class Library {
    let server: any MusicServer
    /// Plex only: the address in use (local, remote or relay).
    let connection: PlexConnection?
    /// What Home's components show, shared with their previews in Settings.
    let home: HomeFeed
    /// The Mac sidebar's pinned items.
    let pins: SidebarPins

    @ObservationIgnored var qualityCache: [String: AudioQuality] = [:]
    @ObservationIgnored var lyricsCache: [String: Lyrics] = [:]
    @ObservationIgnored var noLyrics: Set<String> = []
    /// Songs whose lyrics the server has but didn't hand over the last time.
    @ObservationIgnored var undeliveredLyrics: Set<String> = []
    @ObservationIgnored let lyricsStore: LyricsStore
    /// Translations already made (lyrics by track key, biographies by artist key), each by
    /// its original text. `lyricsStore` keeps them on disk.
    @ObservationIgnored var translations: [String: [String: String]] = [:]
    /// Favourites changed in this session (the items we hold keep the old rating).
    private var favoriteOverrides: [String: Bool] = [:]
    /// The server's playlists, kept current as they're made and changed here.
    var playlists: [PlexMetadata] = []
    var playlistsLoaded = false
    /// Grows when a playlist's songs change, so a page showing it loads them again.
    var playlistRevisions: [String: Int] = [:]

    init(server: any MusicServer, connection: PlexConnection? = nil) {
        self.server = server
        self.connection = connection
        self.lyricsStore = LyricsStore(serverID: server.id)
        self.home = HomeFeed(server: server)
        self.pins = SidebarPins(serverID: server.id, libraryID: server.libraryID)
    }

    /// Takes over from the same library at an address that stopped answering.
    func resume(from old: Library) {
        old.home.stop()
        favoriteOverrides = old.favoriteOverrides
        playlists = old.playlists
        playlistsLoaded = old.playlistsLoaded
        playlistRevisions = old.playlistRevisions
    }

    var connectionKind: LocalizedStringKey? {
        guard let connection else { return nil }
        return if connection.relay { "Relay" } else if connection.local { "Local" } else { "Remote" }
    }

    /// Artwork URL sized for `points` on screen. Sizes are bucketed so the URL cache is shared.
    func imageURL(_ path: String?, points: CGFloat) -> URL? {
        let pixels = points * 3
        let bucket = [120, 300, 600, 1200].first { CGFloat($0) >= pixels } ?? 1200
        return server.imageURL(for: path, size: bucket)
    }

    // MARK: Favourites

    /// A favourite is a 5-star rating in Plex, like Plexamp's loved tracks.
    func isFavorite(_ item: PlexMetadata) -> Bool {
        favoriteOverrides[item.ratingKey] ?? ((item.userRating ?? 0) >= 10)
    }

    /// Flips at once; undone if the server refuses.
    func toggleFavorite(_ item: PlexMetadata) {
        let favorite = !isFavorite(item)
        favoriteOverrides[item.ratingKey] = favorite
        Task {
            do {
                try await server.rate(item.ratingKey, stars: favorite ? 5 : nil)
            } catch {
                favoriteOverrides[item.ratingKey] = !favorite
            }
        }
    }
}
