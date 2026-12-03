import SwiftUI
import PlexKit

struct SearchView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player

    @State private var query = ""
    @State private var hubs: [PlexHub] = []
    @State private var isSearching = false
    #if os(macOS)
    @FocusState private var fieldFocused: Bool
    #endif

    private static let supportedTypes: Set<String> = ["artist", "album", "track", "playlist"]

    var body: some View {
        List {
            ForEach(hubs) { hub in
                Section(hub.title) {
                    ForEach(Array(hub.metadata.enumerated()), id: \.element.id) { index, item in
                        if item.kind == .track {
                            Button { player.play(hub.metadata, startingAt: index) } label: {
                                TrackRow(track: item, showsArtwork: true)
                            }
                            .buttonStyle(.plain)
                            .playbackContextMenu(for: item)
                        } else {
                            PlexLink(item: item, context: "search-\(hub.title)") {
                                SearchResultRow(item: item)
                            }
                            .playbackContextMenu(for: item)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if query.isEmpty {
                ContentUnavailableView(
                    "Search Your Library",
                    systemImage: "magnifyingglass",
                    description: Text("Find artists, albums, songs and playlists.")
                )
            } else if hubs.isEmpty && !isSearching {
                ContentUnavailableView.search(text: query)
            }
        }
        .tabTitle("Search")
        #if os(macOS)
        // A real field at the top of the page, ready to type in: the toolbar is the
        // player's, and there it would shrink to a button.
        .safeAreaInset(edge: .top) { macSearchField }
        #else
        .searchable(text: $query, prompt: "Artists, Albums, Songs")
        #endif
        .task(id: query) { await search() }
    }

    #if os(macOS)
    private var macSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Artists, Albums, Songs", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($fieldFocused)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 560)
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .onAppear { fieldFocused = true }
    }
    #endif

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            hubs = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled,
              let results = try? await library.server.search(text, in: library.section) else { return }
        hubs = results.filter { Self.supportedTypes.contains($0.type) }
    }
}

private struct SearchResultRow: View {
    let item: PlexMetadata

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(path: item.artworkPath, size: 48, cornerRadius: 4, isCircle: item.kind == .artist)
                .zoomSourceHere()
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var subtitle: LocalizedStringKey {
        switch item.kind {
        case .artist: "Artist"
        case .album: item.artistName.map { "Album · \($0)" } ?? "Album"
        case .playlist: "Playlist"
        default: ""
        }
    }
}
