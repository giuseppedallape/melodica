import SwiftUI
import PlexKit

enum LibraryDestination: Hashable {
    case playlists, artists, albums, songs, downloaded
}

struct LibraryView: View {
    @Environment(Library.self) private var library
    @State private var recentlyAdded: [PlexMetadata] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    row("Playlists", systemImage: "music.note.list", destination: .playlists)
                    row("Artists", systemImage: "music.microphone", destination: .artists)
                    row("Albums", systemImage: "square.stack", destination: .albums)
                    row("Songs", systemImage: "music.note", destination: .songs)
                    row("Downloaded", systemImage: "arrow.down.circle", destination: .downloaded)
                }
                .padding(.bottom, 28)

                if !recentlyAdded.isEmpty {
                    Text("Recently Added")
                        .font(.title2.bold())
                        .padding(.horizontal)
                        .padding(.bottom, 12)
                    AlbumGrid(albums: recentlyAdded, context: "libraryRecent")
                }
            }
            .padding(.bottom)
        }
        .tabTitle("Library")
        .navigationDestination(for: LibraryDestination.self) { destination in
            switch destination {
            case .playlists: PlaylistsView()
            case .artists: ArtistsView()
            case .albums: AlbumsView()
            case .songs: SongsView()
            case .downloaded: DownloadedView()
            }
        }
        .task {
            recentlyAdded = (try? await library.server.recentlyAddedAlbums(in: library.section, limit: 24)) ?? []
        }
    }

    private func row(_ title: LocalizedStringKey, systemImage: String, destination: LibraryDestination) -> some View {
        NavigationLink(value: destination) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: systemImage)
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 30)
                    Text(title)
                        .font(.title3)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 12)
                Divider().padding(.leading, 44)
            }
            .padding(.horizontal)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct AlbumsView: View {
    @Environment(Library.self) private var library

    var body: some View {
        AsyncContent {
            try await library.server.albums(in: library.section)
        } content: { albums in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageTitle("Albums")
                    AlbumGrid(albums: albums, context: "albums")
                }
                .padding(.vertical)
            }
        }
        .navigationTitle("Albums")
    }
}

struct ArtistsView: View {
    @Environment(Library.self) private var library

    var body: some View {
        AsyncContent {
            try await library.server.artists(in: library.section)
        } content: { artists in
            List {
                #if os(macOS)
                PageTitle("Artists")
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                    .listRowSeparator(.hidden)
                #endif
                ForEach(Self.grouped(artists), id: \.letter) { group in
                    Section(group.letter) {
                        ForEach(group.artists) { artist in
                            PlexLink(item: artist, context: "artists") {
                                HStack(spacing: 12) {
                                    ArtworkView(path: artist.thumb, size: 44, isCircle: true)
                                        .frame(width: 44)
                                        .zoomSourceHere()
                                    Text(artist.title)
                                }
                            }
                            .playbackContextMenu(for: artist)
                            #if os(macOS)
                            .listRowInsets(.horizontal, ShelfMetrics.margin)
                            #endif
                        }
                    }
                    .sectionIndexLabel(group.letter)
                }
            }
            .listStyle(.plain)
        }
        .navigationTitle("Artists")
    }

    private static func grouped(_ artists: [PlexMetadata]) -> [(letter: String, artists: [PlexMetadata])] {
        let groups = Dictionary(grouping: artists) { artist -> String in
            let first = (artist.titleSort ?? artist.title).prefix(1).uppercased()
            return first.first?.isLetter == true ? first : "#"
        }
        return groups
            .map { (letter: $0.key, artists: $0.value) }
            .sorted { lhs, rhs in
                if lhs.letter == "#" { return false }
                if rhs.letter == "#" { return true }
                return lhs.letter < rhs.letter
            }
    }
}

struct SongsView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.isWide) private var isWide

    var body: some View {
        AsyncContent {
            try await library.server.tracks(in: library.section)
        } content: { tracks in
            if isWide {
                SongsTable(tracks: tracks)
            } else {
                List {
                    PlayShuffleButtons {
                        player.play(tracks)
                    } shuffle: {
                        player.play(tracks, shuffled: true)
                    }
                    .listRowSeparator(.hidden)

                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        Button { player.play(tracks, startingAt: index) } label: {
                            TrackRow(track: track, showsArtwork: true)
                        }
                        .buttonStyle(.plain)
                        .playbackContextMenu(for: track)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Songs")
    }
}

/// Every song in columns, as in Music on the Mac and the iPad: title, artist, album,
/// time, each sortable. Double-click (tap on the iPad) plays from that song.
private struct SongsTable: View {
    @Environment(PlayerModel.self) private var player
    let tracks: [PlexMetadata]

    @State private var selection: Set<PlexMetadata.ID> = []
    @State private var order: [KeyPathComparator<PlexMetadata>] = []

    private var sorted: [PlexMetadata] {
        order.isEmpty ? tracks : tracks.sorted(using: order)
    }

    var body: some View {
        let rows = sorted
        VStack(spacing: 0) {
            #if os(macOS)
            // Title and buttons above the columns: the toolbar is the player's.
            HStack(alignment: .firstTextBaseline) {
                PageTitle("Songs")
                    .fixedSize()
                Text("\(rows.count) songs")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Play", systemImage: "play.fill") { player.play(rows) }
                    .buttonStyle(.glassProminent)
                Button("Shuffle", systemImage: "shuffle") { player.play(rows, shuffled: true) }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
            .padding(.trailing, ShelfMetrics.margin)
            .padding(.bottom, 12)
            #endif
            table(rows)
        }
        #if os(iOS)
        .toolbar {
            // Beside the page title, away from the player in the middle.
            ToolbarItemGroup(placement: .navigation) {
                Button("Play", systemImage: "play.fill") { player.play(rows) }
                Button("Shuffle", systemImage: "shuffle") { player.play(rows, shuffled: true) }
            }
        }
        #endif
    }

    private func table(_ rows: [PlexMetadata]) -> some View {
        Table(rows, selection: $selection, sortOrder: $order) {
            TableColumn("Title", value: \.title) { track in
                HStack(spacing: 10) {
                    ArtworkView(path: track.artworkPath, size: 32, cornerRadius: 3)
                        .frame(width: 28)
                    Text(track.title)
                        .foregroundStyle(player.current?.id == track.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                }
            }
            .width(min: 180, ideal: 320)
            TableColumn("Artist", value: \.sortArtist) { track in
                Text(track.artistName ?? "").lineLimit(1)
            }
            .width(min: 120, ideal: 200)
            TableColumn("Album", value: \.sortAlbum) { track in
                Text(track.parentTitle ?? "").lineLimit(1)
            }
            .width(min: 120, ideal: 220)
            TableColumn("Time", value: \.sortDuration) { track in
                Text(track.durationSeconds?.minutesSeconds ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(56)
        }
        .contextMenu(forSelectionType: PlexMetadata.ID.self) { ids in
            if let id = ids.first, let track = rows.first(where: { $0.id == id }) {
                PlaybackMenu(item: track)
            }
        } primaryAction: { ids in
            guard let id = ids.first, let index = rows.firstIndex(where: { $0.id == id }) else { return }
            player.play(rows, startingAt: index)
        }
    }
}

private extension PlexMetadata {
    var sortArtist: String { artistName ?? "" }
    var sortAlbum: String { parentTitle ?? "" }
    var sortDuration: Double { durationSeconds ?? 0 }
}
