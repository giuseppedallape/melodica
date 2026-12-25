import SwiftUI
import PlexKit

/// One slot in the play queue. The same track can sit in the queue twice,
/// so slots are identified by their own `id`, never by the track.
nonisolated struct QueueEntry: Identifiable, Hashable, Sendable, Codable {
    let id: UUID
    let track: PlexMetadata

    init(_ track: PlexMetadata) {
        self.id = UUID()
        self.track = track
    }
}

nonisolated enum RepeatMode: CaseIterable, Sendable, Codable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    var systemImage: String {
        self == .one ? "repeat.1" : "repeat"
    }

    var label: LocalizedStringKey {
        switch self {
        case .off: "Repeat Off"
        case .all: "Repeat All"
        case .one: "Repeat One"
        }
    }
}

/// A short confirmation shown after a queue action or a download ("Playing Next", "Downloading").
struct QueueNotice: Identifiable, Equatable {
    enum Kind {
        case playNext, addedToQueue, sentToWatch, addedToPlaylist, playlistUnchanged
        case downloading, downloaded, downloadFailed
    }

    let id = UUID()
    let kind: Kind

    var title: LocalizedStringKey {
        switch kind {
        case .playNext: "Playing Next"
        case .addedToQueue: "Added to Queue"
        case .sentToWatch: "Sent to Apple Watch"
        case .addedToPlaylist: "Added to Playlist"
        case .playlistUnchanged: "Couldn't Change the Playlist"
        case .downloading: "Downloading"
        case .downloaded: "Downloaded"
        case .downloadFailed: "Couldn't Download"
        }
    }

    var systemImage: String {
        switch kind {
        case .playNext: "text.insert"
        case .addedToQueue: "text.append"
        case .sentToWatch: "applewatch"
        case .addedToPlaylist: "text.badge.checkmark"
        case .playlistUnchanged, .downloadFailed: "exclamationmark.triangle"
        case .downloading: "arrow.down.circle"
        case .downloaded: "checkmark.circle"
        }
    }
}

/// What's needed to bring the queue back after a relaunch.
nonisolated struct QueueSnapshot: Codable, Sendable {
    let serverID: String
    let entries: [QueueEntry]
    let currentID: UUID
    let position: TimeInterval
    let repeatMode: RepeatMode
    let isShuffled: Bool
    let originalOrder: [QueueEntry]?
}

/// Persists the queue as JSON in Application Support, one file per server, so switching
/// server and back finds each one's queue. Reads and writes happen off the main thread.
enum QueueStore {
    nonisolated private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Queues", directoryHint: .isDirectory)
    }

    nonisolated private static func url(for serverID: String) -> URL {
        let name = serverID.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." ? String($0) : "_" }.joined()
        return folder.appending(path: name + ".json")
    }

    /// Where the one queue lived before there was one per server.
    nonisolated private static var legacyURL: URL {
        URL.applicationSupportDirectory.appending(path: "queue.json")
    }

    @concurrent
    nonisolated static func write(_ snapshot: QueueSnapshot) async {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: url(for: snapshot.serverID), options: .atomic)
        } catch {
            // Losing the saved queue is harmless; never interrupt playback for it.
        }
    }

    @concurrent
    nonisolated static func read(serverID: String) async -> QueueSnapshot? {
        for file in [url(for: serverID), legacyURL] {
            if let data = try? Data(contentsOf: file),
               let snapshot = try? JSONDecoder().decode(QueueSnapshot.self, from: data),
               snapshot.serverID == serverID {
                return snapshot
            }
        }
        return nil
    }

    /// Forgets every server's queue (signing out).
    nonisolated static func clear() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: legacyURL)
    }

    /// Forgets one server's queue.
    nonisolated static func clear(serverID: String) {
        try? FileManager.default.removeItem(at: url(for: serverID))
    }
}
