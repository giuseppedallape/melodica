import Foundation
import PlexKit
import UIKit

/// Where the Watch plays music.
enum PlaybackTarget: String, CaseIterable, Identifiable {
    /// The iPhone plays; the Watch is its remote.
    case iPhone
    /// The Watch plays, to Bluetooth headphones.
    case watch

    var id: Self { self }
}

/// What the Watch's screens drive: the iPhone's player while the iPhone is in reach and
/// chosen (Settings or Now Playing), the Watch's own otherwise. Downloads always play on
/// the Watch: they're there for when the iPhone isn't.
@Observable
final class PlayerController {
    let local: WatchPlayer

    /// The user's choice, kept between launches.
    var target: PlaybackTarget {
        didSet {
            UserDefaults.standard.set(target.rawValue, forKey: Self.targetKey)
            guard oldValue != target else { return }
            handOff(from: oldValue)
        }
    }

    private(set) var isPhoneReachable = false
    /// The iPhone's player, as it last said.
    private(set) var remote: RemotePlaybackState?
    /// A command is on its way to the iPhone.
    private(set) var isSending = false
    /// The last command the iPhone couldn't carry out, for a moment on screen.
    private(set) var failure: String?

    /// The server the Watch has open (set by WatchModel).
    @ObservationIgnored var server: () -> (any MusicServer)? = { nil }
    @ObservationIgnored private let bridge: WatchBridge
    @ObservationIgnored private var sharedArtworkPath: String?
    private static let targetKey = "playback.target"

    init(local: WatchPlayer, bridge: WatchBridge) {
        self.local = local
        self.bridge = bridge
        target = UserDefaults.standard.string(forKey: Self.targetKey).flatMap(PlaybackTarget.init) ?? .iPhone
        bridge.onReachability = { [weak self] reachable in self?.reachabilityChanged(reachable) }
        bridge.onRemoteState = { [weak self] state in self?.receive(state) }
        local.sharesNowPlaying = { [weak self] in !(self?.isOnPhone ?? false) }
    }

    private func serverID() -> String? { server()?.id }

    // MARK: What the screens show

    /// The iPhone is the one playing for the screens: chosen, in reach, and the Watch's
    /// own player has no queue (a download, or music the iPhone couldn't take), even paused.
    var isOnPhone: Bool {
        target == .iPhone && isPhoneReachable && local.current == nil
    }

    var current: PlexMetadata? { isOnPhone ? remote?.current : local.current }
    var isPlaying: Bool { isOnPhone ? remote?.isPlaying ?? false : local.isPlaying }
    var queue: [PlexMetadata] { isOnPhone ? remote?.queue ?? [] : local.queue }
    /// Index of the current song in `queue`.
    var index: Int? {
        guard isOnPhone else { return local.index }
        guard let remote, let index = remote.index else { return nil }
        return index - remote.queueOffset
    }

    func position() -> TimeInterval {
        isOnPhone ? remote?.position() ?? 0 : local.position()
    }

    // MARK: Commands

    /// `source` lets the iPhone load the list in one go; `localOnly` keeps it on the Watch
    /// (downloads).
    func play(_ tracks: [PlexMetadata], startingAt start: Int = 0, shuffled: Bool = false,
              source: RemoteQueueSource = .songs, localOnly: Bool = false) {
        guard !tracks.isEmpty else { return }
        guard !localOnly, target == .iPhone, isPhoneReachable else {
            local.play(tracks, startingAt: start, shuffled: shuffled)
            return
        }
        local.stop()
        let keys = tracks.map(\.ratingKey)
        send(.play(keys: keys, source: source, start: start, shuffled: shuffled, position: 0)) { [weak self] in
            // The iPhone couldn't: play here rather than nothing.
            self?.local.play(tracks, startingAt: start, shuffled: shuffled)
        }
    }

    func togglePlayPause() {
        guard isOnPhone else { return local.togglePlayPause() }
        remote?.isPlaying.toggle()
        send(.togglePlayPause)
    }

    func next() {
        isOnPhone ? send(.next) : local.next()
    }

    func previous() {
        isOnPhone ? send(.previous) : local.previous()
    }

    /// A song of `queue`, by its index there.
    func jump(to index: Int) {
        guard isOnPhone else { return local.jump(to: index) }
        send(.jump(index: index + (remote?.queueOffset ?? 0)))
    }

    func shuffleUpNext() {
        isOnPhone ? send(.shuffleUpNext) : local.shuffleUpNext()
    }

    /// Asks the iPhone where it is (on launch, back in reach).
    func refresh() {
        guard isPhoneReachable else { return }
        Task { await perform(.state, quietly: true) }
    }

    // MARK: Talking to the iPhone

    private func send(_ action: RemoteCommand.Action, onFailure: (@MainActor () -> Void)? = nil) {
        Task {
            if await !perform(action) { onFailure?() }
        }
    }

    /// Whether the iPhone did it.
    @discardableResult
    private func perform(_ action: RemoteCommand.Action, quietly: Bool = false) async -> Bool {
        let command = RemoteCommand(action, serverID: serverID())
        isSending = true
        defer { isSending = false }
        do {
            receive(try await bridge.send(command))
            failure = nil
            return true
        } catch {
            guard !quietly else { return false }
            failure = Self.message(for: error)
            Task {
                try? await Task.sleep(for: .seconds(4))
                failure = nil
            }
            return false
        }
    }

    private static func message(for error: any Error) -> String {
        switch error as? RemoteFailure {
        case .otherServer: String(localized: "Your iPhone has another server open.")
        case .noLibrary: String(localized: "Melodica on your iPhone isn't connected.")
        case .notFound: String(localized: "Your iPhone couldn't find these songs.")
        case nil: String(localized: "Your iPhone isn't answering.")
        }
    }

    private func receive(_ state: RemotePlaybackState) {
        guard state.serverID == nil || state.serverID == serverID() else { return }
        remote = state
        shareWithComplications()
    }

    private func reachabilityChanged(_ reachable: Bool) {
        guard reachable != isPhoneReachable else { return }
        isPhoneReachable = reachable
        if reachable { refresh() } else { remote = nil }
    }

    /// Switching device takes the music along: the queue and the position.
    private func handOff(from old: PlaybackTarget) {
        switch (old, target) {
        case (.watch, .iPhone):
            guard isPhoneReachable, let index = local.index else { return }
            let tracks = local.queue, position = local.position(), wasPlaying = local.isPlaying
            local.stop()
            Task {
                let action = RemoteCommand.Action.play(keys: tracks.map(\.ratingKey), source: .songs, start: index,
                                                       shuffled: false, position: position)
                if await perform(action) {
                    // A paused song arrives paused.
                    if !wasPlaying { await perform(.pause) }
                } else if wasPlaying {
                    // Back on the Watch if the iPhone can't.
                    local.play(tracks, startingAt: index, position: position)
                }
            }
        case (.iPhone, .watch):
            guard let remote, let current = remote.current, let index = remote.index else { return }
            let tracks = remote.queue, start = index - remote.queueOffset
            let position = remote.position(), wasPlaying = remote.isPlaying
            send(.pause)
            guard wasPlaying, tracks.indices.contains(start), tracks[start] == current else { return }
            local.play(tracks, startingAt: start, position: position)
        default:
            break
        }
    }

    /// The complications follow the iPhone while it plays for the Watch.
    private func shareWithComplications() {
        guard isOnPhone else { return }
        let track = remote?.current
        ComplicationSync.share(track, isPlaying: remote?.isPlaying ?? false, position: remote?.position() ?? 0, onPhone: true)
        guard let track, let path = track.artworkPath, path != sharedArtworkPath else { return }
        sharedArtworkPath = path
        let server = server()
        Task {
            let pixels = ArtworkCache.pixels(for: 60)
            guard let image = await ArtworkCache.shared.image(for: path, pixels: pixels, server: server) else { return }
            ComplicationSync.shareArtwork(image, path: path, for: track)
        }
    }
}
