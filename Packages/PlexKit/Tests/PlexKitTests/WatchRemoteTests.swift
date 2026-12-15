import Foundation
import Testing
@testable import PlexKit

struct WatchRemoteTests {
    private func track(_ key: String, seconds: Int = 200) throws -> PlexMetadata {
        let json = #"{"ratingKey":"\#(key)","key":"/library/metadata/\#(key)","type":"track","title":"Song \#(key)","duration":\#(seconds * 1000)}"#
        return try JSONDecoder().decode(PlexMetadata.self, from: Data(json.utf8))
    }

    @Test func windowKeepsSongsAroundTheCurrentOne() throws {
        let tracks = try (0..<100).map { try track(String($0)) }
        let window = RemotePlaybackState.window(of: tracks, around: 50, before: 3, after: 30)
        #expect(window.offset == 47)
        #expect(window.tracks.count == 34)
        let state = RemotePlaybackState(serverID: "s", queue: window.tracks, queueOffset: window.offset,
                                        index: 50, isPlaying: false, position: 10)
        #expect(state.current?.ratingKey == "50")
    }

    @Test func positionMovesOnlyWhilePlaying() throws {
        let start = Date(timeIntervalSince1970: 1000)
        var state = RemotePlaybackState(serverID: nil, queue: [try track("1", seconds: 100)], queueOffset: 0,
                                        index: 0, isPlaying: true, position: 10, date: start)
        #expect(state.position(at: start.addingTimeInterval(5)) == 15)
        // Never past the end of the song.
        #expect(state.position(at: start.addingTimeInterval(500)) == 100)
        state.isPlaying = false
        #expect(state.position(at: start.addingTimeInterval(5)) == 10)
    }

    @Test func messagesRoundTrip() throws {
        let command = RemoteCommand(.play(keys: ["1", "2"], source: .album("9"), start: 1, shuffled: false, position: 12),
                                    serverID: "server")
        guard case .command(let decoded) = WatchRemoteMessage.decode(try #require(WatchRemoteMessage.command(command).encoded()))
        else { Issue.record("Not a command"); return }
        #expect(decoded == command)
        guard case .failure(.otherServer) = WatchRemoteMessage.decode(try #require(WatchRemoteMessage.failure(.otherServer).encoded()))
        else { Issue.record("Not a failure"); return }
    }
}
