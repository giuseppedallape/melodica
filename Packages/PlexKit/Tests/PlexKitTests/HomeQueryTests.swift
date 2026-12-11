import Foundation
import Testing
@testable import PlexKit

struct HomeQueryTests {
    @Test func historyKeepsGoodRowsAroundBadOnes() throws {
        let json = """
        {"MediaContainer":{"size":3,"Metadata":[
          {"historyKey":"/status/sessions/history/1","ratingKey":"101","parentRatingKey":"50","grandparentRatingKey":"7","type":"track","title":"A","viewedAt":1733900000},
          {"historyKey":"/status/sessions/history/2","ratingKey":{"broken":true},"type":"track","viewedAt":"soon"},
          {"historyKey":"/status/sessions/history/3","ratingKey":"102","parentRatingKey":"50","type":"track","viewedAt":1733800000}
        ]}}
        """
        let plays = try PlexServerClient.decodePlays(Data(json.utf8))
        #expect(plays.count == 2)
        #expect(plays[0].albumKey == "50")
        #expect(plays[0].artistKey == "7")
        #expect(plays[1].ratingKey == "102")
        #expect(plays[1].viewedAt == 1733800000)
    }

    @Test func historyGivesAlbumAndArtistAsKeys() throws {
        let json = """
        {"MediaContainer":{"size":1,"Metadata":[
          {"key":"/library/metadata/3347","ratingKey":"3347","parentKey":"/library/metadata/3344","grandparentKey":"/library/metadata/3343","type":"track","viewedAt":1797006884}
        ]}}
        """
        let play = try #require(try PlexServerClient.decodePlays(Data(json.utf8)).first)
        #expect(play.albumKey == "3344")
        #expect(play.artistKey == "3343")
        #expect(PlexPlay.ratingKey(in: "/library/metadata/12/children") == nil)
    }

    @Test func emptyHistoryIsEmpty() throws {
        let plays = try PlexServerClient.decodePlays(Data(#"{"MediaContainer":{"size":0}}"#.utf8))
        #expect(plays.isEmpty)
    }

    @Test func filterValuesTakeStringOrNumberKeys() throws {
        let json = """
        {"MediaContainer":{"size":2,"Directory":[
          {"fastKey":"/library/sections/3/all?genre=12","key":"12","title":"Rock"},
          {"key":1980,"title":"1980"}
        ]}}
        """
        let values = try PlexServerClient.decodeFilterValues(Data(json.utf8))
        #expect(values == [PlexFilterValue(key: "12", title: "Rock"), PlexFilterValue(key: "1980", title: "1980")])
    }
}
