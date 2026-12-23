import AVFoundation
import Foundation
import Testing
@testable import PlexKit

/// The curve's arithmetic.
@Suite struct EqualizerCurveTests {
    @Test func staysWithinItsBandsAndRange() {
        #expect(EqualizerCurve([20, -20, .nan]).gains == [12, -12] + Array(repeating: 0, count: 8))
        #expect(EqualizerCurve(Array(repeating: 1, count: 14)).gains.count == 10)
        #expect(EqualizerCurve().isFlat)
    }

    @Test func aFlatCurveChangesNothing() {
        let filters = EqualizerCurve.flat.filters()
        #expect(!EqualizerFilters.points(50).contains { filters.response(at: $0) != 0 })
        #expect(filters.headroom == 0)
    }

    /// The sound goes through every point set, whatever its neighbours do.
    @Test(arguments: [44100.0, 48000, 96000, 192000]) func passesThroughEveryBand(rate: Double) {
        let zigzag = EqualizerCurve([6, -6, 6, -6, 6, -6, 6, -6, 6, -6])
        let allUp = EqualizerCurve(Array(repeating: 12, count: 10))
        for curve in EqualizerPreset.allCases.map(\.curve) + [zigzag, allUp] {
            let filters = curve.filters(sampleRate: rate)
            for (frequency, gain) in zip(EqualizerCurve.frequencies, curve.gains) {
                #expect(abs(filters.response(at: frequency) - gain) < 0.05)
            }
        }
    }

    @Test func aBandLeavesTheRestAlone() {
        var curve = EqualizerCurve()
        curve[5] = 6
        let filters = curve.filters()
        #expect(abs(filters.response(at: 1000) - 6) < 0.01)
        #expect(abs(filters.response(at: 500)) < 0.01)
        #expect(abs(filters.response(at: 60)) < 0.3)
        #expect(abs(filters.headroom + 6) < 0.1)
    }

    @Test func cutsNeedNoHeadroom() {
        #expect(EqualizerCurve([-6, -5, -3, -1]).filters().headroom > -0.5)
    }

    @Test func headroomCoversTheHighestPoint() {
        for preset in EqualizerPreset.allCases {
            let filters = preset.curve.filters()
            let peak = EqualizerFilters.points(1000).map(filters.response).max()!
            #expect(peak + filters.headroom < 0.1, "\(preset)")
        }
    }

    /// A file without a 16 kHz band leaves its filter out.
    @Test func skipsBandsTheFileCannotHold() {
        let filters = EqualizerCurve(Array(repeating: 6, count: 10)).filters(sampleRate: 22050)
        #expect(filters.gains[9] == 0)
        #expect(!filters.gains.contains { !$0.isFinite })
    }

    @Test func survivesBeingSaved() throws {
        let curve = EqualizerPreset.rock.curve
        let data = try JSONEncoder().encode(curve)
        #expect(try JSONDecoder().decode(EqualizerCurve.self, from: data) == curve)
        // A shorter list (another version's bands) still reads.
        #expect(try JSONDecoder().decode(EqualizerCurve.self, from: Data("[3]".utf8)).gains[0] == 3)
    }
}

/// The engine with the equalizer in it, played offline and measured.
@MainActor
@Suite(.serialized) struct EqualizerEngineTests {
    /// A steady tone, a few seconds long.
    actor Tone: AudioTrackSource {
        let format: AVAudioFormat
        private let frequency: Double
        private let level: Float
        private var frame = 0

        init(_ frequency: Double, rate: Double, channels: AVAudioChannelCount, level: Float) {
            self.frequency = frequency
            self.level = level
            format = if channels > 2 {
                AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false,
                              channelLayout: AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_MPEG_5_1_A)!)
            } else {
                AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
            }
        }

        func seek(to seconds: TimeInterval) { frame = Int(seconds * format.sampleRate) }

        func next() -> PCMChunk? {
            let count = Int(format.sampleRate / 4)
            guard frame < Int(format.sampleRate * 4) else { return nil }
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for i in 0..<count {
                let value = level * Float(sin(2 * .pi * frequency * Double(frame + i) / format.sampleRate))
                for channel in 0..<Int(format.channelCount) { buffer.floatChannelData![channel][i] = value }
            }
            frame += count
            return PCMChunk(buffer: buffer)
        }
    }

    func player(_ frequency: Double, rate: Double = 44100, channels: AVAudioChannelCount = 2, level: Float = 0.1) -> AudioEnginePlayer {
        let player = AudioEnginePlayer(offlineFormat: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!)
        player.load(.init(id: UUID()) { Tone(frequency, rate: rate, channels: channels, level: level) })
        return player
    }

    func render(_ player: AudioEnginePlayer, frames: Int) async throws -> [Float] {
        var output: [Float] = []
        while output.count < frames {
            for _ in 0..<500 where player.isBuffering { try await Task.sleep(for: .milliseconds(5)) }
            try await Task.sleep(for: .milliseconds(2))
            let buffer = try #require(try player.renderOffline(AVAudioFrameCount(min(2048, frames - output.count))))
            output += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        }
        return output
    }

    /// The tone's level in dB, from what's left once the filters have settled.
    func level(_ samples: [Float]) -> Double {
        let settled = samples.suffix(samples.count / 2)
        let power = settled.reduce(0) { $0 + Double($1) * Double($1) } / Double(settled.count)
        return 10 * log10(power)
    }

    /// What comes out is what the curve on screen says, headroom included.
    @Test(arguments: [40.0, 125, 700, 1000, 3000, 8000, 14000])
    func playsTheCurveItShows(frequency: Double) async throws {
        let curve = EqualizerPreset.rock.curve
        let filters = curve.filters()
        let plain = player(frequency)
        plain.play()
        let before = level(try await render(plain, frames: 22050))

        let equalized = player(frequency)
        equalized.equalizer = curve
        equalized.play()
        let after = level(try await render(equalized, frames: 22050))
        #expect(abs((after - before) - (filters.response(at: frequency) + filters.headroom)) < 0.3)
    }

    @Test func offOrFlatLeavesEverySampleAlone() async throws {
        let plain = player(997)
        plain.play()
        let reference = try await render(plain, frames: 20000)
        let flat = player(997)
        flat.equalizer = .flat
        #expect(!flat.isEqualizing)
        flat.play()
        #expect(try await render(flat, frames: 20000) == reference)
    }

    /// Turned on and off again while playing, the samples are the file's once more.
    @Test func turningItOffWhilePlayingRestoresTheFile() async throws {
        let plain = player(500)
        plain.play()
        let reference = try await render(plain, frames: 60000)

        let live = player(500)
        live.play()
        var output = try await render(live, frames: 15000)
        live.equalizer = EqualizerCurve([0, 0, 0, 0, 9])
        #expect(live.isEqualizing)
        try await Task.sleep(for: .milliseconds(400))
        output += try await render(live, frames: 15000)
        #expect(output != Array(reference.prefix(30000)))
        live.equalizer = nil
        try await Task.sleep(for: .milliseconds(400))
        output += try await render(live, frames: 30000)
        #expect(Array(output.suffix(20000)) == Array(reference.suffix(20000)))
    }

    /// No click when a band moves: no step between samples larger than the tone's own.
    @Test func changesGlide() async throws {
        let live = player(200, level: 0.3)
        live.play()
        var output = try await render(live, frames: 8192)
        live.equalizer = EqualizerPreset.bassBoost.curve
        for _ in 0..<40 {
            output += try await render(live, frames: 441)
            try await Task.sleep(for: .milliseconds(4))
        }
        let steps = zip(output, output.dropFirst()).map { abs($1 - $0) }
        let largest = 0.3 * 2 * Float.pi * 200 / 44100
        #expect(steps.max()! < largest * 1.6)
    }

    /// Loud music through a boost still fits.
    @Test func aBoostNeverClips() async throws {
        for (preset, frequency) in [(EqualizerPreset.bassBoost, 45.0), (.trebleBoost, 12000), (.spoken, 2000)] {
            let loud = player(frequency, level: 1)
            loud.equalizer = preset.curve
            loud.play()
            let output = try await render(loud, frames: 30000)
            #expect(output.suffix(15000).map(abs).max()! <= 1.02, "\(preset)")
        }
    }

    /// Every format a library can hold goes through it.
    @Test(arguments: [(22050.0, 2 as AVAudioChannelCount), (44100, 1), (48000, 6), (96000, 2), (192000, 2)])
    func playsEveryFormat(rate: Double, channels: AVAudioChannelCount) async throws {
        let live = player(1000, rate: rate, channels: channels)
        live.equalizer = EqualizerPreset.vocals.curve
        live.play()
        #expect(level(try await render(live, frames: 20000)) > -40)
    }

    /// A queue mixing CD and hi-res files keeps going, equalized all along.
    @Test func followsASongAtAnotherRate() async throws {
        let live = AudioEnginePlayer(offlineFormat: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!)
        var curve = EqualizerCurve()
        curve[5] = -12
        live.equalizer = curve
        var advanced = 0
        var finished = false
        live.onAdvance = { _ in advanced += 1 }
        live.onFinish = { finished = true }
        live.load(.init(id: UUID()) { Tone(1000, rate: 44100, channels: 2, level: 0.5) }, at: 3,
                  next: .init(id: UUID()) { Tone(1000, rate: 96000, channels: 2, level: 0.5) })
        live.play()
        var output: [Float] = []
        for _ in 0..<900 where !finished {
            output += try await render(live, frames: 441)
            live.checkProgress()
        }
        #expect(advanced == 1)
        #expect(finished)
        // The tone's own -9 dB, moved by the curve: the same in both songs.
        let expected = -9.03 - 12 + curve.filters().headroom
        let first = level(Array(output[22050..<39690]))
        let second = level(Array(output.suffix(110_000).prefix(60000)))
        #expect(abs(first - expected) < 0.4)
        #expect(abs(second - expected) < 0.4)
    }
}
