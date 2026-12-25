import Foundation
import Testing
@testable import PlexKit

@Suite struct LyricsTests {
    @Test func parsesTimedLRC() {
        let lrc = """
        [au:Someone]
        [by:Lyrics © Publisher]

        [00:05.09]There's a fire starting in my heart
        [00:09.40]Reaching a fever pitch
        [00:42.37]
        [00:42.37]
        [00:50.00][01:30.50]Chorus line
        """
        let lyrics = Lyrics.parse(lrc, timed: true)
        #expect(lyrics.isTimed)
        #expect(lyrics.credits == "Lyrics © Publisher")
        #expect(lyrics.lines.map(\.text) == [
            "There's a fire starting in my heart", "Reaching a fever pitch", "", "Chorus line", "Chorus line",
        ])
        #expect(lyrics.lines[0].time == 5.09)
        #expect(lyrics.lines[4].time == 90.5)
        #expect(lyrics.lineIndex(at: 3) == nil)
        #expect(lyrics.lineIndex(at: 10) == 1)
        #expect(lyrics.lineIndex(at: 60) == 3)
    }

    @Test func parsesPlainText() {
        let lyrics = Lyrics.parse("\nFirst line\n\nSecond line\n\n", timed: false)
        #expect(!lyrics.isTimed)
        #expect(lyrics.lines.map(\.text) == ["First line", "", "Second line"])
        #expect(lyrics.lineIndex(at: 10) == nil)
    }

    @Test func keepsLyricsOnDisk() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { LyricsStore.clear(root: root) }
        func track(_ key: String, _ title: String) throws -> PlexMetadata {
            try JSONDecoder().decode(PlexMetadata.self, from: Data(#"{"ratingKey":"\#(key)","type":"track","title":"\#(title)"}"#.utf8))
        }
        let lyrics = Lyrics.parse("[00:01.50]One\n[00:03.00]Two", timed: true)
        let store = LyricsStore(serverID: "http://a/b", root: root)
        await store.write(lyrics, for: try track("a/1", "Song"))

        #expect(await store.read(for: try track("a/1", "Song")) == lyrics)
        // The same key for another song, another key, another server.
        #expect(await store.read(for: try track("a/1", "Other")) == nil)
        #expect(await store.read(for: try track("a_1", "Song")) == nil)
        #expect(await LyricsStore(serverID: "http://a_b", root: root).read(for: try track("a/1", "Song")) == nil)

        // Translations sit beside the lyrics, one file per language.
        await store.writeTranslations(["One": "Uno"], of: "a/1", into: "it")
        #expect(await store.readTranslations(of: "a/1", into: "it") == ["One": "Uno"])
        #expect(await store.readTranslations(of: "a/1", into: "fr").isEmpty)
        #expect(await store.readTranslations(of: "a/2", into: "it").isEmpty)
        #expect(await store.read(for: try track("a/1", "Song")) == lyrics)

        LyricsStore.clear(root: root)
        #expect(await store.read(for: try track("a/1", "Song")) == nil)
        #expect(await store.readTranslations(of: "a/1", into: "it").isEmpty)
    }
}
