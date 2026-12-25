#if !os(watchOS)
import Accelerate
import AVFoundation

/// How loud a song is along its length, for servers that don't say.
public enum SongLevels {
    /// Listens to `source` from start to end, as fast as it can be read.
    ///
    /// - Returns: `points` levels in dB (-70…0) over `duration`. Throws `incomplete` when the
    ///   audio ends well before: a conversion cut short looks like a song that ends early.
    @concurrent
    public static func listen(to source: any AudioTrackSource, duration: TimeInterval, points: Int = 160) async throws -> [Double] {
        guard duration > 0, points > 0 else { throw SongPrint.PrintError.empty }
        var energy = [Double](repeating: 0, count: points)
        var counts = [Int](repeating: 0, count: points)
        var frame = 0
        var rate = 0.0

        while let chunk = try await source.next() {
            try Task.checkCancellation()
            guard let channels = chunk.buffer.floatChannelData, chunk.frames > 0 else { continue }
            rate = chunk.buffer.format.sampleRate
            let perPoint = duration * rate / Double(points)
            var start = 0
            while start < chunk.frames {
                let point = min(Int(Double(frame + start) / perPoint), points - 1)
                // Up to where the next point begins; the last one takes whatever is left.
                let boundary = point == points - 1 ? chunk.frames : Int((Double(point + 1) * perPoint).rounded(.up)) - frame
                let end = min(max(boundary, start + 1), chunk.frames)
                for channel in 0..<Int(chunk.buffer.format.channelCount) {
                    let samples = UnsafeBufferPointer(start: channels[channel] + start, count: end - start)
                    energy[point] += Double(vDSP.sumOfSquares(samples))
                    counts[point] += samples.count
                }
                start = end
            }
            frame += chunk.frames
        }
        guard rate > 0 else { throw SongPrint.PrintError.empty }
        if Double(frame) / rate < duration * 0.95 { throw SongPrint.PrintError.incomplete }

        var last = -70.0
        return zip(energy, counts).map { energy, count in
            // Nothing there: the server rounds a song's length up.
            if count > 0 { last = max(10 * log10(max(energy / Double(count), 1e-7)), -70) }
            return last
        }
    }
}
#endif
