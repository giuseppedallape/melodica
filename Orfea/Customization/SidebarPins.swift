import SwiftUI
import PlexKit

/// What the user keeps at hand in the Mac's sidebar: albums, artists and playlists, with
/// their covers. Kept per library, as the keys mean nothing on another server.
@Observable
final class SidebarPins {
    private(set) var items: [PlexMetadata] = []

    @ObservationIgnored private let key: String

    init(serverID: String, libraryID: String) {
        key = "sidebar.pins-\(serverID)-\(libraryID)"
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([PlexMetadata].self, from: data) {
            items = saved
        }
    }

    static func canPin(_ item: PlexMetadata) -> Bool {
        switch item.kind {
        case .album, .artist, .playlist: true
        case .track, nil: false
        }
    }

    func contains(_ item: PlexMetadata) -> Bool { items.contains(item) }

    func toggle(_ item: PlexMetadata) {
        if contains(item) {
            items.removeAll { $0 == item }
        } else if Self.canPin(item) {
            items.append(item)
        }
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        items.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// Titles and covers as they are on the server now. What it can't find stays as it
    /// was: it may only be out of reach.
    func refresh(from server: any MusicServer, playlists: [PlexMetadata]) async {
        for item in items {
            let current = item.kind == .playlist
                ? playlists.first { $0 == item }
                : try? await server.item(item.ratingKey)
            guard !Task.isCancelled else { return }
            if let current, let index = items.firstIndex(of: item) { items[index] = current }
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
}
