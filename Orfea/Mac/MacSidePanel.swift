#if os(macOS) || os(iOS)
import SwiftUI
import PlexKit

/// Lyrics or Up Next: a card of the player bar's own glass, floating over the page above
/// the buttons that open it. Nothing under it moves, so it slides in without a hitch: an
/// inspector would lay the whole page out again at every frame.
struct MacSidePanel: View {
    enum Content: Hashable { case lyrics, queue }

    @Environment(MacWindowModel.self) private var window
    @Environment(\.colorScheme) private var colorScheme

    private static let width: CGFloat = 340
    private static let margin: CGFloat = 12
    private static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        // Read before the panel spreads under the bars: the room the status bar takes.
        GeometryReader { safe in
            panel(safeTop: safe.safeAreaInsets.top)
        }
    }

    private func panel(safeTop: CGFloat) -> some View {
        GeometryReader { proxy in
            let page = window.pageFrame ?? proxy.frame(in: .global)
            let width = min(Self.width, page.width - Self.margin * 2)
            ZStack {
                if window.isSidePanelShown {
                    card
                        .frame(width: width)
                        .transition(.offset(x: 36).combined(with: .opacity))
                }
            }
            // Level with the search field; down to the bar, or beside it where it fits.
            .padding(.top, Self.top(safeTop))
            .padding(.bottom, Self.fitsBeside(page.width) ? 16 : MacPlayerBar.room)
            .padding(.trailing, Self.margin)
            .frame(width: page.width, alignment: .trailing)
            .frame(maxHeight: .infinity)
            .offset(x: page.minX - proxy.frame(in: .global).minX)
            .animation(.smooth(duration: 0.3), value: window.isSidePanelShown)
        }
        .ignoresSafeArea()
    }

    /// Under the window's toolbar: the Mac's, or the iPad's bar under the status bar.
    private static func top(_ safeTop: CGFloat) -> CGFloat {
        #if os(macOS)
        61
        #else
        safeTop + 58
        #endif
    }

        private static func fitsBeside(_ pageWidth: CGFloat) -> Bool {
        pageWidth / 2 - MacPlayerBar.maxWidth / 2 >= width + margin * 2
    }

    private var card: some View {
        ZStack {
            switch window.sideContent {
            case .lyrics:
                LyricsPanel(isCompact: true).transition(.opacity)
            case .queue:
                QueuePanel(isExpanded: .constant(false), isCompact: true).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: window.sideContent)
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(Self.shape)
        // A clear shape under the glass: clicks between the rows don't reach the page.
        .contentShape(Self.shape)
        // A veil of the page's colour: there is text to read over the covers below. Not the
        // glass's own tint, a dirty grey in light mode, nor `.background`, which the glass
        // makes see-through in the dark.
        .background(colorScheme == .dark ? Color(white: 0.15).opacity(0.66) : .white.opacity(0.62), in: Self.shape)
        .glassEffect(.regular, in: Self.shape)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(window.sideContent == .lyrics ? Text("Lyrics") : Text("Up Next"))
    }
}

/// The top of the side panel: what it shows, a line about it, its button and the close.
struct MacPanelHeader<Accessory: View>: View {
    @Environment(MacWindowModel.self) private var window: MacWindowModel?
    let title: LocalizedStringKey
    let subtitle: Text?
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: PanelMetrics.title, weight: .bold))
                if let subtitle {
                    subtitle
                        .font(.system(size: PanelMetrics.subtitle))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            accessory
            Button { window?.isSidePanelShown = false } label: {
                Image(systemName: "xmark").macPanelButton()
            }
            .buttonStyle(.plain)
            .help(Text("Close"))
            .accessibilityLabel(Text("Close"))
        }
        .frame(minHeight: PanelMetrics.button + 6)
    }
}

/// The header's sizes: the Mac's, larger on the iPad for a finger.
private enum PanelMetrics {
    #if os(macOS)
    static let title: CGFloat = 15
    static let subtitle: CGFloat = 11.5
    static let symbol: CGFloat = 11
    static let button: CGFloat = 26
    #else
    static let title: CGFloat = 18
    static let subtitle: CGFloat = 13.5
    static let symbol: CGFloat = 13
    static let button: CGFloat = 34
    #endif
}

extension View {
    /// The round buttons of the panel's header.
    func macPanelButton(isOn: Bool = false) -> some View {
        font(.system(size: PanelMetrics.symbol, weight: .bold))
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .frame(width: PanelMetrics.button, height: PanelMetrics.button)
            .background(.primary.opacity(0.08), in: .circle)
            .contentShape(.circle)
    }
}
#endif
