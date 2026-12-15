import SwiftUI
import PlexKit

/// Search the library: type with Scribble, the keyboard or dictation.
struct WatchSearchView: View {
    @Environment(WatchModel.self) private var model
    @Environment(PlayerController.self) private var player

    @State private var query = ""
    @State private var hubs: [PlexHub]?
    @State private var isSearching = false

    var body: some View {
        List {
            if let hubs {
                ForEach(hubs) { hub in
                    Section(Self.title(of: hub)) {
                        ForEach(hub.metadata.prefix(6)) { item in
                            row(item, in: hub)
                        }
                    }
                }
            } else if isSearching {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .overlay {
            if hubs?.isEmpty == true {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: Text("Artists, Albums, Songs"))
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let server = model.server else {
                hubs = nil
                return
            }
            // Wait for a pause in the typing.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isSearching = true
            defer { isSearching = false }
            guard let found = try? await server.search(text, limit: 10), !Task.isCancelled else { return }
            hubs = found.filter { !$0.metadata.isEmpty && Self.kinds.contains($0.metadata.first?.kind) }
        }
    }

    private static let kinds: Set<PlexMetadataKind?> = [.artist, .album, .track, .playlist]

    @ViewBuilder
    private func row(_ item: PlexMetadata, in hub: PlexHub) -> some View {
        switch item.kind {
        case .artist:
            NavigationLink {
                WatchArtistView(artist: item)
            } label: {
                HStack(spacing: 10) {
                    WatchArtwork(path: item.thumb, size: 36, isCircle: true)
                    Text(item.title).lineLimit(2)
                }
            }
        case .album:
            NavigationLink { WatchTrackListView(album: item) } label: { WatchItemRow(item: item) }
        case .playlist:
            NavigationLink { WatchTrackListView(playlist: item) } label: { WatchItemRow(item: item) }
        default:
            Button {
                player.play([item])
            } label: {
                WatchItemRow(item: item)
            }
        }
    }

    private static func title(of hub: PlexHub) -> LocalizedStringKey {
        switch hub.metadata.first?.kind {
        case .artist: "Artists"
        case .album: "Albums"
        case .playlist: "Playlists"
        default: "Songs"
        }
    }
}
