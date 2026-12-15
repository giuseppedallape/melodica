import Foundation
import Testing
@testable import PlexKit

/// The listening history kept on the device for Jellyfin and Subsonic.
struct LocalHistoryTests {
    private func track(_ id: String, seconds: Int) -> PlexMetadata {
        PlexMetadata(ratingKey: id, type: "track", title: id, parentRatingKey: "al-\(id)",
                     grandparentRatingKey: "ar-\(id)", duration: seconds * 1000)
    }

    private func heard(_ counter: inout PlayCounter, _ track: PlexMetadata, at position: TimeInterval) -> Bool {
        counter.heard(track, at: position)
    }

    @Test func countsHalfASongOrFourMinutesOnce() {
        var counter = PlayCounter()
        let short = track("a", seconds: 200)
        #expect(!heard(&counter, short, at: 60))
        #expect(heard(&counter, short, at: 100))
        #expect(!heard(&counter, short, at: 150))
        // A long song counts after four minutes.
        let long = track("b", seconds: 1200)
        #expect(!heard(&counter, long, at: 200))
        #expect(heard(&counter, long, at: 240))
        // Repeat one: played again from the start.
        #expect(!heard(&counter, long, at: 1))
        #expect(heard(&counter, long, at: 250))
    }

    @Test func keepsPlaysPerServerNewestFirst() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = LocalPlayHistory(folder: folder)
        let day: TimeInterval = 86_400
        let now = Date.now
        let old = LocalPlay(track("1", seconds: 200), at: now - 40 * day)
        let recent = LocalPlay(track("2", seconds: 200), at: now - 2 * day)
        await history.record([recent, old], server: "jellyfin-x")
        await history.record([recent], server: "jellyfin-x") // Same play again: ignored.
        await history.record([LocalPlay(track("3", seconds: 200))], server: "subsonic-y")

        let month = await history.plays(server: "jellyfin-x", since: now - 30 * day, limit: 100)
        #expect(month.map(\.ratingKey) == ["2"])
        #expect(month.first?.albumKey == "al-2" && month.first?.artistKey == "ar-2")
        let all = await history.plays(server: "jellyfin-x", since: .distantPast, limit: 100)
        #expect(all.map(\.ratingKey) == ["2", "1"])

        // From disk, in a new instance.
        let reopened = LocalPlayHistory(folder: folder)
        #expect(await reopened.count(server: "jellyfin-x") == 2)
        #expect(await reopened.count(server: "subsonic-y") == 1)
    }
}
