import SwiftUI
import PlexKit

/// The full-screen player's backdrop in the chosen style, with the visualizer that
/// lives in the background (spectrum or wave) over it.
struct PlayerBackdrop: View {
    let style: PlayerBackground
    let palette: ArtworkPalette?
    let artworkPath: String?
    let isPlaying: Bool
    var visualizer: VisualizerStyle = .off
    /// Off in the settings' preview: a still frame.
    var animated = true

    @Environment(PlayerModel.self) private var player: PlayerModel?

    var body: some View {
        ZStack {
            switch style {
            case .mesh: MeshBackdrop(palette: palette, animated: animated && isPlaying)
            case .ultraBlur: UltraBlurBackdrop(path: artworkPath, palette: palette, animated: animated && isPlaying)
            case .aurora: AuroraBackdrop(palette: palette, animated: animated && isPlaying)
            case .solid: SolidBackdrop(palette: palette)
            case .black: Color.black
            }
            if let player, visualizer == .bars || visualizer == .wave {
                BackgroundVisualizer(style: visualizer, spectrum: player.spectrum, color: visualizerColor)
                    .listensToSpectrum(player.spectrum, when: animated)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: palette)
        .accessibilityHidden(true)
    }

    /// Light on dark backgrounds, the cover's colour where it can show.
    private var visualizerColor: Color {
        switch style {
        case .black: (palette?.backgroundColor ?? .white).mix(with: .white, by: 0.35)
        default: .white
        }
    }
}

// MARK: Styles

/// Apple Music's: the cover's colours in a mesh whose points wander slowly (tens of
/// seconds per cycle). Still while paused.
private struct MeshBackdrop: View {
    let palette: ArtworkPalette?
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animated)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let drift = { (period: Double, phase: Double) in Float(sin(t * 2 * .pi / period + phase) * 0.22) }
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0, 0], [0.5 + drift(37, 0), 0], [1, 0],
                    [0, 0.5 + drift(43, 1)], [0.5 + drift(29, 2), 0.5 + drift(31, 3)], [1, 0.5 + drift(41, 4)],
                    [0, 1], [0.5 + drift(47, 5), 1], [1, 1],
                ],
                colors: meshColors
            )
        }
        .overlay(Color.black.opacity(palette?.shade(0.12) ?? 0.12))
    }

    /// Corners from the cover's quadrants, edges blended, the dominant colour in the middle.
    private var meshColors: [Color] {
        guard let palette else { return Array(repeating: Color(white: 0.18), count: 9) }
        let c = palette.cornerColors
        let center = palette.playerColor.mix(with: .black, by: 0.25)
        return [
            c[0], c[0].mix(with: c[1], by: 0.5), c[1],
            c[0].mix(with: c[2], by: 0.5), center, c[1].mix(with: c[3], by: 0.5),
            c[2], c[2].mix(with: c[3], by: 0.5), c[3],
        ]
    }
}

/// The cover blown up and blurred until only its light is left, breathing slowly.
private struct UltraBlurBackdrop: View {
    let path: String?
    let palette: ArtworkPalette?
    let animated: Bool

    var body: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height) * 1.35
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !animated)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    (palette?.backgroundColor ?? Color(white: 0.15))
                    ArtworkView(path: path, size: 120, cornerRadius: 0, showsBorder: false)
                        .frame(width: side, height: side)
                        .scaleEffect(1.1 + 0.08 * sin(t * 2 * .pi / 23))
                        .rotationEffect(.degrees(6 * sin(t * 2 * .pi / 41)))
                        // Before the blur: after it, it would widen the steps between shades.
                        .saturation(1.5)
                        .blur(radius: 70, opaque: true)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
            }
        }
        .overlay(Color.black.opacity(palette?.shade(0.28) ?? 0.28))
        .overlay { AntiBandingGrain() }
    }
}

/// Three soft lights in the cover's colours drifting over black, as northern lights.
private struct AuroraBackdrop: View {
    let palette: ArtworkPalette?
    let animated: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animated)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    Color.black
                    // Only the lights are blurred: the black stays black to the edges.
                    ZStack {
                        ForEach(0..<3, id: \.self) { index in
                            let phase = Double(index) * 2.1
                            Ellipse()
                                .fill(color(index))
                                .frame(width: size.width * 1.1, height: size.height * 0.42)
                                .rotationEffect(.degrees(-20 + Double(index) * 25 + 10 * sin(t / 9 + phase)))
                                .offset(
                                    x: size.width * 0.3 * sin(t / (13 + Double(index) * 3) + phase),
                                    y: size.height * (-0.28 + Double(index) * 0.26) + size.height * 0.08 * cos(t / 11 + phase)
                                )
                                .blendMode(.plusLighter)
                        }
                    }
                    .saturation(1.5)
                    .blur(radius: 55)
                }
                .frame(width: size.width, height: size.height)
                .clipped()
            }
        }
        .overlay(Color.black.opacity(0.15))
        .overlay { AntiBandingGrain() }
    }

    private func color(_ index: Int) -> Color {
        guard let palette else { return [Color.purple, .teal, .pink][index].opacity(0.6) }
        let corners = palette.cornerColors
        let base = index == 1 ? palette.playerColor : corners[index == 0 ? 0 : 3]
        return base.opacity(0.85)
    }
}

/// The cover's main colour, a touch darker at the bottom for the controls.
private struct SolidBackdrop: View {
    let palette: ArtworkPalette?

    var body: some View {
        let color = palette?.playerColor ?? Color(white: 0.16)
        LinearGradient(colors: [color, color.mix(with: .black, by: 0.3)], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: Visualizers

/// The spectrum drawn into the background, under the controls: bars or a wave.
private struct BackgroundVisualizer: View {
    let style: VisualizerStyle
    let spectrum: SpectrumMonitor
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height * 0.42
            Group {
                switch style {
                case .bars: SpectrumBars(bands: spectrum.bands, color: color)
                default: SpectrumWave(bands: spectrum.bands, color: color)
                }
            }
            .frame(width: proxy.size.width, height: height)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .animation(.easeOut(duration: 0.12), value: spectrum.bands)
        .opacity(0.32)
        .allowsHitTesting(false)
    }
}

/// Rounded bars from the bottom edge, low notes on the left.
struct SpectrumBars: View {
    let bands: [Float]
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let count = bands.count
            let spacing: CGFloat = 4
            let width = (proxy.size.width - spacing * CGFloat(count - 1)) / CGFloat(max(count, 1))
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(bands.indices, id: \.self) { index in
                    // Nothing at all in silence, not a row of dots.
                    let height = proxy.size.height * CGFloat(bands[index])
                    Capsule()
                        .fill(LinearGradient(colors: [color, color.opacity(0.2)], startPoint: .top, endPoint: .bottom))
                        .frame(width: width, height: height < 2 ? 0 : max(width, height))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// The spectrum as one smooth filled curve along the bottom.
struct SpectrumWave: View {
    var bands: [Float]
    let color: Color

    var body: some View {
        ZStack {
            WaveShape(levels: bands.map(Double.init))
                .fill(LinearGradient(colors: [color.opacity(0.9), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            WaveShape(levels: bands.map(Double.init), closed: false)
                .stroke(color, lineWidth: 2)
        }
    }
}

/// A smooth curve through evenly spaced levels (0…1 from the bottom).
nonisolated private struct WaveShape: Shape {
    var levels: [Double]
    var closed = true

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard levels.count > 1 else { return path }
        let step = rect.width / CGFloat(levels.count - 1)
        let points = levels.enumerated().map { index, level in
            CGPoint(x: CGFloat(index) * step, y: rect.maxY - rect.height * CGFloat(min(max(level, 0), 1)))
        }
        path.move(to: points[0])
        for index in 1..<points.count {
            let previous = points[index - 1], point = points[index]
            let middle = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
            path.addQuadCurve(to: middle, control: previous)
            if index == points.count - 1 { path.addQuadCurve(to: point, control: point) }
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
