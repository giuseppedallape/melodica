import Foundation

/// The Watch as a remote for the iPhone's player: commands from the Watch, the iPhone's
/// playback state back. Sent as JSON with `WCSession.sendMessageData` while the two are
/// in reach.
public enum WatchRemoteMessage: Codable, Sendable {
    /// Watch → iPhone; the reply is a `.state` (or `.failure`).
    case command(RemoteCommand)
    /// iPhone → Watch: what's playing, after each command and whenever it changes.
    case state(RemotePlaybackState)
    /// iPhone → Watch: the command couldn't be carried out.
    case failure(RemoteFailure)

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public static func decode(_ data: Data) -> WatchRemoteMessage? {
        try? JSONDecoder().decode(WatchRemoteMessage.self, from: data)
    }
}

public enum RemoteFailure: String, Codable, Sendable, Error {
    /// The iPhone has another server open than the Watch.
    case otherServer
    /// The iPhone has no library open (signed out, offline).
    case noLibrary
    /// The songs couldn't be found on the server.
    case notFound
}

public struct RemoteCommand: Codable, Sendable, Equatable {
    public enum Action: Codable, Sendable, Equatable {
        /// Replace the queue: these songs (by key), from `start`, optionally shuffled, at
        /// `position` seconds into the first (a hand-off from the Watch).
        case play(keys: [String], source: RemoteQueueSource, start: Int, shuffled: Bool, position: TimeInterval)
        case togglePlayPause
        case next
        case previous
        /// A song of the queue, by its index in the whole queue.
        case jump(index: Int)
        case shuffleUpNext
        /// Stop, so the Watch can take over.
        case pause
        /// Nothing to do: just the state.
        case state
    }

    public var action: Action
    /// The `MusicServer.id` the songs belong to.
    public var serverID: String?

    public init(_ action: Action, serverID: String?) {
        self.action = action
        self.serverID = serverID
    }
}

/// Where the songs of a `play` command come from, so the iPhone can load the whole list
/// in one request (an album, a playlist, an artist) instead of song by song.
public enum RemoteQueueSource: Codable, Sendable, Hashable {
    case album(String)
    case playlist(String)
    case artist(String)
    /// Loose songs (a search result): by key.
    case songs
}

/// The iPhone's player, as the Watch shows it.
public struct RemotePlaybackState: Codable, Sendable, Equatable {
    public var serverID: String?
    /// A window of the queue around the current song (the whole queue can be thousands).
    public var queue: [PlexMetadata]
    /// Index in the whole queue of `queue[0]`.
    public var queueOffset: Int
    /// Index in the whole queue of the current song.
    public var index: Int?
    public var isPlaying: Bool
    /// Seconds into the current song at `date`.
    public var position: TimeInterval
    public var date: Date

    public init(serverID: String?, queue: [PlexMetadata], queueOffset: Int, index: Int?, isPlaying: Bool,
                position: TimeInterval, date: Date = .now) {
        self.serverID = serverID
        self.queue = queue
        self.queueOffset = queueOffset
        self.index = index
        self.isPlaying = isPlaying
        self.position = position
        self.date = date
    }

    public var current: PlexMetadata? {
        guard let index, queue.indices.contains(index - queueOffset) else { return nil }
        return queue[index - queueOffset]
    }

    /// Where the song is now, counting the time since `date` while it plays.
    public func position(at now: Date = .now) -> TimeInterval {
        let elapsed = isPlaying ? now.timeIntervalSince(date) : 0
        let position = max(position + elapsed, 0)
        guard let duration = current?.durationSeconds else { return position }
        return min(position, duration)
    }

    /// A window from `before` songs before the current one to `after` songs after it.
    public static func window(of tracks: [PlexMetadata], around index: Int?, before: Int = 3, after: Int = 30)
        -> (tracks: [PlexMetadata], offset: Int) {
        guard let index, tracks.indices.contains(index) else { return ([], 0) }
        let start = max(index - before, 0)
        let end = min(index + after + 1, tracks.count)
        return (Array(tracks[start..<end]), start)
    }
}
