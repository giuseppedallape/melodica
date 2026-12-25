import SwiftUI
import PlexKit

/// Each tab's navigation: one path that every page is pushed onto, so pages always stack
/// in the order they were opened (mixing value links with item destinations doesn't).
struct PlexStack<Root: View>: View {
    @Environment(PageRouter.self) private var router: PageRouter?
    @State private var path = NavigationPath()
    @State private var stackID = UUID()
    /// Shared by the covers (sources) and the pages that zoom out of them. Set on the
    /// stack itself so pushed pages see it too, not only the root.
    @Namespace private var zoomNamespace
    @ViewBuilder let root: () -> Root

    var body: some View {
        let page = PageContext(zoomNamespace: zoomNamespace, openPage: OpenPage { path.append($0) })
        NavigationStack(path: $path) {
            root()
                .plexPage(page)
                .plexDestinations(page)
        }
        .environment(\.zoomNamespace, zoomNamespace)
        .environment(\.openPage, page.openPage)
        .detectsWideLayout()
        // The tab on screen is the one pages from outside (the player) open in.
        .onAppear {
            router?.activeStack = stackID
            // Asked for before any tab was on screen (a widget opening the app).
            openPending()
        }
        .onChange(of: router?.request) { openPending() }
    }

    private func openPending() {
        guard let router, router.activeStack == stackID, let request = router.takeRequest() else { return }
        switch request.page {
        case .item(let item): path.append(item)
        case .artist(let page): path.append(page)
        }
    }
}

/// Opens pages from outside the tabs' stacks, such as the full-screen player: in the
/// tab on screen, on top of what's there.
@Observable
final class PageRouter {
    enum Page: Equatable {
        case item(PlexMetadata)
        case artist(ArtistPage)
    }

    struct Request: Equatable {
        let id = UUID()
        let page: Page
    }

    fileprivate(set) var request: Request?
    @ObservationIgnored fileprivate var activeStack: UUID?
    /// Each request opens once, whichever stack sees it first.
    @ObservationIgnored private var handled: UUID?

    func open(_ page: Page) {
        request = Request(page: page)
    }

    fileprivate func takeRequest() -> Request? {
        guard let request, request.id != handled else { return nil }
        handled = request.id
        return request
    }
}

/// What every page of a stack needs from it. Given to each page itself: on the Mac,
/// pushed pages don't see what's set on the stack.
struct PageContext {
    let zoomNamespace: Namespace.ID
    let openPage: OpenPage
}

extension View {
    func plexPage(_ context: PageContext) -> some View {
        environment(\.zoomNamespace, context.zoomNamespace)
            .environment(\.openPage, context.openPage)
            .detectsWideLayout()
            #if os(macOS)
            // The toolbar only has Back; pages show their title large in the content.
            .toolbar(removing: .title)
            #endif
            .macPageChrome()
    }
}

/// A page's large title at the top of its content, as in Music on the Mac (where the
/// toolbar only has Back). Nothing elsewhere: iOS shows it in the bar.
struct PageTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        #if os(macOS)
        Text(title)
            .font(.largeTitle.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShelfMetrics.margin)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
        #endif
    }
}

/// Pushes a page from code (a button that can't be a NavigationLink).
struct OpenPage {
    fileprivate let push: (any Hashable) -> Void

    func callAsFunction(_ value: some Hashable) {
        push(value)
    }
}

extension EnvironmentValues {
    @Entry var openPage = OpenPage { _ in }
    /// The title of the page a list is shown inside of, instead of its own.
    @Entry var enclosingTitle: LocalizedStringKey?
}

/// An artist page opened from one of their albums: that cover stands in when Plex has
/// no photo of the artist.
struct ArtistPage: Hashable {
    let artist: PlexMetadata
    let fallbackArtwork: String?
}

extension View {
    /// A tab's title, large and on the same row as its toolbar buttons (iOS 26 style),
    /// instead of a large title under an empty bar.
    func tabTitle(_ title: LocalizedStringKey) -> some View {
        #if os(iOS)
        modifier(TabTitle(title: title))
        #else
        navigationTitle(title)
        #endif
    }

    /// Pages fade out under the title, without the bar with a sharp edge iOS 27 draws there
    /// on its own (iOS 26 already fades). Sheets don't inherit it: each asks for its own.
    @ViewBuilder
    func softTopEdge() -> some View {
        #if os(iOS)
        scrollEdgeEffectStyle(.soft, for: .top)
        #else
        self
        #endif
    }
}

#if os(iOS)
/// The title large beside the page's buttons; under them when the iPad's sidebar slides
/// over the page, so its button takes the top left corner, as in Music.
private struct TabTitle: ViewModifier {
    @Environment(\.floatsSidebar) private var floatsSidebar
    @Environment(\.enclosingTitle) private var enclosingTitle
    let title: LocalizedStringKey

    func body(content: Content) -> some View {
        content
            .navigationTitle(enclosingTitle ?? title)
            .toolbarTitleDisplayMode(floatsSidebar ? .large : .inlineLarge)
    }
}
#endif
