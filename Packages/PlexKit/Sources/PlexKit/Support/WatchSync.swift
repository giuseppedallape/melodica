import Foundation

/// Keys of the messages the iPhone app and the Watch app exchange over WatchConnectivity.
/// Shared so both sides always agree.
public enum WatchSync {
    // iPhone → Watch, application context (latest value wins).
    /// The plex.tv account token, so the Watch never has to sign in on its own.
    public static let token = "token"
    /// The server the iPhone uses (`PlexResource.clientIdentifier`).
    public static let serverID = "serverID"
    /// JSON of a `RemoteServerSession` when the iPhone has Jellyfin or Subsonic open, "" on Plex.
    public static let session = "session"

    // iPhone → Watch, user info (queued, delivered in order).
    /// `[String]` rating keys to download on the Watch.
    public static let download = "download"
    /// `[String]` rating keys to remove from the Watch.
    public static let remove = "remove"

    // Watch → iPhone, user info.
    /// JSON `[LocalPlay]`: songs heard on the Watch, for the iPhone's listening history.
    public static let played = "played"
    /// The `MusicServer.id` those songs came from.
    public static let playedServer = "playedServer"

    // Watch → iPhone, application context.
    /// `[String]` rating keys downloaded on the Watch.
    public static let downloaded = "downloaded"
    /// `[String]` album rating keys that have at least one track on the Watch.
    public static let downloadedAlbums = "downloadedAlbums"
    /// `[String]` rating keys still downloading on the Watch.
    public static let pending = "pending"
    /// `Int64` bytes used on the Watch.
    public static let bytes = "bytes"
}
