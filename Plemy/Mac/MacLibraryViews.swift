#if os(macOS)
import SwiftUI
import PlexKit

/// Artists as in Music on the Mac: the list on the left, the artist's page beside it.
struct MacArtistsView: View {
    @Environment(Library.self) private var library

    @State private var artists: [PlexMetadata]?
    @State private var selection: PlexMetadata.ID?
    @State private var loadError: String?

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 250)
            Divider()
            Group {
                if let artist = artists?.first(where: { $0.id == selection }) {
                    ArtistDetailView(artist: artist)
                        .id(artist.id)
                } else if artists != nil {
                    ContentUnavailableView("No Artist Selected", systemImage: "music.microphone")
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Artists")
        .task {
            guard artists == nil else { return }
            do {
                let loaded = try await library.server.artists(in: library.section)
                artists = loaded
                selection = selection ?? loaded.first?.id
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        if let artists {
            List(selection: $selection) {
                ForEach(artists) { artist in
                    HStack(spacing: 10) {
                        ArtworkView(path: artist.thumb, size: 56, isCircle: true)
                            .frame(width: 30, height: 30)
                        Text(artist.title)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .tag(artist.id)
                    .contextMenu { PlaybackMenu(item: artist) }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        } else if let loadError {
            ContentUnavailableView("Couldn't Load", systemImage: "wifi.exclamationmark", description: Text(loadError))
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Library ▸ Recently Added: the newest albums, as a grid.
struct MacRecentlyAddedView: View {
    @Environment(Library.self) private var library

    var body: some View {
        AsyncContent {
            try await library.server.recentlyAddedAlbums(in: library.section, limit: 120)
        } content: { albums in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageTitle("Recently Added")
                    AlbumGrid(albums: albums, context: "recentlyAddedPage")
                }
                .padding(.vertical, 20)
            }
        }
        .navigationTitle("Recently Added")
    }
}

/// Results while typing in the sidebar's search: artists, albums and playlists in
/// shelves, songs in a two-column list, as Music's search on the Mac.
struct MacSearchResults: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player

    let query: String

    @State private var hubs: [PlexHub] = []
    @State private var isSearching = false

    private static let order = ["artist", "album", "track", "playlist"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                PageTitle("Results for “\(query.trimmingCharacters(in: .whitespaces))”")
                    .padding(.bottom, -12)
                ForEach(hubs) { hub in
                    switch hub.type {
                    case "artist":
                        ArtistShelf(title: LocalizedStringKey(hub.title), artists: hub.metadata)
                    case "track":
                        songs(hub)
                    default:
                        AlbumShelf(title: LocalizedStringKey(hub.title), context: "search-\(hub.id)", albums: hub.metadata)
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .overlay {
            if hubs.isEmpty && !isSearching {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .task(id: query) { await search() }
    }

    private func songs(_ hub: PlexHub) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hub.title)
                .font(.title2.bold())
                .padding(.horizontal, ShelfMetrics.margin)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 24)], spacing: 0) {
                ForEach(hub.metadata.prefix(12)) { track in
                    TrackListRow(track: track, tracks: hub.metadata, showsArtwork: true)
                }
            }
            .padding(.horizontal, ShelfMetrics.margin)
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { hubs = []; return }
        isSearching = true
        defer { isSearching = false }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled,
              let results = try? await library.server.search(text, in: library.section) else { return }
        hubs = results
            .filter { Self.order.contains($0.type) && !$0.metadata.isEmpty }
            .sorted { (Self.order.firstIndex(of: $0.type) ?? 9) < (Self.order.firstIndex(of: $1.type) ?? 9) }
    }
}

// MARK: Hover

/// Over a cover on hover, as in Music: the cover dims a little, a play button in the
/// corner plays it at once, and "…" has the rest of the playback actions.
struct MacCardHoverControls: ViewModifier {
    @Environment(Library.self) private var library: Library?
    @Environment(PlayerModel.self) private var player
    let item: PlexMetadata

    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isHovered {
                    ZStack(alignment: .bottom) {
                        Color.black.opacity(0.18)
                        HStack {
                            Button { play() } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(width: 34, height: 34)
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .help(Text("Play"))
                            .accessibilityLabel(Text("Play"))
                            Spacer()
                            Menu { PlaybackMenu(item: item) } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(width: 34, height: 34)
                                    .contentShape(.circle)
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .fixedSize()
                            .accessibilityLabel(Text("More"))
                        }
                        .foregroundStyle(.white)
                        .padding(10)
                    }
                    .environment(\.colorScheme, .dark)
                    .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
            }
    }

    private func play() {
        guard let library else { return }
        let item = item
        Task {
            let tracks = (try? await library.tracks(for: item)) ?? []
            player.play(tracks)
        }
    }
}

// MARK: Shelves

/// A horizontal shelf with Music's page arrows at its edges on hover.
struct MacShelfScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @State private var position = ScrollPosition()
    @State private var geometry: ScrollGeometry?
    @State private var isHovered = false

    var body: some View {
        ScrollView(.horizontal) {
            content()
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, new in geometry = new }
        .overlay(alignment: .leading) {
            arrow(-1, symbol: "chevron.left", label: "Previous Page")
        }
        .overlay(alignment: .trailing) {
            arrow(1, symbol: "chevron.right", label: "Next Page")
        }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
    }

    @ViewBuilder
    private func arrow(_ direction: CGFloat, symbol: String, label: LocalizedStringKey) -> some View {
        if isHovered, let geometry, canScroll(direction, in: geometry) {
            Button { page(direction, in: geometry) } label: {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.horizontal, 6)
            .help(Text(label))
            .accessibilityLabel(Text(label))
            .transition(.opacity)
        }
    }

    private func bounds(_ geometry: ScrollGeometry) -> ClosedRange<CGFloat> {
        let lower = -geometry.contentInsets.leading
        let upper = max(lower, geometry.contentSize.width + geometry.contentInsets.trailing - geometry.containerSize.width)
        return lower...upper
    }

    private func canScroll(_ direction: CGFloat, in geometry: ScrollGeometry) -> Bool {
        let range = bounds(geometry)
        let x = geometry.contentOffset.x
        return direction < 0 ? x > range.lowerBound + 1 : x < range.upperBound - 1
    }

    private func page(_ direction: CGFloat, in geometry: ScrollGeometry) {
        let range = bounds(geometry)
        let target = geometry.contentOffset.x + direction * (geometry.containerSize.width - 120)
        withAnimation(.smooth(duration: 0.45)) {
            position.scrollTo(x: min(max(target, range.lowerBound), range.upperBound))
        }
    }
}
#endif

import SwiftUI
import PlexKit

/// Side margin of Home's shelves: the page's on the Mac, the iPhone's 16 elsewhere.
enum ShelfMetrics {
    #if os(macOS)
    static let margin: CGFloat = 28
    static let featuredMargin: CGFloat = 28
    #else
    static let margin: CGFloat = 16
    static let featuredMargin: CGFloat = 20
    #endif
}

/// A shelf's horizontal scroll view: on the Mac, with page arrows on hover.
struct ShelfScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if os(macOS)
        MacShelfScrollView(content: content)
        #else
        ScrollView(.horizontal, content: content)
        #endif
    }
}

extension View {
    /// Play and "…" over a cover on hover (Mac only).
    func cardHoverControls(for item: PlexMetadata) -> some View {
        #if os(macOS)
        modifier(MacCardHoverControls(item: item))
        #else
        self
        #endif
    }
}
