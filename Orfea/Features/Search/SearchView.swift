import SwiftUI
import PlexKit

struct SearchView: View {
    @Environment(Library.self) private var library

    var body: some View {
        // Another server has its own recent searches.
        SearchPage(serverID: library.server.id)
            .id(library.server.id)
    }
}

private struct SearchPage: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player

    @State private var query = ""
    @State private var search = LibrarySearch()
    @State private var recents: RecentSearches
    #if os(macOS)
    @FocusState private var fieldFocused: Bool
    #endif

    init(serverID: String) {
        _recents = State(initialValue: RecentSearches(serverID: serverID))
    }

    private var isTyping: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        List {
            if isTyping {
                ForEach(search.results) { section($0) }
            } else if !recents.items.isEmpty {
                recentSearches
            }
        }
        .listStyle(.plain)
        .overlay {
            if isTyping {
                SearchStatus(search: search, query: query)
            } else if recents.items.isEmpty {
                ContentUnavailableView(
                    "Search Your Library",
                    systemImage: "magnifyingglass",
                    description: Text("Find artists, albums, songs and playlists.")
                )
            }
        }
        .tabTitle("Search")
        #if os(macOS)
        // A real field at the top of the page, ready to type in: the toolbar is the
        // player's, and there it would shrink to a button.
        .safeAreaInset(edge: .top) { macSearchField }
        #else
        .searchable(text: $query, prompt: "Artists, Albums, Songs")
        .safeAreaBar(edge: .top) {
            if isTyping {
                SearchKindPicker(kind: $search.kind)
                    .padding(.vertical, 6)
            }
        }
        #endif
        .onSubmit(of: .search) { recents.add(query) }
        .task(id: search.request(query)) {
            await search.run(search.request(query), server: library.server, recents: recents)
        }
    }

    private func section(_ results: LibrarySearch.Results) -> some View {
        Section {
            ForEach(Array(results.items.enumerated()), id: \.element.id) { index, item in
                if item.kind == .track {
                    Button { player.play(results.items, startingAt: index) } label: {
                        TrackRow(track: item, showsArtwork: true)
                    }
                    .buttonStyle(.plain)
                    .playbackContextMenu(for: item)
                } else {
                    PlexLink(item: item, context: "search-\(results.kind.rawValue)") {
                        SearchResultRow(item: item)
                    }
                    .playbackContextMenu(for: item)
                }
            }
        } header: {
            // The filter above says it already.
            if search.kind == .all {
                HStack {
                    Text(results.kind.title)
                    Spacer()
                    if search.hasMore(results) {
                        Button("See All") { search.kind = results.kind }
                            .font(.subheadline)
                    }
                }
            }
        }
    }

    private var recentSearches: some View {
        Section {
            ForEach(recents.items, id: \.self) { text in
                Button { query = text } label: {
                    Label(text, systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("Remove", role: .destructive) { withAnimation { recents.remove(text) } }
                }
            }
        } header: {
            HStack {
                Text("Recent Searches")
                Spacer()
                Button("Clear") { withAnimation { recents.clear() } }
                    .font(.subheadline)
            }
        }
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
