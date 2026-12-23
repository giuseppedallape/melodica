import PlexKit
import SwiftUI

/// Ten bands to drag over the music's own spectrum, with the curve they draw through them:
/// the real one, as the engine plays it.
///
/// Under a finger dragging is relative, as everywhere in the app: touching never jumps.
/// With a pointer the band goes where it's clicked. A double tap brings a band back to 0.
struct EqualizerEditor: View {
    @Environment(PlayerModel.self) private var player
    @Binding var curve: EqualizerCurve
    var isOn = true
    var height: CGFloat = 176

    @State private var dragged: Int?
    @State private var dragStart = 0.0
    @State private var lastTap: (band: Int, at: Date)?

    #if os(macOS)
    private static let thumb: CGFloat = 15
    #else
    private static let thumb: CGFloat = 20
    #endif
    private static let bands = EqualizerCurve.frequencies.indices
    private static let step = 0.5

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(Self.bands, id: \.self) { band in
                    Text(Self.gainText(curve[band]))
                        .font(.caption2.weight(dragged == band ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(dragged == band ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentTransition(.numericText(value: curve[band]))
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            GeometryReader { proxy in
                board(proxy.size)
                    .contentShape(.rect)
                    .gesture(drag(proxy.size))
            }
            .frame(height: height)
            .accessibilityChildren { accessibleBands }
            HStack(spacing: 0) {
                ForEach(Self.bands, id: \.self) { band in
                    Text(Self.shortFrequency(EqualizerCurve.frequencies[band]))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // Ten columns side by side: larger text wouldn't fit any of them.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: dragged) { _, new in new != nil }
        // A tap as the band goes through 0.
        .sensoryFeedback(.impact(weight: .light), trigger: dragged.map { curve[$0] == 0 } ?? false) { _, isZero in isZero }
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: Drawing

    private func board(_ size: CGSize) -> some View {
        let column = size.width / CGFloat(Self.bands.count)
        let inset = Self.thumb / 2
        return ZStack {
            EqualizerSpectrum(monitor: player.spectrum)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
            Capsule()
                .fill(.primary.opacity(0.16))
                .frame(height: 1)
            ForEach(Self.bands, id: \.self) { band in
                Capsule()
                    .fill(.primary.opacity(dragged == band ? 0.3 : 0.12))
                    .frame(width: dragged == band ? 4 : 3)
                    .padding(.vertical, inset)
                    .position(x: (CGFloat(band) + 0.5) * column, y: size.height / 2)
            }
            Group {
                EqualizerLine(curve: curve, inset: inset, isFilled: true)
                    .fill(accent.opacity(0.22))
                EqualizerLine(curve: curve, inset: inset)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .clipped()
            ForEach(Self.bands, id: \.self) { band in
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2.5, y: 1)
                    .frame(width: Self.thumb, height: Self.thumb)
                    .scaleEffect(dragged == band ? 1.25 : 1)
                    .position(x: (CGFloat(band) + 0.5) * column,
                              y: EqualizerLine.y(curve[band], height: size.height, inset: inset))
            }
        }
        .animation(.spring(duration: 0.25, bounce: 0.2), value: dragged)
        .animation(.easeOut(duration: 0.2), value: isOn)
    }

    private var accent: AnyShapeStyle { isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.gray) }

    // MARK: Dragging

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                let band: Int
                if let dragged {
                    band = dragged
                } else {
                    // The band under the finger, and that one only until it's lifted.
                    band = min(max(Int(gesture.startLocation.x / size.width * CGFloat(Self.bands.count)), 0), Self.bands.count - 1)
                    dragged = band
                    dragStart = curve[band]
                }
                let travel = size.height - Self.thumb
                let range = EqualizerCurve.range.upperBound - EqualizerCurve.range.lowerBound
                #if os(macOS)
                let gain = EqualizerCurve.range.upperBound - (gesture.location.y - Self.thumb / 2) / travel * range
                #else
                let gain = dragStart - gesture.translation.height / travel * range
                #endif
                set(band, to: gain)
            }
            .onEnded { gesture in
                defer { dragged = nil }
                guard let band = dragged, abs(gesture.translation.height) < 4, abs(gesture.translation.width) < 8 else { return }
                if let lastTap, lastTap.band == band, lastTap.at.timeIntervalSinceNow > -0.4 {
                    withAnimation(.spring(duration: 0.3)) { set(band, to: 0) }
                    self.lastTap = nil
                } else {
                    lastTap = (band, .now)
                }
            }
    }

    /// In half decibels, and only when it's a change: the settings are saved each time.
    private func set(_ band: Int, to gain: Double) {
        let range = EqualizerCurve.range
        let gain = min(max((gain / Self.step).rounded() * Self.step, range.lowerBound), range.upperBound)
        if curve[band] != gain { curve[band] = gain }
    }

    // MARK: Accessibility

    private var accessibleBands: some View {
        HStack(spacing: 0) {
            ForEach(Self.bands, id: \.self) { band in
                Rectangle()
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: Self.frequencyName(EqualizerCurve.frequencies[band])))
                    .accessibilityValue(Text(verbatim: Self.gainText(curve[band]) + " dB"))
                    .accessibilityAdjustableAction { direction in
                        set(band, to: curve[band] + (direction == .increment ? 1 : -1))
                    }
            }
        }
    }

    static func gainText(_ gain: Double) -> String {
        gain.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
    }

    /// "125", "1K", "16K".
    private static func shortFrequency(_ frequency: Double) -> String {
        frequency < 1000 ? "\(Int(frequency))" : "\(Int(frequency / 1000))K"
    }

    private static func frequencyName(_ frequency: Double) -> String {
        Measurement(value: frequency < 1000 ? frequency : frequency / 1000, unit: frequency < 1000 ? UnitFrequency.hertz : .kilohertz)
            .formatted(.measurement(width: .wide, usage: .asProvided))
    }
}

/// The curve the filters draw, a column per octave: through the bands' points, and what
/// really happens between them.
nonisolated struct EqualizerLine: Shape {
    var gains: GainVector
    /// Room left above and below, for the thumbs.
    var inset: CGFloat
    /// Down (or up) to the 0 line, to be filled.
    var isFilled: Bool
    /// The gain at the top, in dB.
    var top: Double
    /// How far it goes past the first and last bands, in columns.
    var overhang: Double

    init(curve: EqualizerCurve, inset: CGFloat = 0, isFilled: Bool = false,
         top: Double = EqualizerCurve.range.upperBound, overhang: Double = 0.5) {
        gains = GainVector(values: curve.gains)
        self.inset = inset
        self.isFilled = isFilled
        self.top = top
        self.overhang = overhang
    }

    var animatableData: GainVector {
        get { gains }
        set { gains = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let filters = EqualizerCurve(gains.values).filters(sampleRate: 48000)
        let columns = Double(EqualizerCurve.frequencies.count - 1) + 2 * overhang
        let count = max(Int(rect.width / 3), 60)
        var path = Path()
        if isFilled { path.move(to: CGPoint(x: rect.minX, y: rect.midY)) }
        for point in 0...count {
            let x = Double(point) / Double(count)
            let frequency = min(32 * pow(2, x * columns - overhang), 20000)
            let place = CGPoint(x: rect.minX + x * rect.width,
                                y: rect.minY + Self.y(filters.response(at: frequency), height: rect.height, inset: inset, top: top))
            if point == 0, !isFilled { path.move(to: place) } else { path.addLine(to: place) }
        }
        if isFilled {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.closeSubpath()
        }
        return path
    }

    static func y(_ gain: Double, height: CGFloat, inset: CGFloat, top: Double = EqualizerCurve.range.upperBound) -> CGFloat {
        height / 2 - gain / top * (height / 2 - inset)
    }
}

/// The ten gains, so the curve can glide from one profile to another.
nonisolated struct GainVector: VectorArithmetic {
    var values: [Double]

    static var zero: GainVector { GainVector(values: Array(repeating: 0, count: EqualizerCurve.frequencies.count)) }

    static func + (a: GainVector, b: GainVector) -> GainVector { GainVector(values: zip(a.values, b.values).map(+)) }
    static func - (a: GainVector, b: GainVector) -> GainVector { GainVector(values: zip(a.values, b.values).map(-)) }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// The music right now, behind the bands and at their same frequencies: what a band will
/// touch shows before it's moved, and what it did shows after.
private struct EqualizerSpectrum: View {
    let monitor: SpectrumMonitor

    var body: some View {
        let bands = monitor.bands
        Canvas { context, size in
            let column = size.width / Double(EqualizerCurve.frequencies.count)
            // The monitor's bands run evenly from 40 Hz to 16 kHz.
            let octaves = log2(16000 / 40.0) / Double(bands.count)
            let start = (log2(40 / 32.0) + 0.5) * column
            let width = octaves * column
            var path = Path()
            for (index, level) in bands.enumerated() {
                let height = max(size.height * Double(level), 0)
                path.addRoundedRect(in: CGRect(x: start + Double(index) * width + 1, y: size.height - height,
                                               width: max(width - 2, 1), height: height),
                                    cornerSize: CGSize(width: 2, height: 2))
            }
            context.fill(path, with: .style(.primary.opacity(0.1)))
        }
        .listensToSpectrum(monitor)
        .accessibilityHidden(true)
    }
}
