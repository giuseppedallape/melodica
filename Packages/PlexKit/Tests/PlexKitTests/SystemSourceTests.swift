import AVFoundation
import Foundation
import Testing
@testable import PlexKit

/// Files read by the system from bytes that may be far away, against `AVAudioFile` on disk.
@Suite(.serialized) struct SystemSourceTests {
    struct Format: Sendable, CustomTestStringConvertible {
        let name: String, id: AudioFormatID, bits: Int, rate: Double
        var testDescription: String { "\(name) \(bits)/\(Int(rate))" }
    }

    static let formats = [
        Format(name: "m4a", id: kAudioFormatAppleLossless, bits: 16, rate: 44100),
        Format(name: "m4a", id: kAudioFormatAppleLossless, bits: 24, rate: 96000),
        Format(name: "wav", id: kAudioFormatLinearPCM, bits: 24, rate: 48000),
        Format(name: "aiff", id: kAudioFormatLinearPCM, bits: 16, rate: 44100),
        Format(name: "m4a", id: kAudioFormatMPEG4AAC, bits: 0, rate: 44100),
        Format(name: "aac", id: kAudioFormatMPEG4AAC, bits: 0, rate: 44100),
    ]

    private static func makeFile(_ format: Format) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "orfea-system-\(UUID().uuidString).\(format.name)")
        let audio = try FLACTests.reference(FLACTests.makeFile(rate: format.rate, bits: 24, variant: 7))
        var settings: [String: Any] = [AVFormatIDKey: format.id, AVSampleRateKey: format.rate, AVNumberOfChannelsKey: 2]
        if format.id == kAudioFormatAppleLossless { settings[AVEncoderBitDepthHintKey] = format.bits }
        if format.id == kAudioFormatLinearPCM {
            settings[AVLinearPCMBitDepthKey] = format.bits
            settings[AVLinearPCMIsBigEndianKey] = format.name == "aiff"
            settings[AVLinearPCMIsFloatKey] = false
        }
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: audio)
        file.close()
        return url
    }

    @Test(arguments: formats) func decodesEverySample(_ format: Format) async throws {
        let url = try Self.makeFile(format)
        defer { try? FileManager.default.removeItem(at: url) }
        let reference = try FLACTests.reference(url)
        let source = try await SystemTrackSource(FileByteSource(url: url), container: format.name)
        #expect(await source.format.sampleRate == format.rate)
        var position = 0
        while let chunk = try await source.next() {
            try FLACTests.expectSame(chunk.buffer, reference, at: position)
            position += chunk.frames
        }
        #expect(position == Int(reference.frameLength))

        // Back, forward, and to the very end.
        for seconds in [7.25, 1.5, 11.9] {
            try await source.seek(to: seconds)
            let chunk = try #require(try await source.next())
            // A lossy decoder starting in the middle settles over its first blocks.
            if format.bits > 0 { try FLACTests.expectSame(chunk.buffer, reference, at: Int((seconds * format.rate).rounded())) }
        }
    }

    @Test func saysWhatItCannotRead() async throws {
        await #expect(throws: SystemTrackSource.Unreadable.self) {
            _ = try await SystemTrackSource(Bytes { range in Data(repeating: 7, count: range.count) })
        }
    }

    /// A lost connection isn't the end of the song, nor a format it can't read.
    @Test func passesOnLostConnections() async throws {
        let url = try Self.makeFile(Self.formats[2])
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileByteSource(url: url)
        let source = try await SystemTrackSource(Bytes(size: file.length()) { range in
            if range.upperBound > 1_000_000 { throw URLError(.networkConnectionLost) }
            return try await file.read(range)
        }, container: "wav")
        await #expect(throws: URLError.self) { while try await source.next() != nil {} }
    }

    /// Skipping a song whose bytes don't come mustn't wait for them.
    @Test func letsGoWhenCancelled() async throws {
        let opening = Task {
            _ = try await SystemTrackSource(Bytes { _ in try? await Task.sleep(for: .seconds(20)); return Data() }, container: "wav")
        }
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        opening.cancel()
        await #expect(throws: CancellationError.self) { try await opening.value }
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    private struct Bytes: ByteSource {
        var size: Int64 = 1_000_000
        let answer: @Sendable (Range<Int64>) async throws -> Data
        func length() async throws -> Int64 { size }
        func read(_ range: Range<Int64>) async throws -> Data { try await answer(range) }
    }

    @Test func tellsALACFromAACOnSubsonic() throws {
        func quality(_ extra: String) throws -> AudioQuality? {
            try JSONDecoder().decode(SubsonicSong.self, from: Data(#"{"id":"1","title":"T","suffix":"m4a"\#(extra)}"#.utf8)).metadata.audioQuality
        }
        #expect(try quality(#","bitDepth":24,"samplingRate":96000"#)?.isHiRes == true)
        #expect(try quality(#","bitDepth":0"#)?.isLossless == false)
        #expect(AudioQuality(codec: "pcm_s24le", bitDepth: 24, sampleRate: 48000).isLossless)
    }
}
