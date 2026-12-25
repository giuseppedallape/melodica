import Foundation
import PlexKit

/// Listens to songs, for what the server doesn't say about them: the waveform and how loud
/// they are. Once each, keeping what was heard on disk (about 1 KB a song).
@MainActor
final class SongListener {
    static let shared = SongListener()

    private struct Listening {
        let task: Task<SongLevels?, Never>
        var waiting = 1
    }

    private var known: [String: SongLevels] = [:]
    private var listening: [String: Listening] = [:]

    // Levelling the songs of the queue.
    private var preparing: Task<Void, Never>?
    private var preparingKey = ""
    /// What the servers say, asked once: nil inside when they say nothing.
    private var told: [String: TrackLoudness?] = [:]
    private var albums: [String: [PlexMetadata]] = [:]

    static func key(_ track: PlexMetadata, _ serverID: String?) -> String { "\(serverID ?? "offline")-\(track.ratingKey)" }

    /// What's heard in `track`: known already, or from its download, or else from a light
    /// conversion (a few MB) when `mayStream`. Given up when nobody waits for it any more.
    func levels(of track: PlexMetadata, server: (any MusicServer)?, player: PlayerModel, mayStream: Bool) async -> SongLevels? {
        let key = Self.key(track, server?.id)
        if let levels = known[key] { return levels }
        let task: Task<SongLevels?, Never>
        if let current = listening[key], !current.task.isCancelled {
            listening[key]?.waiting += 1
            task = current.task
        } else {
            task = Task { await listen(to: track, key: key, server: server, player: player, mayStream: mayStream) }
            listening[key] = Listening(task: task)
        }
        return await withTaskCancellationHandler {
            let levels = await task.value
            if let levels { known[key] = levels }
            leave(key, task)
            return levels
        } onCancel: {
            // Often asked again at once, as the queue changes.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                if self.listening[key]?.task == task, self.listening[key]?.waiting == 1 { task.cancel() }
            }
        }
    }

    private func leave(_ key: String, _ task: Task<SongLevels?, Never>) {
        guard listening[key]?.task == task else { return }
        listening[key]?.waiting -= 1
        if listening[key]?.waiting == 0 { listening[key] = nil }
    }

    private func listen(to track: PlexMetadata, key: String, server: (any MusicServer)?, player: PlayerModel, mayStream: Bool) async -> SongLevels? {
        if let kept = await LevelsStore.read(key, duration: track.duration) { return kept }
        guard let duration = track.durationSeconds, duration > 0 else { return nil }
        var openers: [@Sendable () async throws -> any AudioTrackSource] = []
        if let local = player.sourceResolver?(track), local.isLocal {
            openers = [local.open]
        } else if mayStream, let server {
            let light = server.audioSource(for: track, quality: .low, localFile: nil)
            openers = [light, light]
        }
        for open in openers {
            if Task.isCancelled { return nil }
            // Dropped, or cut short: on to the next.
            guard let heard = try? await SongLevels.listen(to: try await open(), duration: duration) else { continue }
            await LevelsStore.write(heard, key, duration: track.duration)
            return heard
        }
        return nil
    }

    // MARK: Volume

    /// A song of the queue and whether its album plays as such.
    struct Queued {
        let track: PlexMetadata
        let inAlbum: Bool
    }

    /// Gets to know how loud `songs` are, in their order, while others play: the server's
    /// word, or else listening to them, or to their whole album when it plays as one.
    func prepare(_ songs: [Queued], server: any MusicServer, player: PlayerModel, mayStream: Bool) {
        let wanted = server.id + songs.map { $0.inAlbum ? "album-\($0.track.parentRatingKey ?? "")" : $0.track.ratingKey }
            .joined(separator: "|") + "\(mayStream)"
        guard wanted != preparingKey else { return }
        preparingKey = wanted
        preparing?.cancel()
        preparing = Task { [weak player] in
            for song in songs {
                guard let player, !Task.isCancelled else { return }
                if await serverLoudness(of: song.track, server: server) != nil { continue }
                for track in song.inAlbum ? await album(of: song.track, server: server) : [song.track] {
                    if Task.isCancelled { return }
                    _ = await levels(of: track, server: server, player: player, mayStream: mayStream)
                }
            }
        }
    }

    /// How loud a song is, as far as it's known: it never makes the music wait.
    ///
    /// `followsUnlevelled`: it carries on from a song of its album that plays as it is. So
    /// does this one then, or the volume would jump between the two.
    func loudness(of track: PlexMetadata, inAlbum: Bool, followsUnlevelled: Bool, server: any MusicServer) async -> TrackLoudness? {
        if let told = await serverLoudness(of: track, server: server) { return told }
        guard let own = await remembered(track, server) else { return nil }
        guard inAlbum else { return own.trackLoudness() }
        guard !followsUnlevelled else { return nil }
        var whole: [SongLevels] = []
        for song in await album(of: track, server: server) {
            guard let levels = await remembered(song, server) else { return nil }
            whole.append(levels)
        }
        return whole.isEmpty ? nil : own.trackLoudness(in: whole)
    }

    private func remembered(_ track: PlexMetadata, _ server: any MusicServer) async -> SongLevels? {
        let key = Self.key(track, server.id)
        if let levels = known[key] { return levels }
        let kept = await LevelsStore.read(key, duration: track.duration)
        if let kept { known[key] = kept }
        return kept
    }

    private func serverLoudness(of track: PlexMetadata, server: any MusicServer) async -> TrackLoudness? {
        let key = Self.key(track, server.id)
        if let known = told[key] { return known }
        let loudness = await server.loudness(for: track)
        if !Task.isCancelled { told[key] = .some(loudness) }
        return loudness
    }

    private func album(of track: PlexMetadata, server: any MusicServer) async -> [PlexMetadata] {
        guard let id = track.parentRatingKey else { return [track] }
        let key = "\(server.id)-\(id)"
        if let known = albums[key] { return known }
        guard let tracks = try? await server.children(of: id).filter({ $0.kind == .track }),
              // A box set is too much to listen to.
              1...60 ~= tracks.count else { return [] }
        albums[key] = tracks
        return tracks
    }
}

/// What was heard, on disk.
private nonisolated enum LevelsStore {
    /// The length tells a song from another that got its key when the library was rebuilt.
    private static func file(_ key: String, _ duration: Int?) -> URL {
        let name = "\(key)-\(duration ?? 0)".map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "_" }.joined()
        return URL.cachesDirectory.appending(path: "Levels", directoryHint: .isDirectory).appending(path: name + ".json")
    }

    @concurrent
    static func read(_ key: String, duration: Int?) async -> SongLevels? {
        guard let data = try? Data(contentsOf: file(key, duration)) else { return nil }
        return try? JSONDecoder().decode(SongLevels.self, from: data)
    }

    @concurrent
    static func write(_ levels: SongLevels, _ key: String, duration: Int?) async {
        let file = file(key, duration)
        var levels = levels
        levels.points = levels.points.map { ($0 * 10).rounded() / 10 }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(levels).write(to: file, options: .atomic)
    }
}
