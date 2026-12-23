import Foundation

/// A graphic equalizer's setting: how much each of its ten bands is raised or lowered.
///
/// What's set is what's heard. Neighbouring filters overlap and would add up (three bands
/// at +5 would give +8), so `filters(sampleRate:)` works out the gains that bring the
/// sound through every band's point exactly. The app draws that same curve.
public struct EqualizerCurve: Codable, Hashable, Sendable {
    /// The bands' centres, an octave apart, as on every ten-band equalizer.
    public static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    /// How far a band goes, in dB.
    public static let range: ClosedRange<Double> = -12...12
    /// Each band's width, in octaves: a little over the octave between them, so the sound
    /// doesn't dip between two raised ones, yet not so wide that they fight each other.
    static let bandwidth = 1.25

    /// One gain per band, in dB, always within `range`.
    public private(set) var gains: [Double]

    /// Missing bands are flat, extra ones are dropped.
    public init(_ gains: [Double] = []) {
        self.gains = Self.frequencies.indices.map { $0 < gains.count ? Self.clamp(gains[$0]) : 0 }
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([Double].self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(gains)
    }

    public static let flat = EqualizerCurve()

    public var isFlat: Bool { gains.allSatisfy { $0 == 0 } }

    public subscript(band: Int) -> Double {
        get { gains[band] }
        set { gains[band] = Self.clamp(newValue) }
    }

    private static func clamp(_ gain: Double) -> Double {
        gain.isFinite ? min(max(gain, range.lowerBound), range.upperBound) : 0
    }

    /// The filters that play this curve at a sample rate.
    public func filters(sampleRate: Double = 44100) -> EqualizerFilters {
        EqualizerFilters(self, sampleRate: sampleRate)
    }
}

/// Ten peaking filters in a row, set so that together they draw an `EqualizerCurve`.
public struct EqualizerFilters: Equatable, Sendable {
    /// Each filter's own gain, in dB: not the curve's, since neighbours lean on each other.
    public let gains: [Double]
    public let sampleRate: Double
    /// How much the whole sound comes down, in dB (0 or less), so that the highest point of
    /// the curve is back at the level of the file and nothing clips because of it.
    public let headroom: Double

    init(_ curve: EqualizerCurve, sampleRate: Double) {
        self.sampleRate = sampleRate
        let centers = EqualizerCurve.frequencies
        var gains = centers.indices.map { Self.isAudible(centers[$0], sampleRate: sampleRate) ? curve.gains[$0] : 0 }
        if !curve.isFlat {
            // Whatever a band is off by goes into its filter, one after the other, until
            // they all agree: a few rounds, more when neighbours pull opposite ways.
            for _ in 0..<60 {
                var worst = 0.0
                for band in gains.indices where Self.isAudible(centers[band], sampleRate: sampleRate) {
                    let error = curve.gains[band] - Self.response(of: gains, at: centers[band], sampleRate: sampleRate)
                    // As far as the audio unit's filters go.
                    gains[band] = min(max(gains[band] + error, -48), 24)
                    worst = max(worst, abs(error))
                }
                if worst < 0.005 { break }
            }
        }
        self.gains = gains
        let peak = curve.isFlat ? 0 : Self.points(160).reduce(0) { max($0, Self.response(of: gains, at: $1, sampleRate: sampleRate)) }
        headroom = -peak
    }

    /// The gain at `frequency`, all filters together, in dB.
    public func response(at frequency: Double) -> Double {
        Self.response(of: gains, at: frequency, sampleRate: sampleRate)
    }

    /// `count` frequencies evenly spaced to the ear, 20 Hz to 20 kHz.
    static func points(_ count: Int) -> [Double] {
        (0..<count).map { 20 * pow(1000, Double($0) / Double(max(count - 1, 1))) }
    }

    /// Whether a band exists at all at this rate (a low-rate file has no 16 kHz).
    static func isAudible(_ frequency: Double, sampleRate: Double) -> Bool {
        frequency < sampleRate * 0.47
    }

    private static func response(of gains: [Double], at frequency: Double, sampleRate: Double) -> Double {
        zip(EqualizerCurve.frequencies, gains).reduce(0) { total, filter in
            filter.1 == 0 ? total : total + bell(at: frequency, center: filter.0, gain: filter.1, sampleRate: sampleRate)
        }
    }

    /// One peaking filter's gain at a frequency: the standard digital bell.
    private static func bell(at frequency: Double, center: Double, gain: Double, sampleRate: Double) -> Double {
        let a = pow(10, gain / 40)
        let w0 = 2 * Double.pi * center / sampleRate
        let alpha = sin(w0) * sinh(log(2) / 2 * EqualizerCurve.bandwidth * w0 / sin(w0))
        let w = 2 * Double.pi * min(frequency, sampleRate / 2) / sampleRate
        // |H|² of a biquad, from its coefficients.
        func power(_ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            let re = c0 + c1 * cos(w) + c2 * cos(2 * w)
            let im = c1 * sin(w) + c2 * sin(2 * w)
            return re * re + im * im
        }
        let middle = -2 * cos(w0)
        let above = power(1 + alpha * a, middle, 1 - alpha * a)
        let below = power(1 + alpha / a, middle, 1 - alpha / a)
        return 10 * log10(above / below)
    }
}

/// The profiles the app comes with, in the order they're shown.
public enum EqualizerPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case flat
    // The sound.
    case bassBoost, deepBass, bassCut, trebleBoost, trebleCut, vocals, loudness
    // The music.
    case acoustic, classical, electronic, hipHop, jazz, pop, rnb, rock
    // The moment.
    case smallSpeakers, car, night, spoken

    public var id: Self { self }

    public var curve: EqualizerCurve {
        switch self {
        //                                  32    64   125   250   500    1k    2k    4k    8k   16k
        case .flat: .flat
        case .bassBoost: EqualizerCurve([  5.5,  5.0,  4.0,  2.0,  0.0,  0.0,  0.0,  0.0,  0.0,  0.0])
        case .deepBass: EqualizerCurve([   7.0,  5.5,  2.0, -1.0, -1.0,  0.0,  0.0,  0.0,  0.0,  0.0])
        case .bassCut: EqualizerCurve([   -6.0, -5.0, -3.5, -1.5,  0.0,  0.0,  0.0,  0.0,  0.0,  0.0])
        case .trebleBoost: EqualizerCurve([0.0,  0.0,  0.0,  0.0,  0.0,  0.5,  1.5,  3.0,  4.5,  5.0])
        case .trebleCut: EqualizerCurve([  0.0,  0.0,  0.0,  0.0,  0.0, -0.5, -1.5, -3.0, -4.5, -6.0])
        case .vocals: EqualizerCurve([    -2.5, -2.0, -1.5,  0.0,  1.5,  3.0,  3.5,  2.5,  0.5, -0.5])
        case .loudness: EqualizerCurve([   5.0,  4.0,  1.5,  0.0, -1.0, -1.0,  0.0,  1.0,  3.0,  4.0])
        case .acoustic: EqualizerCurve([   2.5,  2.5,  2.0,  0.5,  1.0,  1.0,  1.5,  2.0,  2.0,  1.5])
        case .classical: EqualizerCurve([  2.0,  1.5,  1.0,  0.0, -0.5, -0.5,  0.0,  1.0,  2.0,  2.5])
        case .electronic: EqualizerCurve([ 4.5,  4.0,  1.5, -0.5, -1.5,  0.0,  0.5,  1.5,  3.0,  4.0])
        case .hipHop: EqualizerCurve([     5.0,  4.5,  2.0,  1.0, -1.0, -0.5,  0.5,  0.0,  1.5,  2.5])
        case .jazz: EqualizerCurve([       2.0,  2.0,  1.0,  1.5, -1.0, -1.0,  0.0,  1.0,  2.0,  2.5])
        case .pop: EqualizerCurve([       -1.0,  0.5,  2.0,  1.5,  0.0,  1.5,  2.0,  1.5,  1.5,  1.0])
        case .rnb: EqualizerCurve([        3.5,  5.0,  3.5,  0.5, -1.5, -1.0,  1.0,  1.5,  2.0,  2.5])
        case .rock: EqualizerCurve([       4.0,  3.0,  2.0,  0.5, -1.0, -0.5,  1.0,  2.5,  3.0,  3.5])
        case .smallSpeakers: EqualizerCurve([-6.0, -1.0, 3.5, 3.0, 1.0, 0.0,  0.0,  0.5,  1.0,  1.5])
        case .car: EqualizerCurve([        3.0,  2.0, -1.0, -2.0, -0.5,  0.5,  1.5,  2.0,  2.5,  2.0])
        case .night: EqualizerCurve([     -7.0, -5.0, -2.5,  0.0,  1.0,  2.0,  2.0,  1.0,  0.0, -1.5])
        case .spoken: EqualizerCurve([    -8.0, -5.0, -1.5,  0.0,  1.0,  3.0,  4.0,  3.0,  0.5, -2.0])
        }
    }
}
