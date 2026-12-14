import SwiftUI
import PlexKit
#if os(iOS)
import WidgetKit
#endif

/// Keeps the widgets' snapshot current: the song playing (on every change of song or
/// of play/pause) and the library's shelves (when the app opens). Covers are saved small
/// beside it, so the widgets never wait for the server.
@MainActor
final class WidgetSync {
    static let shared = WidgetSync()

    private var snapshot = WidgetStore.read()
    private var refreshing = false
    private var followUp: Task<Void, Never>?
    private var pendingKinds: Set<String> = []

    // MARK: Now playing

    func playerChanged(_ player: PlayerModel, library: Library) {
        follow(library)
        guard let track = player.current else { return } // the last song stays, to resume
        let path = track.artworkPath
        let albumKey = track.parentRatingKey
        snapshot.nowPlaying = WidgetTrack(
            key: track.ratingKey,
            title: track.title,
            artist: track.artistName,
            album: track.parentTitle,
            albumKey: albumKey,
            artistKey: track.grandparentRatingKey,
            duration: player.duration,
            elapsed: player.elapsed,
            at: .now,
            isPlaying: player.isPlaying,
            colors: PaletteCache.shared.immediate(path).map(WidgetColors.init)
        )
        save(reloading: [WidgetKinds.nowPlaying])
        reloadControls()

        Task {
            await saveCover(path, key: albumKey, library: library)
            // Colours worked out after the fact: the widget gets them on the next draw.
            if snapshot.nowPlaying?.colors == nil, snapshot.nowPlaying?.key == track.ratingKey,
               let palette = await PaletteCache.shared.palette(for: path, library: library) {
                snapshot.nowPlaying?.colors = WidgetColors(palette)
            }
            save(reloading: [WidgetKinds.nowPlaying])
        }
    }

    // MARK: Library

    /// Album of the day, recently played, the month's most played, favourites: from
    /// Home's own feed (shared requests and cache).
    func refreshLibrary(_ library: Library) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        follow(library)

        let ofTheDay = HomeComponent(.albumOfTheDay)
        let recent = HomeComponent(.recentlyPlayed, count: 12)
        let top = HomeComponent(.mostPlayed, count: 6, period: .month, content: .albums)
        await library.home.load([ofTheDay, recent, top])

        var albums: [PlexMetadata] = []
        if let album = library.home.shelf(for: ofTheDay)?.items.first {
            snapshot.albumOfTheDay = await widgetAlbum(album, library: library)
            albums.append(album)
        }
        if let items = library.home.shelf(for: recent)?.items, !items.isEmpty {
            snapshot.recent = await items.asyncMap { await self.widgetAlbum($0, library: library) }
            albums += items
        }
        if let shelf = library.home.shelf(for: top), !shelf.items.isEmpty {
            snapshot.top = await shelf.items.asyncMap { album in
                var item = await self.widgetAlbum(album, library: library)
                item.plays = shelf.plays[album.ratingKey]
                return item
            }
            albums += shelf.items
        }
        snapshot.topIsAllTime = !library.server.capabilities.contains(.playHistory)
        if let favorites = try? await library.server.favoriteTracks(limit: 500) {
            snapshot.favoritesCount = favorites.count
        }
        snapshot.updated = .now
        save(reloading: [WidgetKinds.albumOfTheDay, WidgetKinds.recent, WidgetKinds.top, WidgetKinds.favorites])

        for album in albums {
            await saveCover(album.artworkPath, key: album.ratingKey, library: library)
        }
        save(reloading: [WidgetKinds.albumOfTheDay, WidgetKinds.recent, WidgetKinds.top])
    }

    /// Another server than the snapshot's: its albums and song mean nothing here (their
    /// links would open the wrong thing), so the widgets start over, empty until refreshed.
    private func follow(_ library: Library) {
        let id = library.server.id
        guard snapshot.serverID != id else { return }
        snapshot = WidgetSnapshot()
        snapshot.serverID = id
        save(reloading: [WidgetKinds.nowPlaying, WidgetKinds.albumOfTheDay, WidgetKinds.recent,
                         WidgetKinds.top, WidgetKinds.favorites])
        reloadControls()
    }

    private func widgetAlbum(_ album: PlexMetadata, library: Library) async -> WidgetAlbum {
        let palette = await PaletteCache.shared.palette(for: album.artworkPath, library: library)
        return WidgetAlbum(
            key: album.ratingKey,
            title: album.title,
            artist: album.artistName,
            year: album.year,
            colors: palette.map(WidgetColors.init)
        )
    }

    // MARK: Files

    /// A 600-pixel JPEG of the cover, once per album.
    private func saveCover(_ path: String?, key: String?, library: Library) async {
        guard let file = WidgetStore.cover(for: key), !FileManager.default.fileExists(atPath: file.path),
              let url = library.imageURL(path, points: 200),
              let image = await ImageCache.shared.image(for: url)
        else { return }
        #if canImport(UIKit)
        let data = image.jpegData(compressionQuality: 0.85)
        #else
        let data = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) }
        #endif
        guard let data else { return }
        await Task.detached(priority: .utility) { try? data.write(to: file, options: .atomic) }.value
    }

    /// Written right away (a few KB): after a widget's button, WidgetKit redraws as soon
    /// as the intent returns, and must find the new state already there.
    private func save(reloading kinds: [String]) {
        WidgetStore.write(snapshot)
        #if os(iOS)
        for kind in kinds { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        // Once more shortly after: a button's own redraw can start before this write
        // and swallow the reload above, leaving the widget one step behind.
        pendingKinds.formUnion(kinds)
        followUp?.cancel()
        followUp = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            for kind in pendingKinds { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
            pendingKinds = []
        }
        #endif
    }

    private func reloadControls() {
        #if os(iOS)
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
        #endif
    }
}

extension WidgetColors {
    nonisolated init(_ palette: ArtworkPalette) {
        func rgb(_ value: ArtworkPalette.RGB) -> [Double] { [value.red, value.green, value.blue] }
        self.init(background: rgb(palette.background), corners: palette.corners.map(rgb), isLight: palette.isLight)
    }
}

private extension Array {
    func asyncMap<T>(_ transform: (Element) async -> T) async -> [T] {
        var result: [T] = []
        result.reserveCapacity(count)
        for element in self { result.append(await transform(element)) }
        return result
    }
}
