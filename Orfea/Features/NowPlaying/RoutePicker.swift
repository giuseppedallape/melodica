import AVKit
import PlexKit
import SwiftUI

/// The system AirPlay / output device picker. On iOS it shows the device audio is
/// playing on, as Apple Music does: AirPods Max, a HomePod… and the AirPlay symbol
/// when it's the iPhone's own speaker.
#if os(iOS)
struct RoutePicker: View {
    @Environment(AppSettings.self) private var settings

    private var symbol: String? {
        guard let device = settings.outputDevices.current else { return nil }
        // Its own speaker, unless the person gave it a symbol.
        return device.kind == .builtIn ? device.customSymbol : device.symbol
    }

    var body: some View {
        SystemRoutePicker(showsOwnIcon: symbol == nil)
            .overlay {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .animation(.default, value: symbol)
    }
}

/// The picker itself, which opens the system's device list when tapped. Its own
/// icon goes transparent when we draw the device's on top.
private struct SystemRoutePicker: UIViewRepresentable {
    let showsOwnIcon: Bool

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = showsOwnIcon ? .secondaryLabel : .clear
        view.activeTintColor = showsOwnIcon ? .tintColor : .clear
    }
}
#else
struct RoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.isRoutePickerButtonBordered = false
        return view
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
#endif
