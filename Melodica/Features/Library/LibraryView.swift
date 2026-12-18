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
            recentlyAdded = (try? await library.server.albums(.recentlyAdded, limit: 24)) ?? []
        }
    }

    private func row(_ title: LocalizedStringKey, systemImage: String, destination: LibraryDestination) -> some View {
        NavigationLink(value: destination) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: systemImage)
                        .font(.title3)
                        .foregroundStyle(.tint)
                        // Some symbols are taller than the words: the rows stay even.
                        .frame(width: 30, height: 1)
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

/// Every song in columns, as in Music on the Mac and the iPad: title, artist, album,
/// time, each sortable. Double-click (tap on the iPad) plays from that song.
struct SongsTable: View {
    @Environment(PlayerModel.self) private var player
    let tracks: [PlexMetadata]
    var title: LocalizedStringKey = "Songs"

    @State private var selection: Set<PlexMetadata.ID> = []
    @State private var order: [KeyPathComparator<PlexMetadata>] = []
    @SceneStorage("songs.columns") private var columns = TableColumnCustomization<PlexMetadata>()

    private var sorted: [PlexMetadata] {
        order.isEmpty ? tracks : tracks.sorted(using: order)
    }

    var body: some View {
        let rows = sorted
        VStack(spacing: 0) {
            #if os(macOS)
            // Title and buttons above the columns: the toolbar is the player's.
            HStack(alignment: .firstTextBaseline) {
                PageTitle(title)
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
        // Right-click a column's header to choose the columns; the choice is kept.
        Table(rows, selection: $selection, sortOrder: $order, columnCustomization: $columns) {
            TableColumn("Title", value: \.title) { track in
                HStack(spacing: 10) {
                    ArtworkView(path: track.artworkPath, size: 32, cornerRadius: 3)
                        .frame(width: 28)
                    // The song playing in the accent, unless selected: on the selection's
                    // own accent it would vanish. A speaker says it either way.
                    Text(track.title)
                        .foregroundStyle(player.current?.id == track.id && !selection.contains(track.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                    if player.current?.id == track.id {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption)
                            .foregroundStyle(selection.contains(track.id) ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                            .accessibilityLabel(Text("Now Playing"))
                    }
                }
            }
            .width(min: 180, ideal: 320)
            .customizationID("title")
            .disabledCustomizationBehavior(.visibility)
            TableColumn("Artist", value: \.sortArtist) { track in
                Text(track.artistName ?? "").lineLimit(1)
            }
            .width(min: 120, ideal: 200)
            .customizationID("artist")
            TableColumn("Album", value: \.sortAlbum) { track in
                Text(track.parentTitle ?? "").lineLimit(1)
            }
            .width(min: 120, ideal: 220)
            .customizationID("album")
            TableColumn("Year", value: \.sortYear) { track in
                Text(track.parentYear.map { String($0) } ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 44, ideal: 52)
            .customizationID("year")
            TableColumn("Plays", value: \.sortPlays) { track in
                Text(track.viewCount.map { String($0) } ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 44, ideal: 56)
            .customizationID("plays")
            .defaultVisibility(.hidden)
            TableColumn("Time", value: \.sortDuration) { track in
                Text(track.durationSeconds?.minutesSeconds ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(56)
            .customizationID("time")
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
    var sortYear: Int { parentYear ?? 0 }
    var sortPlays: Int { viewCount ?? 0 }
}
