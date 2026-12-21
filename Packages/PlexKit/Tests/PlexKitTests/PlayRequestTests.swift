import Testing
@testable import PlexKit

@Suite struct PlayRequestTests {
    private func album(_ key: String, _ title: String, by artist: String, year: Int? = nil) -> PlexMetadata {
        PlexMetadata(ratingKey: key, type: "album", title: title, parentTitle: artist, year: year)
    }
    private func track(_ key: String, _ title: String, by artist: String, on album: String, year: Int? = nil, plays: Int? = nil) -> PlexMetadata {
        PlexMetadata(ratingKey: key, type: "track", title: title, parentTitle: album, parentYear: year,
                     grandparentTitle: artist, viewCount: plays)
    }
    private func artist(_ key: String, _ name: String) -> PlexMetadata {
        PlexMetadata(ratingKey: key, type: "artist", title: name)
    }

    private var offTheWall: [PlexMetadata] {[
        track("t1", "Off the Wall", by: "Michael Jackson", on: "Off the Wall", year: 1979),
        track("t2", "Off the Wall (Live)", by: "Michael Jackson", on: "Live at Wembley July 16, 1988", year: 2012, plays: 40),
        album("a1", "Off the Wall", by: "Michael Jackson", year: 1979),
        track("t3", "Off the Wall", by: "Michael Jackson", on: "The Essential Michael Jackson", year: 2005, plays: 9),
        track("t4", "Off the Wall", by: "Another Band", on: "Walls", year: 1990),
    ]}

    @Test func theAlbumBeforeTheSongByDefault() {
        let pick = PlayRequestMatcher.choices(for: .init(name: "Off The Wall", artist: "Michael Jackson"), among: offTheWall)
        #expect(pick.map(\.ratingKey) == ["a1"])
    }

    @Test func theSongWhenPreferred() {
        let pick = PlayRequestMatcher.choices(for: .init(name: "off the wall", artist: "michael jackson"),
                                              among: offTheWall, options: .init(preference: .song))
        // The studio recording on the original album: not live, not the compilation.
        #expect(pick.map(\.ratingKey) == ["t1"])
    }

    @Test func aSongWhenASongIsAskedFor() {
        let pick = PlayRequestMatcher.choices(for: .init(kind: .song, name: "Off the Wall", artist: "Michael Jackson"), among: offTheWall)
        #expect(pick.map(\.ratingKey) == ["t1"])
    }

    @Test func liveWhenLiveIsAskedFor() {
        let pick = PlayRequestMatcher.choices(for: .init(kind: .song, name: "Off the Wall live"), among: offTheWall)
        #expect(pick.first?.ratingKey == "t2")
    }

    @Test func liveVersionsAllowed() {
        let options = PlayRequestMatcher.Options(preference: .song, avoidsAlternateVersions: false)
        let ranked = PlayRequestMatcher.rank(.init(name: "Off the Wall", artist: "Michael Jackson"), offTheWall, options)
        // Exact titles first, then the near one; never another artist's song.
        #expect(!ranked.contains { $0.item.ratingKey == "t4" })
        #expect(ranked.first?.item.ratingKey == "t1")
    }

    @Test func askWhenBothFit() {
        let pick = PlayRequestMatcher.choices(for: .init(name: "Off the Wall", artist: "Michael Jackson"),
                                              among: offTheWall, options: .init(preference: .ask))
        #expect(Set(pick.map(\.ratingKey)) == ["a1", "t1"])
    }

    @Test func anArtistByName() {
        let items = [artist("r1", "Queen"), track("t9", "Killer Queen", by: "Queen", on: "Sheer Heart Attack")]
        #expect(PlayRequestMatcher.choices(for: .init(name: "Queen"), among: items).first?.ratingKey == "r1")
        #expect(PlayRequestMatcher.choices(for: .init(artist: "queen"), among: items).first?.ratingKey == "r1")
    }

    @Test func accentsAndPunctuation() {
        let items = [album("a9", "...di terra", by: "Banco del Mutuo Soccorso"),
                     album("a8", "Né più di un albero", by: "Someone")]
        #expect(PlayRequestMatcher.choices(for: .init(name: "di terra"), among: items).first?.ratingKey == "a9")
        #expect(PlayRequestMatcher.choices(for: .init(name: "ne piu di un albero"), among: items).first?.ratingKey == "a8")
    }

    @Test func remastersAreTheSameRecording() {
        #expect(!PlayRequestMatcher.isAlternateVersion("Roxanne (2003 Remastered Version)"))
        #expect(!PlayRequestMatcher.isAlternateVersion("Alive!"))
        #expect(PlayRequestMatcher.isAlternateVersion("Roxanne - Live"))
        #expect(PlayRequestMatcher.isAlternateVersion("Live at Wembley"))
        #expect(PlayRequestMatcher.isAlternateVersion("Billie Jean [Demo]"))
        #expect(PlayRequestMatcher.isCompilation("The Essential Michael Jackson"))
        #expect(!PlayRequestMatcher.isCompilation("Thriller"))
    }
}
