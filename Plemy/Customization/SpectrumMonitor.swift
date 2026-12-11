import SwiftUI
import PlexKit

/// What's playing, as frequency bands for the visualizers. Listens to the engine only
/// while a visualizer is on screen (`begin()` / `end()`), so it costs nothing otherwise.
@MainActor
@Observable
final class SpectrumMonitor {
    static let bandCount = 32

    /// 0…1 per band, smoothed: quick to rise, slow to fall, like a meter's needle.
    private(set) var bands = [Float](repeating: 0, count: SpectrumMonitor.bandCount)
    /// The low end's energy, 0…1, for things that pulse with the beat.
    private(set) var bass: Float = 0

    @ObservationIgnored private weak var engine: AudioEnginePlayer?
    @ObservationIgnored private var viewers = 0

    func attach(_ engine: AudioEnginePlayer) {
        self.engine = engine
    }

    func begin() {
        viewers += 1
        guard viewers == 1 else { return }
        // Called on the audio thread: hop to the main actor with the bands.
        engine?.observeSpectrum(bands: Self.bandCount) { @Sendable [weak self] bands in
            Task { @MainActor in self?.receive(bands) }
        }
    }

    func end() {
        viewers = max(viewers - 1, 0)
        guard viewers == 0 else { return }
        engine?.observeSpectrum(bands: Self.bandCount, nil)
        bands = Array(repeating: 0, count: Self.bandCount)
        bass = 0
    }

    private func receive(_ new: [Float]) {
        guard new.count == bands.count else { return }
        for i in bands.indices {
            let rise: Float = new[i] > bands[i] ? 0.65 : 0.18
            bands[i] += (new[i] - bands[i]) * rise
        }
        let low = new.prefix(5).reduce(0, +) / 5
        bass += (low - bass) * (low > bass ? 0.7 : 0.2)
    }
}

extension View {
    /// Keeps the spectrum flowing while this view is on screen.
    func listensToSpectrum(_ monitor: SpectrumMonitor, when active: Bool = true) -> some View {
        modifier(SpectrumSubscription(monitor: monitor, active: active))
    }
}

private struct SpectrumSubscription: ViewModifier {
    let monitor: SpectrumMonitor
    let active: Bool
    @State private var subscribed = false

    func body(content: Content) -> some View {
        content
            .onAppear { update(active) }
            .onDisappear { update(false) }
            .onChange(of: active) { _, isActive in update(isActive) }
    }

    private func update(_ want: Bool) {
        guard want != subscribed else { return }
        subscribed = want
        if want { monitor.begin() } else { monitor.end() }
    }
}
