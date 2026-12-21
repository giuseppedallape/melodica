import SwiftUI
import PlexKit

// MARK: - Library

extension Library {
    /// Playlists songs can be added to: Plex's smart playlists fill themselves.
    var editablePlaylists: [PlexMetadata] {
        playlists.filter(\.isEditablePlaylist)
    }

    func reloadPlaylists() async {
        guard let list = try? await server.playlists() else { return }
        playlists = list
        playlistsLoaded = true
    }

    /// The playlist as last listed: its title and artwork follow renames and new songs.
    func current(_ playlist: PlexMetadata) -> PlexMetadata {
        playlists.first { $0.ratingKey == playlist.ratingKey } ?? playlist
    }

    private func changed(_ id: String) async {
        playlistRevisions[id, default: 0] += 1
        await reloadPlaylists()
    }

    func createPlaylist(_ title: String, with tracks: [PlexMetadata]) async throws -> PlexMetadata? {
        let created = try await server.createPlaylist(title: title, trackIDs: tracks.map(\.ratingKey))
        await reloadPlaylists()
        return created
    }

    func add(_ tracks: [PlexMetadata], to playlist: PlexMetadata) async throws {
        try await server.addToPlaylist(playlist.ratingKey, trackIDs: tracks.map(\.ratingKey))
        await changed(playlist.ratingKey)
    }

    func remove(at positions: IndexSet, from playlist: PlexMetadata) async throws {
        try await server.removeFromPlaylist(playlist.ratingKey, at: positions)
        await changed(playlist.ratingKey)
    }

    func move(in playlist: PlexMetadata, from: Int, to: Int) async throws {
        try await server.movePlaylistItem(playlist.ratingKey, from: from, to: to)
        await changed(playlist.ratingKey)
    }

    func rename(_ playlist: PlexMetadata, to title: String) async throws {
        try await server.renamePlaylist(playlist.ratingKey, title: title)
        await reloadPlaylists()
    }

    func delete(_ playlist: PlexMetadata) async throws {
        try await server.deletePlaylist(playlist.ratingKey)
        playlists.removeAll { $0.ratingKey == playlist.ratingKey }
        if pins.contains(playlist) { pins.toggle(playlist) }
        await reloadPlaylists()
    }
}

extension PlexMetadata {
    var isEditablePlaylist: Bool { kind == .playlist && smart != true }
}

// MARK: - Asking for names

/// What the window is asking about a playlist: a name for a new one, a new name, or
/// whether to delete it. Each window (and Now Playing, over it) has its own.
@Observable
final class PlaylistEditor {
    enum Request: Identifiable {
        case create(tracks: [PlexMetadata])
        case rename(PlexMetadata)
        case delete(PlexMetadata)

        var id: String {
            switch self {
            case .create: "create"
            case .rename(let playlist): "rename-\(playlist.ratingKey)"
            case .delete(let playlist): "delete-\(playlist.ratingKey)"
            }
        }
    }

    var request: Request?
    var name = ""
    /// The playlist just made from a page's "New Playlist", to open.
    var created: PlexMetadata?

    func newPlaylist(with tracks: [PlexMetadata] = []) {
        name = ""
        request = .create(tracks: tracks)
    }

    func rename(_ playlist: PlexMetadata) {
        name = playlist.title
        request = .rename(playlist)
    }

    func delete(_ playlist: PlexMetadata) {
        request = .delete(playlist)
    }
}

extension View {
    /// Gives the views inside a `PlaylistEditor`, and asks what it asks.
    func playlistEditing() -> some View {
        modifier(PlaylistEditingHost())
    }
}

private struct PlaylistEditingHost: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @State private var editor = PlaylistEditor()

    func body(content: Content) -> some View {
        @Bindable var editor = editor
        content
            .environment(editor)
            .alert(title, isPresented: asksName, presenting: editor.request) { request in
                TextField("Playlist Name", text: $editor.name)
                Button("Cancel", role: .cancel) {}
                Button(confirmTitle(request)) { commit(request) }
                    .disabled(trimmedName.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
            .alert(deleteTitle, isPresented: asksDelete, presenting: editor.request) { request in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { commit(request) }
            } message: { _ in
                Text("It's deleted from the server, for every app.")
            }
    }

    private var trimmedName: String { editor.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var asksName: Binding<Bool> {
        Binding {
            switch editor.request {
            case .create, .rename: true
            default: false
            }
        } set: { if !$0 { editor.request = nil } }
    }

    private var asksDelete: Binding<Bool> {
        Binding {
            if case .delete = editor.request { true } else { false }
        } set: { if !$0 { editor.request = nil } }
    }

    private var title: LocalizedStringKey {
        if case .rename = editor.request { "Rename Playlist" } else { "New Playlist" }
    }

    private var deleteTitle: Text {
        if case .delete(let playlist) = editor.request {
            Text("Delete “\(playlist.title)”?")
        } else {
            Text("Delete Playlist?")
        }
    }

    private func confirmTitle(_ request: PlaylistEditor.Request) -> LocalizedStringKey {
        if case .rename = request { "Rename" } else { "Create" }
    }

    private func commit(_ request: PlaylistEditor.Request) {
        let name = trimmedName
        let editor = editor
        Task {
            do {
                switch request {
                case .create(let tracks):
                    guard !name.isEmpty else { return }
                    let created = try await library.createPlaylist(name, with: tracks)
                    if tracks.isEmpty {
                        editor.created = created
                    } else {
                        player.showNotice(.addedToPlaylist)
                    }
                case .rename(let playlist):
                    guard !name.isEmpty, name != playlist.title else { return }
                    try await library.rename(playlist, to: name)
                case .delete(let playlist):
                    try await library.delete(playlist)
                }
            } catch {
                player.showNotice(.playlistUnchanged)
            }
        }
    }
}

// MARK: - Menus

/// Removes the song a row stands for from the playlist on screen.
extension EnvironmentValues {
    @Entry var removeFromPlaylist: (() -> Void)?
}

/// "Add to Playlist": a new one, or one of the server's.
struct AddToPlaylistMenu: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(PlaylistEditor.self) private var editor

    let item: PlexMetadata

    var body: some View {
        Menu("Add to Playlist", systemImage: "text.badge.plus") {
            Button("New Playlist…", systemImage: "plus") {
                load { editor.newPlaylist(with: $0) }
            }
            let playlists = library.editablePlaylists.filter { $0.ratingKey != item.ratingKey }
            if !playlists.isEmpty {
                Divider()
                ForEach(playlists) { playlist in
                    Button(playlist.title) {
                        load { tracks in
                            Task {
                                do {
                                    try await library.add(tracks, to: playlist)
                                    player.showNotice(.addedToPlaylist)
                                } catch {
                                    player.showNotice(.playlistUnchanged)
                                }
                            }
                        }
                    }
                }
            }
        }
        .task {
            if !library.playlistsLoaded { await library.reloadPlaylists() }
        }
    }

    private func load(_ action: @escaping ([PlexMetadata]) -> Void) {
        let library = library
        let item = item
        Task {
            let tracks = (try? await library.tracks(for: item)) ?? []
            guard !tracks.isEmpty else { return }
            action(tracks)
        }
    }
}
