import CryptoKit
import Foundation
import Testing
@testable import PlexKit

/// Subsonic (Navidrome 0.64) JSON into the app's model, and the request signature.
struct SubsonicTests {
    static let album = """
    {"subsonic-response":{"status":"ok","version":"1.16.1","type":"navidrome","openSubsonic":true,
     "album":{"id":"al1","name":"Storie invisibili","artist":"Banco del Mutuo Soccorso","artistId":"ar1",
      "coverArt":"al-al1_0","songCount":12,"duration":2700,"playCount":3,"created":"2025-03-04T05:06:07.123456789Z",
      "year":2025,"genres":[{"name":"Prog"}],"starred":"2026-01-01T00:00:00Z",
      "song":[{"id":"s1","title":"Studenti","album":"Storie invisibili","albumId":"al1","artist":"Banco del Mutuo Soccorso",
        "artistId":"ar1","track":1,"discNumber":1,"year":2025,"coverArt":"mf-s1_0","size":40000000,"suffix":"flac",
        "duration":197,"bitRate":1600,"bitDepth":24,"samplingRate":96000,"channelCount":2,"playCount":5,
        "played":"2026-12-01T10:20:30Z","userRating":4,
        "replayGain":{"trackGain":-6.5,"albumGain":-7,"trackPeak":0.98,"albumPeak":1}}]}}}
    """

    static let failure = """
    {"subsonic-response":{"status":"failed","version":"1.16.1","error":{"code":40,"message":"Wrong username or password"}}}
    """

    /// Every key counts: a missing one and Navidrome converts to something else.
    @Test func tellsTheServerWhatItPlays() throws {
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(SubsonicPlayer(flacUpTo: 48000))) as? NSDictionary)
        #expect(json == [
            "name": "Orfea", "platform": "Apple", "maxAudioBitrate": 0, "maxTranscodingAudioBitrate": 0,
            "directPlayProfiles": [["containers": ["flac"], "audioCodecs": ["flac"], "protocols": ["http"], "maxAudioChannels": 2]],
            "transcodingProfiles": [["container": "flac", "audioCodec": "flac", "protocol": "http", "maxAudioChannels": 2]],
            "codecProfiles": [["type": "AudioCodec", "name": "flac", "limitations": [
                ["name": "audioSamplerate", "comparison": "LessThanEqual", "values": ["48000"], "required": true],
            ]]],
        ] as NSDictionary)
    }

    @Test func mapsAlbumsAndSongs() throws {
        let response = try JSONDecoder().decode(SubsonicEnvelope.self, from: Data(Self.album.utf8)).response
        let album = try #require(response.album)
        let metadata = album.metadata
        #expect(metadata.kind == .album)
        #expect(metadata.parentTitle == "Banco del Mutuo Soccorso")
        #expect(metadata.leafCount == 12)
        #expect(metadata.duration == 2_700_000)
        #expect(metadata.userRating == 10)
        #expect(metadata.genres?.first?.tag == "Prog")
        #expect(metadata.thumb == "al-al1_0")

        let song = try #require(album.song?.first)
        let track = song.metadata
        #expect(track.kind == .track)
        #expect(track.parentRatingKey == "al1")
        #expect(track.grandparentRatingKey == "ar1")
        #expect(track.durationSeconds == 197)
        #expect(track.userRating == 8)
        #expect(track.viewCount == 5)
        #expect(track.audioQuality?.isHiRes == true)

        let loudness = try #require(song.loudness)
        // ReplayGain's own gains come back out, aimed at its -18 LUFS reference.
        #expect(abs(loudness.gainDB(albumMode: false, target: -18) - -6.5) < 0.001)
        #expect(abs(loudness.gainDB(albumMode: true, target: -18) - -7) < 0.001)
    }

    @Test func readsFailures() throws {
        let response = try JSONDecoder().decode(SubsonicEnvelope.self, from: Data(Self.failure.utf8)).response
        #expect(response.status == "failed")
        #expect(response.error?.code == 40)
    }

    @Test func signsWithASaltedTokenNotThePassword() throws {
        let credentials = SubsonicClient.Credentials(user: "me", password: "secret")
        let expected = Insecure.MD5.hash(data: Data(("secret" + credentials.salt).utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(credentials.token == expected)
        let client = SubsonicClient(baseURL: URL(string: "https://music.example")!, credentials: credentials)
        let url = try #require(client.url("getAlbum", ["id": "al1"]))
        #expect(url.path() == "/rest/getAlbum")
        #expect(!url.absoluteString.contains("secret"))
        #expect(url.absoluteString.contains("t=\(expected)"))
    }
}
