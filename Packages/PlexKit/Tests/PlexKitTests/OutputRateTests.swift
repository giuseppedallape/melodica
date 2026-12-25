import AVFoundation
import Foundation
import Testing
@testable import PlexKit

@Suite struct OutputRateTests {
    @Test func asksForWhatGetsThrough() {
        #expect(OutputRate.target(for: 192_000, limit: 48_000) == 48_000)
        #expect(OutputRate.target(for: 96_000, limit: 48_000) == 48_000)
        #expect(OutputRate.target(for: 192_000, limit: 96_000) == 96_000)
        // Its own family.
        #expect(OutputRate.target(for: 88_200, limit: 48_000) == 44_100)
        #expect(OutputRate.target(for: 176_400, limit: 96_000) == 88_200)
        #expect(OutputRate.target(for: 96_000, limit: 44_100) == 44_100)
    }

    @Test func leavesTheRestAlone() {
        #expect(OutputRate.target(for: 192_000, limit: nil) == nil)
        #expect(OutputRate.target(for: 96_000, limit: 96_000) == nil)
        #expect(OutputRate.target(for: 96_000, limit: 192_000) == nil)
        #expect(OutputRate.target(for: 44_100, limit: 48_000) == nil)
        #expect(OutputRate.target(for: 48_000, limit: 44_100) == nil)
        // A phone call over Bluetooth.
        #expect(OutputRate.target(for: 96_000, limit: 16_000) == 44_100)
    }

    /// A FLAC as a transcoder sends it, its length unknown, sample for sample.
    /// At 48 kHz the last block is a whole one, at 44.1 it isn't.
    @Test(arguments: [44100.0, 48000]) func decodesAFLACStreamExactly(rate: Double) async throws {
        let file = try FLACTests.makeFile(rate: rate, bits: 24, variant: 5)
        let reference = try FLACTests.reference(file)
        var bytes = try Data(contentsOf: file)
        // STREAMINFO's total samples: the low half of byte 21, and the four after it.
        bytes[21] &= 0xF0
        for i in 22...25 { bytes[i] = 0 }
        let spool = try SpooledDownload()
        let source = ProgressiveTrackSource(fileType: kAudioFileFLACType) { _ in
            AsyncThrowingStream { try await spool.next() }
        }
        let feeding = Task { [bytes] in
            for start in stride(from: 0, to: bytes.count, by: 50_000) {
                try await spool.append(bytes.subdata(in: start..<min(start + 50_000, bytes.count)))
                try await Task.sleep(for: .milliseconds(1))
            }
            await spool.finish()
        }
        #expect(try await source.openedFormat()?.sampleRate == rate)
        var samples: [Float] = []
        while let chunk = try await source.next() {
            samples.append(contentsOf: UnsafeBufferPointer(start: chunk.buffer.floatChannelData![0], count: chunk.frames))
        }
        try await feeding.value
        // To the last one: a gapless album has no room for a missing block.
        #expect(samples.count == Int(reference.frameLength))
        #expect(samples == Array(UnsafeBufferPointer(start: reference.floatChannelData![0], count: Int(reference.frameLength))))
    }

    @Test func passesOnABrokenDownload() async throws {
        let spool = try SpooledDownload()
        try await spool.append(Data([1, 2, 3]))
        await spool.finish(URLError(.networkConnectionLost))
        #expect(try await spool.next() == Data([1, 2, 3]))
        await #expect(throws: URLError.self) { try await spool.next() }
    }
}
