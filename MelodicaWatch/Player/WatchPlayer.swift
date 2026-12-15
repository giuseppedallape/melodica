import AVFoundation
import MediaPlayer
import PlexKit
import UIKit
import WidgetKit

/// Playback on the Watch, to Bluetooth headphones.
///
/// watchOS only plays long-form audio through Bluetooth: the audio session is activated
/// with the `.longFormAudio` policy, and the system asks for headphones if none are
/// connected. Like on iPhone, only the current and next tracks are loaded in the player.
@Observable
final class WatchPlayer {
    private(set) var queue: [PlexMetadata] = []
    private(set) var index: Int?
    private(set) var isPlaying = false

    var current: PlexMetadata? {
        guard let index, queue.indices.contains(index) else { return nil }
        return queue[index]
    }

    @ObservationIgnored var server: (any MusicServer)?
    /// The downloaded file, or a stream at the Watch's streaming quality.
    @ObservationIgnored var urlResolver: ((PlexMetadata) async -> URL?)?
    /// A song was heard (half of it, or four minutes).
    @ObservationIgnored var onPlayed: ((PlexMetadata) -> Void)?
    @ObservationIgnored private var playCounter = PlayCounter()
    @ObservationIgnored private var timeObserver: Any?

    @ObservationIgnored private let player = AVQueuePlayer()
    /// Bumped whenever the queue or position is reset, so slow item preparation
    /// (transcode decision) can't land in a newer queue.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var itemIndices: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var artwork: (path: String, value: MPMediaItemArtwork)?

    init() {
        player.actionAtItemEnd = .advance
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let finished = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { self?.itemDidFinish(finished) }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 1), queue: .main) {
            [weak self] time in
            MainActor.assumeIsolated { self?.count(at: time.seconds) }
        }
        // The complication's progress starts when the sound does, not when the song is picked.
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard player.timeControlStatus == .playing else { return }
            Task { @MainActor in self?.shareNowPlaying() }
        }
        Self.registerRemoteCommands(for: self)
    }

    private func count(at position: TimeInterval) {
        guard let track = current, position.isFinite, playCounter.heard(track, at: position) else { return }
        onPlayed?(track)
    }

    // MARK: Controls

    func play(_ tracks: [PlexMetadata], startingAt start: Int = 0, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        queue = shuffled ? tracks.shuffled() : tracks
        let first = shuffled ? 0 : min(max(start, 0), tracks.count - 1)
        isPlaying = true
        Task {
            // Asks for headphones when none are connected; nothing plays without a route.
            guard await activateAudioSession() else {
                isPlaying = false
                return
            }
            await load(index: first)
        }
    }

    /// Starts another song of the queue (from the Up Next list).
    func jump(to index: Int) {
        guard queue.indices.contains(index), index != self.index else { return }
        isPlaying = true
        Task {
            guard await activateAudioSession() else {
                isPlaying = false
                return
            }
            await load(index: index)
        }
    }

    /// Shuffles the songs after the current one; the current one keeps playing.
    func shuffleUpNext() {
        guard let index, index + 1 < queue.count else { return }
        queue = Array(queue[...index]) + queue[(index + 1)...].shuffled()
        for item in player.items().dropFirst() {
            itemIndices[ObjectIdentifier(item)] = nil
            player.remove(item)
        }
        bufferNext(after: index)
    }

    /// Where the current song is, in seconds (read on each tick of the progress bar).
    func position() -> TimeInterval {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
            updateNowPlaying()
            shareNowPlaying()
        } else if current != nil {
            isPlaying = true
            Task {
                guard await activateAudioSession() else {
                    isPlaying = false
                    return
                }
                if player.items().isEmpty, let index {
                    await load(index: index)
                } else {
                    player.play()
                }
                updateNowPlaying()
                shareNowPlaying()
            }
        }
    }

    func next() {
        guard let index, index + 1 < queue.count else { return }
        if let buffered = player.items().dropFirst().first, itemIndices[ObjectIdentifier(buffered)] == index + 1 {
            player.advanceToNextItem()
            didMove(to: index + 1)
        } else {
            Task { await load(index: index + 1) }
        }
    }

    func previous() {
        guard let index else { return }
        if player.currentTime().seconds > 3 || index == 0 {
            player.seek(to: .zero) { [weak self] _ in
                MainActor.assumeIsolated { self?.shareNowPlaying() }
            }
            updateNowPlaying()
        } else {
            Task { await load(index: index - 1) }
        }
    }

    func stop() {
        player.pause()
        generation += 1
        player.removeAllItems()
        itemIndices = [:]
        queue = []
        index = nil
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        shareNowPlaying()
    }

    /// The song for the watch face complications (MelodicaWatchWidgets). After a stop the
    /// last song stays, paused, so the face can offer it again.
    private func shareNowPlaying() {
        let previous = WatchWidgetSnapshot.read()
        guard let track = current else {
            guard var snapshot = previous, snapshot.isPlaying else { return }
            snapshot.isPlaying = false
            snapshot.writtenAt = .now
            snapshot.write()
            reloadComplications()
            return
        }
        let sameCover = previous?.albumID == track.parentRatingKey && track.parentRatingKey != nil
        let snapshot = WatchWidgetSnapshot(
            title: track.title, artist: track.artistName, albumTitle: track.parentTitle, albumID: track.parentRatingKey,
            isPlaying: isPlaying, position: position(), duration: track.durationSeconds, writtenAt: .now,
            artworkFile: sameCover ? previous?.artworkFile : nil
        )
        snapshot.write()
        reloadComplications()
    }

    /// The cover, once loaded, for the complications.
    private func shareArtwork(_ image: UIImage, path: String) {
        guard var snapshot = WatchWidgetSnapshot.read(), let track = current, track.artworkPath == path,
              let file = WatchWidgetSnapshot.saveArtwork(image, key: path) else { return }
        snapshot.artworkFile = file
        snapshot.write()
        reloadComplications()
    }

    private func reloadComplications() {
        WidgetCenter.shared.reloadTimelines(ofKind: WatchWidgetSnapshot.widgetKind)
    }

    // MARK: Engine

    private func activateAudioSession() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            return try await session.activate(options: [])
        } catch {
            return false
        }
    }

    private func load(index: Int) async {
        guard queue.indices.contains(index) else { return }
        generation += 1
        let current = generation
        player.removeAllItems()
        itemIndices = [:]
        self.index = index
        updateNowPlaying()
        guard let item = await makeItem(at: index), generation == current else { return }
        player.insert(item, after: nil)
        if isPlaying { player.play() }
        didMove(to: index)
    }

    private func didMove(to index: Int) {
        self.index = index
        shareNowPlaying()
        updateNowPlaying()
        loadArtwork()
        bufferNext(after: index)
    }

    /// Keeps the next track loading so it starts without a gap.
    private func bufferNext(after index: Int) {
        let current = generation
        Task {
            let buffered = Set(player.items().compactMap { itemIndices[ObjectIdentifier($0)] })
            guard index + 1 < queue.count, !buffered.contains(index + 1),
                  let item = await makeItem(at: index + 1),
                  generation == current, self.index == index else { return }
            player.insert(item, after: nil)
        }
    }

    private func makeItem(at index: Int) async -> AVPlayerItem? {
        guard queue.indices.contains(index) else { return nil }
        let track = queue[index]
        // A downloaded file, or the server's stream (transcodes already started by it).
        guard let url = await urlResolver?(track) else { return nil }
        let item = AVPlayerItem(url: url)
        itemIndices[ObjectIdentifier(item)] = index
        return item
    }

    private func itemDidFinish(_ finished: ObjectIdentifier?) {
        guard let index, let finished, itemIndices[finished] == index else { return }
        itemIndices[finished] = nil
        count(at: .greatestFiniteMagnitude)
        if index + 1 < queue.count {
            didMove(to: index + 1)
        } else {
            isPlaying = false
            updateNowPlaying()
            shareNowPlaying()
        }
    }

    // MARK: Now Playing (system Now Playing view, Digital Crown volume)

    private func updateNowPlaying() {
        guard let track = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let duration = track.durationSeconds { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artist = track.artistName { info[MPMediaItemPropertyArtist] = artist }
        if let album = track.parentTitle { info[MPMediaItemPropertyAlbumTitle] = album }
        if let artwork, artwork.path == track.artworkPath { info[MPMediaItemPropertyArtwork] = artwork.value }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork() {
        guard let path = current?.artworkPath, artwork?.path != path else { return }
        let localFile = DownloadFiles.existingArtworkFile(for: path)
        let remote = server?.imageURL(for: path, size: 300)
        Task {
            var data: Data?
            if let localFile { data = try? Data(contentsOf: localFile) }
            if data == nil, let remote { data = try? await URLSession.shared.data(from: remote).0 }
            guard let data, let image = UIImage(data: data), current?.artworkPath == path else { return }
            artwork = (path, Self.makeArtwork(image))
            updateNowPlaying()
            shareArtwork(image, path: path)
        }
    }

    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    nonisolated private static func registerRemoteCommands(for model: WatchPlayer) {
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.togglePlayPause() }
            return .success
        }
        center.playCommand.addTarget { [weak model] _ in
            Task { @MainActor in if model?.isPlaying == false { model?.togglePlayPause() } }
            return .success
        }
        center.pauseCommand.addTarget { [weak model] _ in
            Task { @MainActor in if model?.isPlaying == true { model?.togglePlayPause() } }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.previous() }
            return .success
        }
    }
}
