import AVFoundation
import Testing
@testable import PlexKit

struct SongLevelsTests {
    /// Ten seconds at 1 kHz: full scale but for the third and fourth, a tenth of it, in
    /// buffers that don't line up with the points.
    private actor QuietInTheMiddle: AudioTrackSource {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        private var frame = 0

        func seek(to seconds: TimeInterval) async throws { frame = Int(seconds * 44_100) }

        func next() async throws -> PCMChunk? {
            let count = min(17_001, 441_000 - frame)
            guard count > 0 else { return nil }
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for i in 0..<count {
                let amplitude: Float = (88_200..<176_400).contains(frame + i) ? 0.1 : 1
                let value = amplitude * Float(sin(2 * .pi * 1000 * Double(frame + i) / 44_100))
                buffer.floatChannelData![0][i] = value
                buffer.floatChannelData![1][i] = value
            }
            frame += count
            return PCMChunk(buffer: buffer)
        }
    }

    @Test func hearsHowLoudAndWhen() async throws {
        let heard = try await SongLevels.listen(to: QuietInTheMiddle(), duration: 10, points: 10)
        let levels = heard.points
        #expect(levels.count == 10)
        // A sine is 3 dB below its peak; a tenth is 20 dB less.
        for (second, level) in levels.enumerated() {
            #expect(abs(level - (second == 2 || second == 3 ? -23.01 : -3.01)) < 0.05, "second \(second): \(level)")
        }
    }

    @Test func refusesASongCutShort() async throws {
        await #expect(throws: SongPrint.PrintError.incomplete) {
            try await SongLevels.listen(to: QuietInTheMiddle(), duration: 20)
        }
        // A length rounded up isn't one.
        let levels = try await SongLevels.listen(to: QuietInTheMiddle(), duration: 10.4, points: 100).points
        #expect(levels.last! > -4)
    }

    /// What ffmpeg's ebur128 says of the same sound: a stereo sine at 1 kHz, full scale, is
    /// 0 LUFS (-3 dB a channel, two of them), and the quiet part is left out.
    @Test func measuresLoudnessAsTheStandardSays() async throws {
        let heard = try await SongLevels.listen(to: QuietInTheMiddle(), duration: 10)
        #expect(abs(try #require(heard.loudness) - 0) < 0.3)
        #expect(abs(heard.peak - 1) < 0.001)
    }

    @Test func anAlbumKeepsItsBalance() throws {
        let loud = SongLevels(points: [], loudness: -10, weight: 2000, peak: 0.9)
        let soft = SongLevels(points: [], loudness: -14, weight: 2000, peak: 0.5)
        let intro = SongLevels(points: [], loudness: -35, weight: 600, peak: 0.1)
        let album = [intro, loud, soft]
        // The intro is too quiet to count: the mean energy of -10 and -14.
        let whole = 10 * log10((pow(10, -1) + pow(10, -1.4)) / 2)
        for song in album {
            #expect(abs(try #require(song.trackLoudness(in: album)).gainDB(albumMode: true) - (-16 - whole)) < 0.001)
        }
        #expect(abs(try #require(soft.trackLoudness()).gainDB(albumMode: true) - -2) < 0.001)
        // Never past full scale.
        #expect(try #require(intro.trackLoudness()).gainDB(albumMode: false) < 19.5)
        #expect(SongLevels(points: [], loudness: nil, weight: 0, peak: 0).trackLoudness() == nil)
    }

    @Test func readsABiography() {
        let html = "Air are a &quot;French&quot; duo.<br>Rock &amp; more.  <a target='_blank' href=\"https://www.last.fm/music/Air\">Read more on Last.fm</a>"
        #expect(SubsonicArtist.plain(html) == "Air are a \"French\" duo.\nRock & more.")
    }
}
