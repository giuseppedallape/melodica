#if os(macOS)
import SwiftUI

/// The cover's colour coming down from the top of the window. Every part of the window
/// that stands side by side (sidebar, column, page) paints the same one, so the colour
/// runs from edge to edge without a seam.
struct MacPageWash: View {
    let palette: ArtworkPalette

    var body: some View {
        LinearGradient(gradient: .fade(to: palette.backgroundColor, opacity: 0.55, reversed: true),
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 520)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }
}

/// The wash of the page on screen, for what stands beside it.
struct MacWindowWash: View {
    @Environment(MacWindowModel.self) private var window: MacWindowModel?
    /// On the page's own background instead of the system's grey panel, and lighter away
    /// from the page, where the rows' names are.
    var isSidebar = false

    var body: some View {
        let palette = window?.pagePalette
        ZStack(alignment: .top) {
            if isSidebar {
                WindowMaterial().ignoresSafeArea()
            }
            if let palette {
                MacPageWash(palette: palette)
                    .mask {
                        LinearGradient(colors: [.black.opacity(isSidebar ? 0.6 : 1), .black],
                                       startPoint: .leading, endPoint: .trailing)
                            .ignoresSafeArea()
                    }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: palette)
    }
}

/// The window's own background, with the hint of the desktop's colours it has in dark
/// mode: the plain colour would be a shade off the pages beside it.
private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .windowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Tells the window the colour of a page while it is on screen.
struct SharesPageWash: ViewModifier {
    @Environment(MacWindowModel.self) private var window: MacWindowModel?
    @State private var id = UUID()
    let palette: ArtworkPalette

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 2 } action: { _, isScrolled in
                window?.setScrolled(isScrolled, for: id)
            }
            .onAppear { window?.showWash(palette, for: id) }
            .onChange(of: palette) { window?.showWash(palette, for: id) }
            .onDisappear { window?.removeWash(for: id) }
    }
}
#endif
