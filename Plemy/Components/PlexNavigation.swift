import SwiftUI
import PlexKit

/// Each tab's navigation: one path that every page is pushed onto, so pages always stack
/// in the order they were opened (mixing value links with item destinations doesn't).
struct PlexStack<Root: View>: View {
    @State private var path = NavigationPath()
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
            // The toolbar is the player's; pages show their title large in the content.
            .toolbar(removing: .title)
            #endif
            .macPlayerToolbar()
    }
}

/// A page's large title at the top of its content, as in Music on the Mac (where the
/// toolbar has the player instead). Nothing elsewhere: iOS shows it in the bar.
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
        navigationTitle(title)
            #if os(iOS)
            .toolbarTitleDisplayMode(.inlineLarge)
            #endif
    }
}
