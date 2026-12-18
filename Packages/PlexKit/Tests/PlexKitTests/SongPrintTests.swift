import AVFoundation
import Testing
@testable import PlexKit

struct SongPrintTests {
    /// A low tone for the first half, a high one for the second.
    private actor TwoTones: AudioTrackSource {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        private var frame = 0
        private let total = 44_100 * 8

        func seek(to seconds: TimeInterval) async throws { frame = Int(seconds * 44_100) }

        func next() async throws -> PCMChunk? {
            guard frame < total else { return nil }
            let count = min(22_050, total - frame)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for i in 0..<count {
                let hertz = frame + i < total / 2 ? 110.0 : 5_000.0
                let value = Float(sin(2 * .pi * hertz * Double(frame + i) / 44_100)) * 0.5
                buffer.floatChannelData![0][i] = value
                buffer.floatChannelData![1][i] = value
            }
            frame += count
            return PCMChunk(buffer: buffer)
        }
    }

    @Test func hearsWhatPlaysAndWhen() async throws {
        let print = try await SongPrint.listen(to: TwoTones(), duration: 8, columns: 16, bands: 32)
        func loudest(_ column: Int) -> Int { (0..<32).max { print[column, $0] < print[column, $1] }! }
        let edges = SpectrumAnalyzer.edges(bandCount: 32, sampleRate: 44_100)
        #expect(edges[loudest(3)].contains(110))
        #expect(edges[loudest(12)].contains(5_000))
        #expect(print.values.count == 16 * 32)
    }

    @Test func refusesASongCutShort() async throws {
        await #expect(throws: SongPrint.PrintError.incomplete) {
            try await SongPrint.listen(to: TwoTones(), duration: 16, columns: 16, bands: 32, requiresWhole: true)
        }
        _ = try await SongPrint.listen(to: TwoTones(), duration: 8, columns: 16, bands: 32, requiresWhole: true)
    }
}
