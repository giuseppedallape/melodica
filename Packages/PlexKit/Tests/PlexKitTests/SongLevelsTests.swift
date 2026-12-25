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
        let levels = try await SongLevels.listen(to: QuietInTheMiddle(), duration: 10, points: 10)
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
        let levels = try await SongLevels.listen(to: QuietInTheMiddle(), duration: 10.4, points: 100)
        #expect(levels.last! > -4)
    }
}
