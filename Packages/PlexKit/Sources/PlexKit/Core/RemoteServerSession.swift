import Foundation

/// A signed-in Jellyfin or Subsonic server, as the iPhone hands it to the Watch: everything
/// needed to open it (tokens, never passwords).
public enum RemoteServerSession: Codable, Sendable, Hashable {
    case jellyfin(url: URL, deviceID: String, serverID: String, serverName: String,
                  session: JellyfinClient.Session, library: JellyfinClient.View)
    case subsonic(url: URL, serverName: String, credentials: SubsonicClient.Credentials)

    public func makeServer() -> any MusicServer {
        switch self {
        case let .jellyfin(url, deviceID, serverID, serverName, session, library):
            JellyfinMusicServer(client: JellyfinClient(baseURL: url, deviceID: deviceID), session: session,
                                serverID: serverID, serverName: serverName, library: library)
        case let .subsonic(url, serverName, credentials):
            SubsonicMusicServer(client: SubsonicClient(baseURL: url, credentials: credentials), serverName: serverName)
        }
    }
}
