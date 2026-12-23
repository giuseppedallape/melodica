import PlexKit
import SwiftUI

/// The full-screen player's button: the equalizer in a sheet on the iPhone, in a popover
/// where there's room, in the player's colours.
struct PlayerEqualizerButton: View {
    @Environment(AppSettings.self) private var settings
    /// The song's colour, darkened: the panel belongs to the player under it.
    let background: Color

    @Environment(\.horizontalSizeClass) private var widthClass
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "slider.vertical.3")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                // Lit while it's changing the sound, as shuffle and repeat are.
                .foregroundStyle(settings.equalizer.isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text("Equalizer"))
        .accessibilityLabel(Text("Equalizer"))
        .accessibilityValue(settings.equalizer.isOn ? Text("On") : Text("Off"))
        .accessibilityIdentifier("nowPlaying.equalizer")
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            EqualizerPopover(isSheet: widthClass == .compact)
                // The player's colour, as for the signal path: the system's background
                // would be light under the panel's dark scheme.
                .presentationBackground(background)
                // The popover's arrow and what's asked over the panel, dark with it.
                .preferredColorScheme(.dark)
        }
    }
}

/// The panel with its margins and size, for a popover or the sheet it becomes.
struct EqualizerPopover: View {
    /// Told by whoever opens it: inside a popover every width counts as compact.
    var isSheet = false
    @State private var height: CGFloat = 430

    var body: some View {
        #if os(macOS)
        EqualizerPanel()
            .padding(16)
            .frame(width: 400)
        #else
        if isSheet {
            // In a reader, which the keyboard doesn't push: a profile's name is asked over
            // the panel, and that stays where it is.
            GeometryReader { _ in
                EqualizerPanel()
                    .padding(.horizontal, 20)
                    .padding(.top, 30)
                    .padding(.bottom, 8)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .ignoresSafeArea(.keyboard)
            // As tall as what's in it, so the player stays in view above.
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
        } else {
            EqualizerPanel()
                .padding(20)
                .frame(idealWidth: 440, maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
                .presentationCompactAdaptation(.popover)
        }
        #endif
    }
}
