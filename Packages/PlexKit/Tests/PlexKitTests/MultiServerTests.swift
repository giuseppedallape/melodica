import Foundation
import Testing
@testable import PlexKit

/// What keeps several servers apart: download keys and the session handed to the Watch.
struct MultiServerTests {
    private func record(_ ratingKey: String, server: String) -> DownloadRecord {
        DownloadRecord(track: PlexMetadata(ratingKey: ratingKey, type: "track", title: ratingKey), serverID: server,
                       quality: .original, fileName: "\(ratingKey).flac", bytes: 1, addedAt: .now)
    }

    @Test func oldDownloadIndexesAreRekeyedByServer() {
        // Before: keyed by the bare rating key.
        let old = ["42": record("42", server: "plex-abc"), "x9": record("x9", server: "subsonic-host-me")]
        let rekeyed = PlexDownloadManager.rekeyed(old)
        #expect(Set(rekeyed.keys) == ["plex-abc~42", "subsonic-host-me~x9"])
        // Already rekeyed: unchanged.
        #expect(PlexDownloadManager.rekeyed(rekeyed).keys.sorted() == rekeyed.keys.sorted())
    }

    @Test func sameIdOnTwoServersIsTwoDownloads() {
        let a = PlexDownloadManager.key(record("7", server: "plex-abc"))
        let b = PlexDownloadManager.key(record("7", server: "jellyfin-def"))
        #expect(a != b)
    }

    /// Subsonic answers errors with HTTP 200 and JSON: that's no song.
    @Test func anErrorIsNotADownload() {
        #expect(DownloadSessionDelegate.isErrorPage("application/json"))
        #expect(DownloadSessionDelegate.isErrorPage("text/html"))
        #expect(!DownloadSessionDelegate.isErrorPage("audio/flac"))
        #expect(!DownloadSessionDelegate.isErrorPage("application/octet-stream"))
        #expect(!DownloadSessionDelegate.isErrorPage(nil))
    }

    @Test func watchSessionRoundTrips() throws {
        let session = RemoteServerSession.subsonic(
            url: URL(string: "https://music.example")!, serverName: "Navidrome",
            credentials: SubsonicClient.Credentials(user: "me", password: "pw"))
        let data = try JSONEncoder().encode(session)
        #expect(!String(decoding: data, as: UTF8.self).contains("\"pw\""))
        let decoded = try JSONDecoder().decode(RemoteServerSession.self, from: data)
        #expect(decoded == session)
        #expect(decoded.makeServer().id == "subsonic-music.example-me")
    }
}

/// Plex refuses music transcodes for "watchOS" and "macOS": they ask as iOS.
struct TranscodePlatformTests {
    @Test func everyoneAsksAsIOS() {
        #expect(PlexServerClient.transcodePlatform("watchOS") == "iOS")
        #expect(PlexServerClient.transcodePlatform("iOS") == "iOS")
        #expect(PlexServerClient.transcodePlatform("macOS") == "iOS")
    }
}
