import SwiftUI
import PlexKit

struct PlaylistsView: View {
    @Environment(Library.self) private var library
    @Environment(PlaylistEditor.self) private var editor: PlaylistEditor?
    @Environment(\.openPage) private var openPage

    var body: some View {
        Group {
            if library.playlistsLoaded {
                grid(library.playlists)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await library.reloadPlaylists() }
        .toolbar {
            if let editor {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Playlist", systemImage: "plus") { editor.newPlaylist() }
                }
            }
        }
        // A playlist made here opens, ready for songs.
        .onChange(of: editor?.created?.ratingKey) {
            if let created = editor?.created {
                editor?.created = nil
                openPage(created)
            }
        }
        .tabTitle("Playlists")
    }

    private func grid(_ playlists: [PlexMetadata]) -> some View {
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
                    ContentUnavailableView {
                        Label("No Playlists", systemImage: "music.note.list")
                    } description: {
                        Text("Make one here, or add songs to a new playlist from their menu.")
                    } actions: {
                        if let editor {
                            Button("New Playlist") { editor.newPlaylist() }
                                .buttonStyle(.glassProminent)
                                .controlSize(.large)
                        }
                    }
                }
            }
    }
}

/// A playlist, like an album page: the cover's colour, header at once, tracks below
/// with their artwork and a "…" menu each.
struct PlaylistDetailView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player

    let playlist: PlexMetadata

    @Environment(\.isWide) private var isWide
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [Entry]?
    @State private var loadError: String?
    @State private var palette: ArtworkPalette?
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    /// One song in the playlist: the same song can be there twice.
    private struct Entry: Identifiable {
        let id: Int
        let track: PlexMetadata
    }

    private var tracks: [PlexMetadata]? { entries?.map(\.track) }
    /// As last listed: renames and new covers show at once.
    private var shown: PlexMetadata { library.current(playlist) }
    private var canEdit: Bool { shown.isEditablePlaylist }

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

            if let entries, let tracks {
                rows(entries, tracks)
                Group {
                    if tracks.isEmpty { emptyNote } else { footer(tracks) }
                }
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
        .animation(.easeOut(duration: 0.25), value: entries == nil)
        .playbackToolbarMenu(for: shown)
        #if os(iOS)
        .environment(\.editMode, $editMode)
        .toolbar {
            if canEdit, entries?.isEmpty == false {
                ToolbarItem(placement: .primaryAction) {
                    Button(editMode.isEditing ? "Done" : "Edit") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .fontWeight(editMode.isEditing ? .semibold : nil)
                }
            }
        }
        #endif
        .artworkTinted(palette)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Again whenever its songs change, here or from a menu elsewhere.
        .task(id: library.playlistRevisions[playlist.ratingKey]) { await load() }
        // Deleted: nothing left to show.
        .onChange(of: library.playlists.map(\.ratingKey)) { _, keys in
            if library.playlistsLoaded, !keys.contains(playlist.ratingKey) { dismiss() }
        }
        .task {
            guard palette == nil else { return }
            palette = await PaletteCache.shared.palette(for: playlist.artworkPath, library: library)
        }
    }

    private func rows(_ entries: [Entry], _ tracks: [PlexMetadata]) -> some View {
        let removal: ((IndexSet) -> Void)? = canEdit ? { remove($0) } : nil
        let moving: ((IndexSet, Int) -> Void)? = canEdit ? { move($0, $1) } : nil
        return ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            row(entry, at: index, in: tracks)
        }
        .onDelete(perform: removal)
        .onMove(perform: moving)
    }

    private func row(_ entry: Entry, at index: Int, in tracks: [PlexMetadata]) -> some View {
        let removal: (() -> Void)? = canEdit ? { remove(IndexSet(integer: index)) } : nil
        return TrackListRow(track: entry.track, tracks: tracks, showsArtwork: true)
            .listRowInsets(.horizontal, rowMargin)
            .environment(\.removeFromPlaylist, removal)
    }

    /// A playlist just made: how songs get in.
    private var emptyNote: some View {
        VStack(spacing: 6) {
            Text("No Songs Yet")
                .font(.headline)
            Text("Add songs, albums or other playlists from their menu, with Add to Playlist.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func load() async {
        loadError = nil
        do {
            let tracks = try await library.server.playlistItems(playlist.ratingKey)
            entries = tracks.enumerated().map { Entry(id: $0.offset, track: $0.element) }
        } catch {
            if entries == nil { loadError = error.localizedDescription }
        }
    }

    /// At once on screen, then on the server; if it refuses, the server's list comes back.
    private func remove(_ offsets: IndexSet) {
        withAnimation { entries?.remove(atOffsets: offsets) }
        Task {
            do { try await library.remove(at: offsets, from: playlist) } catch { await failed() }
        }
    }

    private func move(_ source: IndexSet, _ destination: Int) {
        guard let from = source.first, source.count == 1 else { return }
        entries?.move(fromOffsets: source, toOffset: destination)
        let to = destination > from ? destination - 1 : destination
        guard to != from else { return }
        Task {
            do { try await library.move(in: playlist, from: from, to: to) } catch { await failed() }
        }
    }

    private func failed() async {
        player.showNotice(.playlistUnchanged)
        await load()
    }

    private var header: some View {
        DetailHeader(artworkPath: shown.artworkPath, title: shown.title) {
            if let summary = shown.summary, !summary.isEmpty {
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
                .disabled(tracks?.isEmpty != false)
                shuffleButton
            } else {
                shuffleButton
                PlayCapsuleButton(palette: palette) {
                    if let tracks { player.play(tracks) }
                }
                .disabled(tracks?.isEmpty != false)
            }
            if let tracks, !tracks.isEmpty {
                DownloadToolbarButton(tracks: tracks, diameter: RoundGlassButton.defaultDiameter)
            } else {
                RoundGlassButton(title: "Download", systemImage: "arrow.down") {}
                    .disabled(true)
            }
            #if os(macOS)
            HeaderMoreMenu(item: shown)
            #endif
        }
    }

    private var shuffleButton: some View {
        RoundGlassButton(title: "Shuffle", systemImage: "shuffle") {
            if let tracks { player.play(tracks, shuffled: true) }
        }
        .disabled(tracks?.isEmpty != false)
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
