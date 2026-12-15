import SwiftUI
import PlexKit
import WatchKit

struct WatchHomeView: View {
    @Environment(WatchModel.self) private var model
    @Environment(WatchPlayer.self) private var player
    @State private var recentlyPlayed: [PlexMetadata] = []
    @State private var recentlyAdded: [PlexMetadata] = []

    var body: some View {
        NavigationStack {
            List {
                if let track = player.current {
                    NavigationLink {
                        WatchNowPlayingView()
                    } label: {
                        NowPlayingRow(track: track, isPlaying: player.isPlaying)
                    }
                }

                if model.phase == .ready {
                    AlbumShelfRow(title: "Recently Played", albums: recentlyPlayed)
                    AlbumShelfRow(title: "Recently Added", albums: recentlyAdded)
                }

                Section {
                    if model.phase == .ready {
                        NavigationLink {
                            WatchSearchView()
                        } label: {
                            Label("Search", systemImage: "magnifyingglass")
                        }
                    }
                    NavigationLink {
                        WatchDownloadsView()
                    } label: {
                        Label("Downloaded", systemImage: "arrow.down.circle")
                    }
                    if model.phase == .ready {
                        NavigationLink {
                            WatchArtistsView()
                        } label: {
                            Label("Artists", systemImage: "music.mic")
                        }
                        NavigationLink {
                            WatchAlbumsView()
                        } label: {
                            Label("Albums", systemImage: "square.stack")
                        }
                        NavigationLink {
                            WatchPlaylistsView()
                        } label: {
                            Label("Playlists", systemImage: "music.note.list")
                        }
                    }
                } header: {
                    if model.phase == .ready { Text("Library") }
                } footer: {
                    if model.phase == .offline {
                        Text("Offline: showing downloaded music")
                    }
                }

                Section {
                    NavigationLink {
                        WatchSettingsView()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .navigationTitle("Melodica")
            .task(id: model.server?.id) { await loadShelves() }
        }
    }

    private func loadShelves() async {
        guard model.phase == .ready else { return }
        async let played: Void = load("shelf-recently-played", .recentlyPlayed) { recentlyPlayed = $0 }
        async let added: Void = load("shelf-recently-added", .recentlyAdded) { recentlyAdded = $0 }
        _ = await (played, added)
    }

    private func load(_ key: String, _ shelf: AlbumShelf, into apply: @escaping ([PlexMetadata]) -> Void) async {
        for await items in model.list(key, maxAge: CachePolicy.shelf, fetch: { try await $0.albums(shelf, limit: 12) }) {
            withAnimation { apply(items) }
        }
    }
}

/// The song playing, at the top of Home: opens Now Playing.
private struct NowPlayingRow: View {
    let track: PlexMetadata
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 10) {
            WatchArtwork(path: track.artworkPath, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .lineLimit(1)
                if let artist = track.artistName {
                    Text(artist)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            PlayingGlyph(isPlaying: isPlaying)
        }
    }
}

/// The animated bars next to the song that's playing.
struct PlayingGlyph: View {
    let isPlaying: Bool

    var body: some View {
        Image(systemName: "waveform")
            .font(.footnote)
            .foregroundStyle(.tint)
            .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeating, isActive: isPlaying)
            .accessibilityHidden(true)
    }
}

/// A row of covers that scrolls sideways (Recently Played, Recently Added).
private struct AlbumShelfRow: View {
    let title: LocalizedStringKey
    let albums: [PlexMetadata]

    var body: some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                    .padding(.horizontal, 6)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(albums) { album in
                            NavigationLink {
                                WatchTrackListView(album: album)
                            } label: {
                                AlbumCard(album: album)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .scrollIndicators(.hidden)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }
}

private struct AlbumCard: View {
    let album: PlexMetadata

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WatchArtwork(path: album.artworkPath, size: 72)
            Text(album.title)
                .font(.caption2)
                .lineLimit(1)
            if let artist = album.artistName {
                Text(artist)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 72, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A cover (or round artist photo) from the Watch's artwork cache.
struct WatchArtwork: View {
    @Environment(WatchModel.self) private var model
    let path: String?
    var size: CGFloat = 40
    var isCircle = false

    @State private var image: UIImage?

    init(path: String?, size: CGFloat = 40, isCircle: Bool = false) {
        self.path = path
        self.size = size
        self.isCircle = isCircle
        // Already in memory: show it on the first frame, no flash while scrolling.
        _image = State(initialValue: ArtworkCache.shared.cached(path, pixels: ArtworkCache.pixels(for: size)))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.gray.opacity(0.3))
                Image(systemName: isCircle ? "music.mic" : "music.note")
                    .font(.system(size: size / 3))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(isCircle ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: max(size / 8, 3))))
        .task(id: path) {
            let pixels = ArtworkCache.pixels(for: size)
            if let cached = ArtworkCache.shared.cached(path, pixels: pixels) {
                image = cached
                return
            }
            image = nil
            guard let path else { return }
            image = await ArtworkCache.shared.image(for: path, pixels: pixels, server: model.server)
        }
    }
}
