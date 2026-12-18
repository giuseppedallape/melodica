#if !os(watchOS)
import Accelerate
import AVFoundation

/// A whole song's spectrogram, small enough to keep: how loud each frequency band is
/// along its length. For pictures of a song, not for measuring it.
public struct SongPrint: Codable, Sendable, Equatable {
    /// Slices of time, from the start to the end.
    public let columns: Int
    /// Frequency bands in each slice, bass first.
    public let bands: Int
    /// 0…255, one slice after the other.
    public let values: Data

    public init(columns: Int, bands: Int, values: Data) {
        self.columns = columns
        self.bands = bands
        self.values = values
    }

    /// 0…1.
    public subscript(column: Int, band: Int) -> Float {
        Float(values[values.startIndex + column * bands + band]) / 255
    }

    /// Listens to `source` from start to end, as fast as it can be read.
    ///
    /// - Parameters:
    ///   - requiresWhole: throws `incomplete` when the stream ends well before `duration`
    ///     (a conversion cut short looks like a song that ends early).
    ///   - progress: 0…1, called off the main thread, at most once per slice.
    @concurrent
    public static func listen(
        to source: any AudioTrackSource, duration: TimeInterval, columns: Int = 240, bands: Int = 96,
        requiresWhole: Bool = false, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> SongPrint {
        guard duration > 0, columns > 0, bands > 0 else { throw PrintError.empty }
        var sums = [Float](repeating: 0, count: columns * bands)
        var counts = [Int](repeating: 0, count: columns)
        var analyzer: SpectrumAnalyzer?
        var time: TimeInterval = 0
        var lastColumn = -1

        while let chunk = try await source.next() {
            try Task.checkCancellation()
            let buffer = chunk.buffer
            let rate = buffer.format.sampleRate
            // Long enough blocks to tell bass notes apart, whatever the sample rate.
            let spectrum = analyzer ?? SpectrumAnalyzer(bandCount: bands, size: rate > 100_000 ? 16_384 : 8_192)
            analyzer = spectrum
            guard let channels = buffer.floatChannelData, chunk.frames > 0 else { continue }

            var mono = [Float](repeating: 0, count: chunk.frames)
            for channel in 0..<Int(buffer.format.channelCount) {
                vDSP.add(mono, UnsafeBufferPointer(start: channels[channel], count: chunk.frames), result: &mono)
            }
            vDSP.multiply(1 / Float(max(buffer.format.channelCount, 1)), mono, result: &mono)

            mono.withUnsafeBufferPointer { samples in
                var start = 0
                while start < samples.count {
                    let end = min(start + spectrum.size, samples.count)
                    // A leftover too short to say anything would read as a dip.
                    guard end - start >= spectrum.size / 2 || start == 0 else { break }
                    let at = (time + Double(start) / rate) / duration
                    let column = min(Int(at * Double(columns)), columns - 1)
                    let levels = spectrum.bands(of: UnsafeBufferPointer(rebasing: samples[start..<end]), sampleRate: rate)
                    for band in 0..<bands { sums[column * bands + band] += levels[band] }
                    counts[column] += 1
                    start = end
                }
            }
            time += chunk.duration
            let column = min(Int(time / duration * Double(columns)), columns - 1)
            if column != lastColumn {
                lastColumn = column
                progress(min(time / duration, 1))
            }
        }
        guard counts.contains(where: { $0 > 0 }) else { throw PrintError.empty }
        if requiresWhole, time < duration * 0.95 { throw PrintError.incomplete }

        var values = Data(count: columns * bands)
        var last = 0
        for column in 0..<columns {
            // A very short song leaves slices without a block: they repeat the one before.
            if counts[column] > 0 { last = column }
            let count = Float(max(counts[last], 1))
            for band in 0..<bands {
                values[column * bands + band] = UInt8(min(max(sums[last * bands + band] / count, 0), 1) * 255)
            }
        }
        return SongPrint(columns: columns, bands: bands, values: values)
    }

    public enum PrintError: Error { case empty, incomplete }
}
#endif
