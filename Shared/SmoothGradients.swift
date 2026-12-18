import SwiftUI

extension Gradient {
    /// `color` fading in from nothing (or out, with `reversed`) along a soft S, with no kink
    /// where the fade begins or ends: a straight ramp shows an edge there (Mach bands),
    /// even with enough colours.
    ///
    /// - Parameter range: where the fade happens; flat before and after.
    nonisolated static func fade(to color: Color, opacity: Double = 1, in range: ClosedRange<Double> = 0...1, reversed: Bool = false) -> Gradient {
        let steps = 12
        return Gradient(stops: (0...steps).map { step in
            let x = Double(step) / Double(steps)
            let eased = x * x * (3 - 2 * x)
            return .init(color: color.opacity(opacity * (reversed ? 1 - eased : eased)),
                         location: range.lowerBound + (range.upperBound - range.lowerBound) * x)
        })
    }
}

/// Grain too fine to see, over large blurred pictures. A blur of a dark cover has only a
/// handful of shades to go through, each a stripe hundreds of pixels wide; a pixel or two
/// of noise breaks the stripes' edges up.
struct AntiBandingGrain: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        if let noise = Self.noise {
            Image(decorative: noise, scale: scale)
                .resizable(resizingMode: .tile)
                .interpolation(.none)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// 0…4 steps out of 255, different for each colour. Triangular: most pixels in the middle.
    private static let noise: CGImage? = {
        let side = 256
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func random() -> Int {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Int(state >> 40) % 3
        }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for index in bytes.indices where index % 4 != 3 { bytes[index] = UInt8(random() + random()) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        // Alpha stays 0: with `plusLighter` only the colours are added.
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}
