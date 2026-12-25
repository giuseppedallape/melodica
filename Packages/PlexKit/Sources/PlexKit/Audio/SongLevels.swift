import Foundation

/// What listening to a song tells, for servers that don't say: how loud it is along its
/// length (the waveform) and as a whole (volume levelling).
public struct SongLevels: Codable, Sendable, Equatable {
    /// dB, -70…0, evenly spread over the song.
    public var points: [Double]
    /// LUFS, as in ITU-R BS.1770; nil when it's silence.
    public var loudness: Double?
    /// How many moments counted for `loudness` (a tenth of a second each): its weight in an album.
    public var weight: Int
    /// The loudest sample, 1 being full scale.
    public var peak: Double

    public init(points: [Double], loudness: Double?, weight: Int, peak: Double) {
        self.points = points
        self.loudness = loudness
        self.weight = weight
        self.peak = peak
    }

    /// For levelling: on its own, or as part of `album` (all its songs), which then keeps the
    /// balance between them.
    public func trackLoudness(in album: [SongLevels]? = nil) -> TrackLoudness? {
        // Measured on a light conversion, which may round the peaks off a little.
        let margin = 1.06
        guard let album, let whole = Self.loudness(of: album) else {
            return loudness.map { TrackLoudness(loudness: $0, gain: 0, peak: peak * margin) }
        }
        let own = loudness ?? whole
        return TrackLoudness(loudness: own, gain: 0, albumGain: own - whole, peak: peak * margin,
                             albumPeak: (album.map(\.peak).max() ?? peak) * margin)
    }

    /// A whole album's loudness: its songs' by their length, without those far quieter than
    /// the rest, as BS.1770 does with moments.
    static func loudness(of album: [SongLevels]) -> Double? {
        func mean(_ songs: [(Double, Int)]) -> Double? {
            let weight = songs.reduce(0) { $0 + $1.1 }
            guard weight > 0 else { return nil }
            return 10 * log10(songs.reduce(0) { $0 + pow(10, $1.0 / 10) * Double($1.1) } / Double(weight))
        }
        let songs = album.compactMap { song in song.loudness.map { ($0, song.weight) } }
        guard let all = mean(songs) else { return nil }
        return mean(songs.filter { $0.0 > all - 10 })
    }
}

#if !os(watchOS)
import Accelerate
import AVFoundation

extension SongLevels {
    /// Listens to `source` from start to end, as fast as it can be read.
    ///
    /// Throws `incomplete` when the audio ends well before `duration`: a conversion cut short
    /// looks like a song that ends early.
    @concurrent
    public static func listen(to source: any AudioTrackSource, duration: TimeInterval, points: Int = 160) async throws -> SongLevels {
        guard duration > 0, points > 0 else { throw SongPrint.PrintError.empty }
        var energy = [Double](repeating: 0, count: points)
        var counts = [Int](repeating: 0, count: points)
        var frame = 0
        var rate = 0.0
        var peak: Float = 0
        var meter: LoudnessMeter?

        while let chunk = try await source.next() {
            try Task.checkCancellation()
            guard let channels = chunk.buffer.floatChannelData, chunk.frames > 0 else { continue }
            rate = chunk.buffer.format.sampleRate
            let channelCount = Int(chunk.buffer.format.channelCount)
            if meter == nil { meter = LoudnessMeter(sampleRate: rate, channels: channelCount) }
            let perPoint = duration * rate / Double(points)
            for channel in 0..<channelCount {
                let samples = UnsafeBufferPointer(start: channels[channel], count: chunk.frames)
                peak = max(peak, vDSP.maximumMagnitude(samples))
                meter?.add(samples, channel: channel)
            }
            meter?.closeMoments()
            var start = 0
            while start < chunk.frames {
                let point = min(Int(Double(frame + start) / perPoint), points - 1)
                // Up to where the next point begins; the last one takes whatever is left.
                let boundary = point == points - 1 ? chunk.frames : Int((Double(point + 1) * perPoint).rounded(.up)) - frame
                let end = min(max(boundary, start + 1), chunk.frames)
                for channel in 0..<channelCount {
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
        let levels = zip(energy, counts).map { energy, count in
            // Nothing there: the server rounds a song's length up.
            if count > 0 { last = max(10 * log10(max(energy / Double(count), 1e-7)), -70) }
            return last
        }
        let whole = meter?.integrated()
        return SongLevels(points: levels, loudness: whole?.loudness, weight: whole?.moments ?? 0, peak: Double(peak))
    }
}

/// Integrated loudness as in ITU-R BS.1770: the sound as the ear weighs it, in moments of
/// 400 ms, leaving out silence and what's far quieter than the rest.
private struct LoudnessMeter {
    private let coefficients: [Double]
    private let hop: Int
    private var filters: [vDSP.Biquad<Double>]
    /// Filtered samples not yet part of a whole tenth of a second, by channel.
    private var pending: [[Double]]
    /// The energy of each tenth of a second, all channels together.
    private var tenths: [Double] = []

    init?(sampleRate: Double, channels: Int) {
        // The standard gives its two filters at 48 kHz: these are the same at any rate.
        func section(_ b: (Double, Double, Double), _ a: (Double, Double, Double)) -> [Double] {
            [b.0 / a.0, b.1 / a.0, b.2 / a.0, a.1 / a.0, a.2 / a.0]
        }
        var k = tan(.pi * 1681.974450955533 / sampleRate)
        var q = 0.7071752369554196
        let high = pow(10, 3.999843853973347 / 20), band = pow(high, 0.4996667741545416)
        let above = (high + band * k / q + k * k, 2 * (k * k - high), high - band * k / q + k * k)
        let below = (1 + k / q + k * k, 2 * (k * k - 1), 1 - k / q + k * k)
        let shelf = section(above, below)
        k = tan(.pi * 38.13547087602444 / sampleRate)
        q = 0.5003270373238773
        let a0 = 1 + k / q + k * k
        let pass = [1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
        coefficients = shelf + pass
        hop = Int((sampleRate / 10).rounded())
        filters = (0..<channels).compactMap { [coefficients] _ in
            vDSP.Biquad(coefficients: coefficients, channelCount: 1, sectionCount: 2, ofType: Double.self)
        }
        pending = Array(repeating: [], count: channels)
        guard filters.count == channels, channels > 0, hop > 0 else { return nil }
    }

    mutating func add(_ samples: UnsafeBufferPointer<Float>, channel: Int) {
        pending[channel] += filters[channel].apply(input: vDSP.floatToDouble(samples))
    }

    mutating func closeMoments() {
        let whole = (pending.map(\.count).min() ?? 0) / hop
        guard whole > 0 else { return }
        for moment in 0..<whole {
            let range = (moment * hop)..<((moment + 1) * hop)
            var energy = 0.0
            for channel in pending { energy += vDSP.sumOfSquares(channel[range]) }
            tenths.append(energy / Double(hop))
        }
        for channel in pending.indices { pending[channel].removeFirst(whole * hop) }
    }

    func integrated() -> (loudness: Double, moments: Int)? {
        guard tenths.count >= 4 else { return nil }
        let blocks: [Double] = (4...tenths.count).map { end in vDSP.mean(tenths[(end - 4)..<end]) }
        func lufs(_ energy: Double) -> Double { -0.691 + 10 * log10(energy) }
        let heard = blocks.filter { $0 > 0 && lufs($0) > -70 }
        guard !heard.isEmpty else { return nil }
        let gate = vDSP.mean(heard) / 10
        let counted = heard.filter { $0 > gate }
        guard !counted.isEmpty else { return nil }
        return (lufs(vDSP.mean(counted)), counted.count)
    }
}

private extension vDSP {
    static func floatToDouble(_ samples: UnsafeBufferPointer<Float>) -> [Double] {
        [Double](unsafeUninitializedCapacity: samples.count) { buffer, count in
            vDSP_vspdp(samples.baseAddress!, 1, buffer.baseAddress!, 1, vDSP_Length(samples.count))
            count = samples.count
        }
    }
}
#endif
