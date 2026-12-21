import SwiftUI

extension EnvironmentValues {
    /// Room for the iPad and Mac layouts (cover beside the title, durations in the track
    /// lists, wider margins) rather than the iPhone's single column.
    @Entry var isWide = false

    /// On the iPad: the sidebar hidden, sliding over the page from a button.
    @Entry var floatsSidebar = false

    /// On the iPad: Now Playing zooms out of the player bar's cover and back into it.
    @Entry var playerZoom: Namespace.ID?

    /// The Mac's layout: a sidebar, the player floating over the page, colour washing down
    /// from the top. Always on the Mac; on the iPad while its window is wide enough.
    #if os(macOS)
    @Entry var isDesktop = true
    #else
    @Entry var isDesktop = false
    #endif
}

extension View {
    /// Sets `isWide`: always on the Mac, on iOS when the width is regular (an iPad not
    /// squeezed by multitasking).
    func detectsWideLayout() -> some View { modifier(WideLayoutReader()) }
}

private struct WideLayoutReader: ViewModifier {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.isDesktop) private var isDesktop
    @State private var width: CGFloat?

    /// Beside the iPad's sidebar (and a column) a page can be far narrower than the
    /// screen: there it goes by its own width.
    private static let wideFrom: CGFloat = 700
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .environment(\.isWide, isDesktop ? (width ?? .infinity) >= Self.wideFrom : sizeClass == .regular)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #else
        content.environment(\.isWide, true)
        #endif
    }
}

/// Side margins of the pages: the iPhone's 20, more on wider screens.
enum PageMargin {
    static func horizontal(isWide: Bool) -> CGFloat {
        #if os(macOS)
        28
        #else
        isWide ? 36 : 20
        #endif
    }

    /// The padding of the Mac's track rows around their hover highlight.
    #if os(macOS)
    static let rowHighlightInset: CGFloat = 8
    #else
    static let rowHighlightInset: CGFloat = 0
    #endif
}

/// The top of an album or playlist page. On the iPhone: cover, then the titles and
/// buttons centred under it. On the iPad and the Mac: the cover on the left and,
/// beside it, the titles and buttons aligned to its bottom, as in Apple Music there.
struct DetailHeader<Subtitle: View, Info: View, Buttons: View>: View {
    @Environment(\.isWide) private var isWide

    let artworkPath: String?
    let title: String
    @ViewBuilder let subtitle: () -> Subtitle
    @ViewBuilder let info: () -> Info
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        if isWide { wide } else { compact }
    }

    private var compact: some View {
        VStack(spacing: 16) {
            cover
                .frame(maxWidth: 270)
                .padding(.top, 4)

            VStack(spacing: 3) {
                Text(title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                subtitle()
                    .font(.title3)
                    .multilineTextAlignment(.center)
                info()
                    .padding(.top, 3)
            }

            HStack(spacing: 18) { buttons() }
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private var wide: some View {
        HStack(alignment: .bottom, spacing: Self.spacing) {
            cover
                .frame(width: Self.coverSize, height: Self.coverSize)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Self.titleFont)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                subtitle()
                    .font(Self.subtitleFont)
                info()
                    .padding(.top, 2)
                HStack(spacing: 14) { buttons() }
                    .padding(.top, 14)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if os(macOS)
        .padding(.top, 24)
        .padding(.bottom, 26) // The shadow's room: a Mac list cuts its rows at their edge.
        #else
        .padding(.top, 12)
        #endif
    }

    private var cover: some View {
        ArtworkView(path: artworkPath, size: 600, cornerRadius: 12)
            #if os(macOS)
            .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
            #else
            .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
            #endif
    }

    #if os(macOS)
    private static var coverSize: CGFloat { 220 }
    private static var spacing: CGFloat { 24 }
    private static var titleFont: Font { .largeTitle.bold() }
    private static var subtitleFont: Font { .title2 }
    #else
    private static var coverSize: CGFloat { 280 }
    private static var spacing: CGFloat { 32 }
    private static var titleFont: Font { .largeTitle.bold() }
    private static var subtitleFont: Font { .title2 }
    #endif
}
