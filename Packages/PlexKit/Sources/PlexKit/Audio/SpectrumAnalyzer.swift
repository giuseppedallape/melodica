#if !os(watchOS)
import Accelerate
import AVFoundation

/// Turns blocks of audio into a few frequency bands (0…1 each), spaced like hearing is:
/// as many bands for the bass as for the treble. For visualizers; not a meter.
///
/// Not tied to any thread: the engine calls it from its audio tap.
public final class SpectrumAnalyzer: @unchecked Sendable {
    public let bandCount: Int
    let size: Int
    private let setup: vDSP_DFT_Setup?
    private let window: [Float]
    /// Silence and full scale, in dB, mapped to 0 and 1.
    private let floor: Float = -72
    private let ceiling: Float = -12

    public init(bandCount: Int, size: Int = 2048) {
        self.bandCount = bandCount
        self.size = size
        setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD)
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    }

    deinit {
        if let setup { vDSP_DFT_DestroySetup(setup) }
    }

    /// The bands of one block of mono samples at `sampleRate`. Shorter blocks are padded.
    public func bands(of samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> [Float] {
        guard let setup, sampleRate > 0 else { return Array(repeating: 0, count: bandCount) }
        var real = [Float](repeating: 0, count: size)
        let count = min(samples.count, size)
        for i in 0..<count { real[i] = samples[i] * window[i] }
        let imaginary = [Float](repeating: 0, count: size)
        var outReal = [Float](repeating: 0, count: size)
        var outImaginary = [Float](repeating: 0, count: size)
        vDSP_DFT_Execute(setup, real, imaginary, &outReal, &outImaginary)

        // Magnitude of each bin up to Nyquist, scaled so a full-scale sine reads 0 dB.
        let half = size / 2
        var magnitudes = [Float](repeating: 0, count: half)
        let scale = 4 / Float(size)
        for i in 0..<half {
            let re = outReal[i], im = outImaginary[i]
            magnitudes[i] = (re * re + im * im).squareRoot() * scale
        }

        let binWidth = sampleRate / Double(size)
        return Self.edges(bandCount: bandCount, sampleRate: sampleRate).map { range in
            let low = max(Int(range.lowerBound / binWidth), 1)
            let high = min(max(Int(range.upperBound / binWidth), low + 1), half)
            guard low < high else { return 0 }
            // The loudest bin, so a single note lights its band fully.
            let peak = magnitudes[low..<high].max() ?? 0
            let decibels = 20 * log10(max(peak, 1e-7))
            return min(max((decibels - floor) / (ceiling - floor), 0), 1)
        }
    }

    /// Band limits in Hz, logarithmic from 40 Hz to 16 kHz (or just under Nyquist).
    static func edges(bandCount: Int, sampleRate: Double) -> [ClosedRange<Double>] {
        let low = 40.0, high = min(16_000, sampleRate / 2 * 0.95)
        let ratio = pow(high / low, 1 / Double(bandCount))
        return (0..<bandCount).map { band in
            let start = low * pow(ratio, Double(band))
            return start...(start * ratio)
        }
    }
}

extension AudioEnginePlayer {
    /// Calls `handler` with the bands of what's playing, about 20 times a second, from
    /// a background thread; `nil` stops it. Measured after the volume, like hearing it.
    public func observeSpectrum(bands: Int, _ handler: (@Sendable ([Float]) -> Void)?) {
        let mixer = mixerForTaps
        mixer.removeTap(onBus: 0)
        guard let handler else { return }
        let analyzer = SpectrumAnalyzer(bandCount: bands)
        let size = AVAudioFrameCount(analyzer.size)
        mixer.installTap(onBus: 0, bufferSize: size, format: nil, block: Self.spectrumTap(analyzer, handler))
    }

    /// The tap runs on Core Audio's realtime thread: built outside the main actor so
    /// the closure doesn't inherit its isolation (Swift would trap checking it there).
    nonisolated private static func spectrumTap(_ analyzer: SpectrumAnalyzer, _ handler: @escaping @Sendable ([Float]) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let frames = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)
            // Left and right together.
            var mono = [Float](repeating: 0, count: frames)
            for channel in 0..<channelCount {
                vDSP.add(mono, UnsafeBufferPointer(start: channels[channel], count: frames), result: &mono)
            }
            vDSP.multiply(1 / Float(max(channelCount, 1)), mono, result: &mono)
            let bands = mono.withUnsafeBufferPointer { analyzer.bands(of: $0, sampleRate: buffer.format.sampleRate) }
            handler(bands)
        }
    }
}
#endif
