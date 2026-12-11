import SwiftUI
import PlexKit

/// The player's cover in the chosen style: rounded, square, round, or a record that
/// turns while the music plays. With the Halo visualizer it glows with the bass.
struct PlayerArtwork: View {
    let path: String?
    let style: ArtworkStyle
    let isPlaying: Bool
    var halo = false
    var haloColor: Color = .white
    /// Off in the settings' preview.
    var animated = true

    @Environment(PlayerModel.self) private var player: PlayerModel?

    var body: some View {
        content
            .background {
                if halo, let player {
                    HaloGlow(spectrum: player.spectrum, shape: shape, color: haloColor)
                        .listensToSpectrum(player.spectrum, when: animated)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .rounded:
            ArtworkView(path: path, size: 600, cornerRadius: 12)
        case .square:
            ArtworkView(path: path, size: 600, cornerRadius: 2)
        case .circle:
            ArtworkView(path: path, size: 600, isCircle: true)
        case .vinyl:
            VinylRecord(path: path, isSpinning: isPlaying && animated)
        }
    }

    private var shape: AnyShape {
        switch style {
        case .rounded: AnyShape(.rect(cornerRadius: 12))
        case .square: AnyShape(.rect(cornerRadius: 2))
        case .circle, .vinyl: AnyShape(.circle)
        }
    }
}

/// A glow behind the cover that swells with the low end.
private struct HaloGlow: View {
    let spectrum: SpectrumMonitor
    let shape: AnyShape
    let color: Color

    var body: some View {
        let bass = CGFloat(spectrum.bass)
        shape
            .fill(color)
            .scaleEffect(1 + bass * 0.16)
            .blur(radius: 24 + bass * 26)
            .opacity(0.25 + Double(bass) * 0.6)
            .animation(.easeOut(duration: 0.12), value: spectrum.bass)
            .allowsHitTesting(false)
    }
}

/// A black record with grooves and a sheen, the cover as its label, turning at 33⅓ rpm
/// while playing and stopping where it is when paused.
struct VinylRecord: View {
    let path: String?
    let isSpinning: Bool

    /// Where the record had turned to when it last stopped, and when it started again.
    @State private var restAngle: Double = 0
    @State private var spinStart: Date?

    private static let degreesPerSecond = 360 * (100.0 / 3) / 60

    var body: some View {
        TimelineView(.animation(paused: !isSpinning)) { context in
            disc
                .rotationEffect(.degrees(angle(at: context.date)))
        }
        .overlay { sheen }
        .onAppear { if isSpinning { spinStart = .now } }
        .onChange(of: isSpinning) { _, spinning in
            if spinning {
                spinStart = .now
            } else {
                restAngle = angle(at: .now)
                spinStart = nil
            }
        }
    }

    private func angle(at date: Date) -> Double {
        guard let spinStart else { return restAngle }
        return restAngle + date.timeIntervalSince(spinStart) * Self.degreesPerSecond
    }

    private var disc: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(Color(white: 0.06))
                // Grooves.
                ForEach(0..<14, id: \.self) { ring in
                    Circle()
                        .stroke(Color.white.opacity(ring.isMultiple(of: 3) ? 0.07 : 0.035), lineWidth: 0.8)
                        .padding(side * (0.04 + CGFloat(ring) * 0.022))
                }
                // The label.
                ArtworkView(path: path, size: 300, isCircle: true, showsBorder: false)
                    .frame(width: side * 0.4, height: side * 0.4)
                Circle()
                    .fill(Color(white: 0.08))
                    .frame(width: side * 0.035, height: side * 0.035)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Light catching the grooves: it stays put while the record turns under it.
    private var sheen: some View {
        Circle()
            .fill(AngularGradient(
                colors: [.clear, .white.opacity(0.14), .clear, .clear, .white.opacity(0.1), .clear],
                center: .center
            ))
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}
