import SwiftUI
import PlexKit

/// Carries out what widgets, Control Center and Shortcuts ask for. The app may have
/// been launched in the background just for it, with no window yet: then it connects
/// and brings back the queue first, as opening the app would.
@MainActor
final class AppServices {
    private let app: AppModel
    private let player: PlayerModel
    private let settings: AppSettings
    private let downloads: DownloadManager
    private let network: NetworkMonitor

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
            guard let tracks = try? await library.server.favoriteTracks(in: library.section, limit: 300), !tracks.isEmpty else { return }
            player.play(tracks, shuffled: true)
        }
    }

    /// The library, connecting first if the app has only just been launched.
    private func readyLibrary() async -> Library? {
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
