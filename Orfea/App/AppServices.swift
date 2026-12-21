import SwiftUI
import PlexKit

/// Carries out what widgets, Control Center and Shortcuts ask for. The app may have
/// been launched in the background just for it, with no window yet: then it connects
/// and brings back the queue first, as opening the app would.
@MainActor
final class AppServices {
    let app: AppModel
    let player: PlayerModel
    let settings: AppSettings
    private let downloads: DownloadManager
    private let network: NetworkMonitor

    /// Plays `tracks` once the library is connected and the player wired to it, as
    /// widgets' commands do; for Siri.
    func play(_ tracks: [PlexMetadata], startingAt index: Int = 0, shuffled: Bool, library: Library) async {
        await PlaybackWiring.wire(player: player, library: library, downloads: downloads, settings: settings, network: network)
        player.play(tracks, startingAt: index, shuffled: shuffled)
        WidgetSync.shared.playerChanged(player, library: library)
    }

    init(app: AppModel, player: PlayerModel, settings: AppSettings, downloads: DownloadManager, network: NetworkMonitor) {
        self.app = app
        self.player = player
        self.settings = settings
        self.downloads = downloads
        self.network = network
    }

    func handle(_ command: PlaybackCommand) async {
        await perform(command)
        // Before returning: the widget that asked redraws right after.
        if let library = app.library {
            WidgetSync.shared.playerChanged(player, library: library)
        }
    }

    private func perform(_ command: PlaybackCommand) async {
        // Simple transport first: nothing to wait for when something is loaded.
        switch command {
        case .toggle where player.current != nil:
            player.togglePlayPause()
            return
        case .setPlaying(let playing) where player.current != nil:
            playing ? player.resume() : player.pause()
            return
        case .next where player.current != nil:
            player.next()
            return
        case .previous where player.current != nil:
            player.previous()
            return
        default:
            break
        }

        guard let library = await readyLibrary() else { return }
        await PlaybackWiring.wire(player: player, library: library, downloads: downloads, settings: settings, network: network)
        switch command {
        case .toggle, .setPlaying(true):
            player.resume()
        case .setPlaying(false):
            player.pause()
        case .next:
            player.next()
        case .previous:
            player.previous()
        case .playAlbum(let key, let shuffled):
            guard let tracks = try? await library.server.children(of: key), !tracks.isEmpty else { return }
            player.play(tracks, shuffled: shuffled)
        case .shuffleFavorites:
            guard let tracks = try? await library.server.favoriteTracks(limit: 300), !tracks.isEmpty else { return }
            player.play(tracks, shuffled: true)
        }
    }

    // MARK: Apple Watch remote

    /// A command from the Watch playing through the iPhone. The app may have been woken
    /// in the background for it, as for a widget.
    func handleWatch(_ command: RemoteCommand) async -> WatchRemoteMessage {
        if case .state = command.action { return .state(watchState()) }
        // Transport on what's loaded needs no library.
        if player.current != nil {
            switch command.action {
            case .togglePlayPause: player.togglePlayPause(); return .state(watchState())
            case .pause: player.pause(); return .state(watchState())
            case .next: player.next(); return .state(watchState())
            case .previous: player.previous(); return .state(watchState())
            case .jump(let index):
                if player.queue.indices.contains(index) { player.jump(to: player.queue[index].id) }
                return .state(watchState())
            case .shuffleUpNext:
                if player.isShuffled { player.toggleShuffle() }
                player.toggleShuffle()
                return .state(watchState())
            default: break
            }
        }
        guard case let .play(keys, source, start, shuffled, position) = command.action else { return .state(watchState()) }
        guard let library = await readyLibrary() else { return .failure(.noLibrary) }
        guard command.serverID == nil || command.serverID == library.server.id else { return .failure(.otherServer) }
        await PlaybackWiring.wire(player: player, library: library, downloads: downloads, settings: settings, network: network)
        guard let tracks = await Self.tracks(keys, from: source, server: library.server), !tracks.isEmpty
        else { return .failure(.notFound) }
        player.play(tracks, startingAt: start, shuffled: shuffled)
        if position > 1 { player.seek(to: position) }
        WidgetSync.shared.playerChanged(player, library: library)
        return .state(watchState())
    }

    /// The Watch's songs, in its order: the whole list in one request when it's an album,
    /// a playlist or an artist, else song by song.
    private static func tracks(_ keys: [String], from source: RemoteQueueSource, server: any MusicServer) async -> [PlexMetadata]? {
        var list: [PlexMetadata]?
        switch source {
        case .album(let id): list = try? await server.children(of: id)
        case .playlist(let id): list = try? await server.playlistItems(id)
        case .artist(let id): list = try? await server.allTracks(of: id)
        case .songs: break
        }
        if let list {
            let byKey = Dictionary(list.map { ($0.ratingKey, $0) }, uniquingKeysWith: { first, _ in first })
            let ordered = keys.compactMap { byKey[$0] }
            if ordered.count == keys.count { return ordered }
        }
        return try? await server.items(keys)
    }

    /// The player as the Watch shows it.
    func watchState() -> RemotePlaybackState {
        let tracks = player.queue.map(\.track)
        let window = RemotePlaybackState.window(of: tracks, around: player.currentIndex)
        return RemotePlaybackState(serverID: app.library?.server.id, queue: window.tracks, queueOffset: window.offset,
                                   index: player.currentIndex, isPlaying: player.isPlaying, position: player.elapsed)
    }

    /// Calls `send` whenever the song, play/pause, the queue or the position jumps.
    func observePlayerForWatch(_ send: @escaping @MainActor (RemotePlaybackState) -> Void) {
        withObservationTracking {
            _ = player.currentID
            _ = player.isPlaying
            _ = player.queue.count
            _ = player.isShuffled
            _ = player.seekCount
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                // Let the change settle (a new song's position starts at zero).
                try? await Task.sleep(for: .milliseconds(300))
                send(self.watchState())
                self.observePlayerForWatch(send)
            }
        }
    }

    /// The library, connecting first if the app has only just been launched.
    func readyLibrary() async -> Library? {
        if let library = app.library { return library }
        if case .launching = app.phase { await app.start() }
        // Another caller may be connecting already: wait a little for it.
        for _ in 0..<40 where app.library == nil {
            if case .connecting = app.phase {} else if case .launching = app.phase {} else { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return app.library
    }
}
