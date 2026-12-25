import Foundation
import Testing
@testable import PlexKit

/// Which section of the artist page a release goes in.
struct ReleaseKindTests {
    private func plexAlbum(_ tags: String) throws -> PlexMetadata {
        try JSONDecoder().decode(PlexMetadata.self, from: Data(
            #"{"ratingKey":"1","type":"album","title":"A"\#(tags)}"#.utf8))
    }

    @Test func plexTagsTellTheKind() throws {
        #expect(try plexAlbum("").releaseKind == .album)
        #expect(try plexAlbum(#","Format":[{"tag":"Album"}]"#).releaseKind == .album)
        #expect(try plexAlbum(#","Format":[{"tag":"Single"}]"#).releaseKind == .single)
        #expect(try plexAlbum(#","Format":[{"tag":"EP"}]"#).releaseKind == .single)
        #expect(try plexAlbum(#","Format":[{"tag":"Album"}],"Subformat":[{"tag":"Live"}]"#).releaseKind == .live)
        #expect(try plexAlbum(#","Format":[{"tag":"EP"}],"Subformat":[{"tag":"Live"}]"#).releaseKind == .live)
        #expect(try plexAlbum(#","Format":[{"tag":"Album"}],"Subformat":[{"tag":"Remix"}]"#).releaseKind == .album)
    }

    @Test func openSubsonicReleaseTypesTellTheKind() throws {
        func kind(_ types: String) throws -> ReleaseKind {
            try JSONDecoder().decode(SubsonicAlbum.self, from: Data(#"{"id":"1","name":"A"\#(types)}"#.utf8)).metadata.releaseKind
        }
        #expect(try kind("") == .album)
        #expect(try kind(#","releaseTypes":["Single"]"#) == .single)
        #expect(try kind(#","releaseTypes":["Album","Live"]"#) == .live)
        #expect(try kind(#","releaseTypes":["album","compilation"]"#) == .album)
    }
}
