#if os(iOS)
import Intents
import SwiftUI
import PlexKit

/// Hands Siri's requests to the app itself, which may be launched in the background for them.
final class IOSAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        PlayerRotation.orientations
    }

    #if DEBUG
    /// `-SiriTest "kind|name|artist"`: what Siri would get for that request, then plays it.
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if let test = UserDefaults.standard.string(forKey: "SiriTest") {
            let parts = test.components(separatedBy: "|").map { $0.isEmpty ? nil : $0 }
            let kind: PlayRequest.Kind = switch parts.first ?? nil {
            case "song": .song
            case "album": .album
            case "artist": .artist
            case "playlist": .playlist
            default: .any
            }
            let request = PlayRequest(kind: kind, name: parts.count > 1 ? parts[1] : nil, artist: parts.count > 2 ? parts[2] : nil)
            Task {
                // Waits for the library, as a launch by Siri does.
                let answer = await SiriMedia.shared.find(request)
                guard case .found(let found) = answer else { print("SIRITEST", answer); return }
                print("SIRITEST found", found.map { "\($0.id) \($0.title) — \($0.artist ?? "")" })
                if let first = found.first { print("SIRITEST played", await SiriMedia.shared.play(first.id, shuffled: false)) }
            }
        }
        return true
    }
    #endif

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? SiriPlayHandler() : nil
    }
}

/// "Play Off the Wall by Michael Jackson on Orfea": Siri says what was asked, Orfea
/// finds it on the server and plays it, as Settings ▸ Siri prefers.
nonisolated final class SiriPlayHandler: NSObject, INPlayMediaIntentHandling {
    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let request = Self.request(from: intent.mediaSearch)
        switch await SiriMedia.shared.find(request) {
        case .anything:
            return [.success(with: INMediaItem(identifier: SiriMedia.anything, title: nil, type: .music, artwork: nil))]
        case .signedOut:
            return [.unsupported(forReason: .loginRequired)]
        case .found(let found):
            let items = found.map(Self.mediaItem)
            if items.count == 1 { return [.success(with: items[0])] }
            return items.isEmpty ? [.unsupported()] : [.disambiguation(with: items)]
        }
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let id = intent.mediaItems?.first?.identifier ?? SiriMedia.anything
        let played = await SiriMedia.shared.play(id, shuffled: intent.playShuffled ?? false)
        return INPlayMediaIntentResponse(code: played ? .success : .failure, userActivity: nil)
    }

    private static func request(from search: INMediaSearch?) -> PlayRequest {
        guard let search else { return PlayRequest() }
        let kind: PlayRequest.Kind = switch search.mediaType {
        case .song: .song
        case .album: .album
        case .artist: .artist
        case .playlist: .playlist
        default: .any
        }
        return PlayRequest(kind: kind, name: search.mediaName ?? search.albumName.flatMap { _ in
            // "Play the album Thriller": some requests carry the name only as the album.
            kind == .album || kind == .any ? search.albumName : nil
        }, artist: search.artistName, album: search.albumName)
    }

    private static func mediaItem(_ found: SiriMedia.Found) -> INMediaItem {
        let type: INMediaItemType = switch found.kind {
        case .album: .album
        case .artist: .artist
        case .playlist: .playlist
        default: .song
        }
        return INMediaItem(
            identifier: found.id, title: found.title, type: type,
            artwork: found.artwork.flatMap { INImage(url: $0) }, artist: found.artist
        )
    }
}

/// Finds and plays what Siri asked for, on the main actor with the rest of the app.
@MainActor
final class SiriMedia {
    static let shared = SiriMedia()
    nonisolated static let anything = "orfea.anything"

    var services: AppServices?
    /// What the last search found, by identifier, so playing it needs no second search.
    private var found: [String: PlexMetadata] = [:]

    nonisolated struct Found: Sendable {
        let id: String
        let kind: PlexMetadataKind
        let title: String
        let artist: String?
        let artwork: URL?
    }

    nonisolated enum Answer: Sendable {
        /// Nothing in particular: "play music on Orfea".
        case anything
        case signedOut
        /// Best first; more than one when Siri should ask which.
        case found([Found])
    }

    func find(_ request: PlayRequest) async -> Answer {
        guard request.name != nil || request.artist != nil else { return .anything }
        guard let services, let library = await services.readyLibrary() else { return .signedOut }
        let server = library.server
        let settings = services.settings

        var items: [PlexMetadata] = []
        for query in [request.name, request.artist].compactMap(\.self) {
            let hubs = (try? await server.search(query, limit: 40)) ?? []
            items += hubs.flatMap(\.metadata)
        }
        if request.kind == .playlist || request.kind == .any, request.name != nil {
            items += (try? await server.playlists()) ?? []
        }

        let options = PlayRequestMatcher.Options(
            preference: settings.siriPreference,
            avoidsAlternateVersions: settings.siriAvoidsAlternateVersions
        )
        let picks = PlayRequestMatcher.choices(for: request, among: items, options: options)
        return .found(picks.compactMap { item in
            guard let kind = item.kind else { return nil }
            let id = "\(item.type):\(item.ratingKey)"
            found[id] = item
            return Found(
                id: id, kind: kind, title: item.title,
                artist: kind == .artist || kind == .playlist ? nil : item.artistName,
                artwork: server.imageURL(for: item.artworkPath, size: 300)
            )
        })
    }

    func play(_ id: String, shuffled: Bool) async -> Bool {
        guard let services, let library = await services.readyLibrary() else { return false }
        let server = library.server
        let player = services.player

        guard id != Self.anything else {
            if player.current != nil {
                if shuffled, !player.isShuffled { player.toggleShuffle() }
                player.resume()
                return true
            }
            await PlaybackBridge.shared.run(.shuffleFavorites)
            return player.current != nil
        }

        guard let item = found[id] else { return false }
        var tracks: [PlexMetadata] = []
        var start = 0
        switch item.kind {
        case .album:
            tracks = (try? await server.children(of: item.ratingKey)) ?? []
        case .track:
            // The song, then the rest of its album, as tapping it on the album would.
            if let album = item.parentRatingKey, let all = try? await server.children(of: album),
               let index = all.firstIndex(where: { $0.ratingKey == item.ratingKey }) {
                tracks = all
                start = index
            } else {
                tracks = [item]
            }
        case .artist:
            let all = (try? await server.allTracks(of: item.ratingKey)) ?? []
            if services.settings.siriArtistPlay == .popular, !shuffled {
                let popular = (try? await server.popularTracks(of: item.ratingKey, limit: 25)) ?? []
                let keys = Set(popular.map(\.ratingKey))
                tracks = popular + all.filter { !keys.contains($0.ratingKey) }.shuffled()
            } else {
                tracks = all.shuffled()
            }
        case .playlist:
            tracks = (try? await server.playlistItems(item.ratingKey)) ?? []
        case nil:
            break
        }
        guard !tracks.isEmpty else { return false }
        await services.play(tracks, startingAt: start, shuffled: shuffled && item.kind != .artist, library: library)
        return true
    }

    /// Artists' and playlists' names, so Siri hears "Banco del Mutuo Soccorso" right.
    func teachNames(from library: Library) async {
        guard INPreferences.siriAuthorizationStatus() == .authorized else { return }
        // Most played first: Siri weighs the first names most.
        let top = (try? await library.server.topArtists(limit: 300)) ?? []
        let artists = top + ((try? await library.server.artists(limit: nil)) ?? [])
        let playlists = (try? await library.server.playlists()) ?? []
        let vocabulary = INVocabulary.shared()
        vocabulary.setVocabularyStrings(NSOrderedSet(array: Array(artists.map(\.title).prefix(5000))), of: .mediaMusicArtistName)
        vocabulary.setVocabularyStrings(NSOrderedSet(array: playlists.map(\.title)), of: .mediaPlaylistTitle)
    }
}
#endif
