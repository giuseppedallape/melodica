import Foundation
import Testing
@testable import PlexKit

/// Jellyfin's JSON (shaped like a 10.10 server's answers) into the app's model.
struct JellyfinTests {
    static let json = """
    {"Items":[
      {"Id":"t1","Name":"Basta il pane","SortName":"basta il pane","Type":"Audio","AlbumId":"a1","Album":"Ahoh Yé Nanà",
       "AlbumArtist":"Enzo Carella","AlbumArtists":[{"Name":"Enzo Carella","Id":"ar1"}],
       "ArtistItems":[{"Name":"Enzo Carella","Id":"ar1"}],"AlbumPrimaryImageTag":"tag","ProductionYear":2007,
       "RunTimeTicks":2960000000,"IndexNumber":2,"ParentIndexNumber":1,"NormalizationGain":-3.5,
       "UserData":{"PlayCount":4,"IsFavorite":true,"LastPlayedDate":"2026-12-01T10:20:30.1234567Z"},
       "MediaSources":[{"Container":"flac","Size":31000000,"Bitrate":900000,
         "MediaStreams":[{"Type":"Audio","Codec":"flac","BitDepth":24,"SampleRate":96000,"Channels":2,"BitRate":900000}]}]},
      {"Id":"a1","Name":"Ahoh Yé Nanà","Type":"MusicAlbum","AlbumArtist":"Enzo Carella",
       "AlbumArtists":[{"Name":"Enzo Carella","Id":"ar1"}],"ImageTags":{"Primary":"x"},"ProductionYear":2007,
       "PremiereDate":"2007-01-01T00:00:00.0000000Z","ChildCount":11,"Genres":["Pop"],
       "DateCreated":"2025-03-04T05:06:07.89Z","UserData":{"PlayCount":0,"IsFavorite":false}},
      {"Id":"ar1","Name":"Enzo Carella","Type":"MusicArtist","ImageTags":{"Primary":"y"},"Overview":"Cantautore."}
    ],"TotalRecordCount":3}
    """

    @Test func mapsTracksAlbumsAndArtists() throws {
        let items = try JSONDecoder().decode(JellyfinItems.self, from: Data(Self.json.utf8)).items.map(\.metadata)
        let track = items[0], album = items[1], artist = items[2]

        #expect(track.kind == .track)
        #expect(track.parentRatingKey == "a1")
        #expect(track.grandparentRatingKey == "ar1")
        #expect(track.artistName == "Enzo Carella")
        #expect(track.artworkPath == "a1")
        #expect(track.durationSeconds == 296)
        #expect(track.index == 2 && track.parentIndex == 1)
        #expect(track.viewCount == 4)
        #expect(track.userRating == 10)
        #expect(track.lastViewedAt == 1_796_120_430)
        #expect(track.audioQuality?.isHiRes == true)
        #expect(track.media?.first?.audioCodec == "flac")

        #expect(album.kind == .album)
        #expect(album.parentTitle == "Enzo Carella")
        #expect(album.leafCount == 11)
        #expect(album.originallyAvailableAt == "2007-01-01")
        #expect(album.genres?.first?.tag == "Pop")
        #expect(album.userRating == nil)

        #expect(artist.kind == .artist)
        #expect(artist.thumb == "ar1")
        #expect(artist.summary == "Cantautore.")
    }

    @Test func mediaURLsCarryTheToken() throws {
        let client = JellyfinClient(baseURL: URL(string: "http://server:8096")!, deviceID: "d", token: "abc")
        let url = try #require(client.mediaURL("/Audio/t1/stream", query: [URLQueryItem(name: "static", value: "true")]))
        #expect(url.absoluteString == "http://server:8096/Audio/t1/stream?static=true&api_key=abc")
        #expect(client.headers["Authorization"]?.contains(#"Token="abc""#) == true)
    }
}
