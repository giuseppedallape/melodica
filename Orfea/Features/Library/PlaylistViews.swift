import SwiftUI
import PlexKit

struct PlaylistsView: View {
    @Environment(Library.self) private var library

    var body: some View {
        AsyncContent {
            try await library.server.playlists()
        } content: { playlists in
            ScrollView {
                PageTitle("Playlists")
                    .padding(.top, 20)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: AlbumGrid.minimumWidth), spacing: AlbumGrid.spacing)], spacing: AlbumGrid.spacing + 6) {
                    ForEach(playlists) { playlist in
                        PlexLink(item: playlist, context: "playlists") {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(path: playlist.artworkPath, size: 360)
                                    .zoomSourceHere()
                                    .cardHoverControls(for: playlist)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(playlist.title)
                                        .font(AlbumCard.font)
                                        .lineLimit(1)
                                    if let count = playlist.leafCount {
                                        Text("\(count) songs")
                                            .font(AlbumCard.font)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressableCard)
                        .playbackContextMenu(for: playlist)
                    }
                }
                .padding(.horizontal, ShelfMetrics.margin)
                .padding(.vertical, 20)
            }
            .overlay {
                if playlists.isEmpty {
                    ContentUnavailableView(
                        "No Playlists",
                        systemImage: "music.note.list",
                        description: Text("Playlists made in Plex, or in another app on your server, show up here.")
                    )
                }
            }
        }
        .tabTitle("Playlists")
    }
}

/// A playlist, like an album page: the cover's colour, header at once, tracks below
/// with their artwork and a "…" menu each.
struct PlaylistDetailView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player

    let playlist: PlexMetadata

    @Environment(\.isWide) private var isWide
    @State private var tracks: [PlexMetadata]?
    @State private var loadError: String?
    @State private var palette: ArtworkPalette?

    init(playlist: PlexMetadata) {
        self.playlist = playlist
        _palette = State(initialValue: PaletteCache.shared.immediate(playlist.artworkPath))
    }

    var body: some View {
        List {
            header
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: margin, bottom: isWide ? 28 : 18, trailing: margin))
                .listRowBackground(Color.clear)

            if let tracks {
                ForEach(tracks) { track in
                    TrackListRow(track: track, tracks: tracks, showsArtwork: true)
                        .listRowInsets(.horizontal, rowMargin)
                }
                footer(tracks)
                    .listRowInsets(.horizontal, margin)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                LoadingSection(error: loadError) { await load() }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .densityRows()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .animation(.easeOut(duration: 0.25), value: tracks == nil)
        .playbackToolbarMenu(for: playlist)
        .artworkTinted(palette)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if tracks == nil { await load() }
        }
        .task {
            guard palette == nil else { return }
            palette = await PaletteCache.shared.palette(for: playlist.artworkPath, library: library)
        }
    }

    private func load() async {
        loadError = nil
        do {
            tracks = try await library.server.playlistItems(playlist.ratingKey)
        } catch {
            loadError = error.localizedDescription
        }
    }

    private var header: some View {
        DetailHeader(artworkPath: playlist.artworkPath, title: playlist.title) {
            if let summary = playlist.summary, !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        } info: {
            EmptyView()
        } buttons: {
            if isWide {
                PlayCapsuleButton(palette: palette) {
                    if let tracks { player.play(tracks) }
                }
                shuffleButton
            } else {
                shuffleButton
                PlayCapsuleButton(palette: palette) {
                    if let tracks { player.play(tracks) }
                }
            }
            if let tracks {
                DownloadToolbarButton(tracks: tracks, diameter: RoundGlassButton.defaultDiameter)
            } else {
                RoundGlassButton(title: "Download", systemImage: "arrow.down") {}
                    .disabled(true)
            }
            #if os(macOS)
            HeaderMoreMenu(item: playlist)
            #endif
        }
    }

    private var shuffleButton: some View {
        RoundGlassButton(title: "Shuffle", systemImage: "shuffle") {
            if let tracks { player.play(tracks, shuffled: true) }
        }
    }

    private var margin: CGFloat { PageMargin.horizontal(isWide: isWide) }
    /// The Mac's rows pad their hover highlight: they start that much further out.
    private var rowMargin: CGFloat { margin - PageMargin.rowHighlightInset }

    private func footer(_ tracks: [PlexMetadata]) -> some View {
        let minutes = Int(tracks.compactMap(\.durationSeconds).reduce(0, +) / 60)
        return Text("\(tracks.count) songs, \(minutes) minutes")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .padding(.bottom, 24)
    }
}
