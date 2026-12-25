import SwiftUI
import PlexKit

/// Opens the studio from any menu. One per window (the full-screen player has its own,
/// since a sheet can't come up from behind it).
@Observable
final class StudioPresenter {
    var item: PlexMetadata?
}

extension View {
    /// "Create Wallpaper…" in the menus inside this view opens the studio over it.
    func presentsStudio() -> some View { modifier(StudioPresentation()) }
}

private struct StudioPresentation: ViewModifier {
    @State private var presenter = StudioPresenter()

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            .sheet(item: $presenter.item) { StudioView(item: $0).softTopEdge() }
    }
}

/// Gathers what the pictures of one song or album are drawn from.
@Observable
final class StudioModel {
    let item: PlexMetadata
    private(set) var content = StudioContent()
    /// Lines of the lyrics worth a picture.
    private(set) var verses: [String] = []
    private(set) var isLoaded = false
    /// 0…1 while the songs are being listened to.
    private(set) var listening: Double?
    private(set) var listenFailed = false
    private(set) var tracks: [PlexMetadata] = []

    /// How much of each song has been heard.
    @ObservationIgnored private var parts: [Double] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    init(item: PlexMetadata) {
        self.item = item
        content.title = item.title
        content.subtitle = item.artistName ?? ""
    }

    /// What can be drawn now; a style that needs listening isn't ready until it's done.
    func has(_ need: StudioNeed) -> Bool {
        switch need {
        case .cover: true
        case .levels: !content.levels.isEmpty
        case .print: content.print != nil
        case .lyrics: !verses.isEmpty
        }
    }

    func choose(verse: String) { content.verse = verse }

    func verse(after current: String?) {
        guard !verses.isEmpty else { return }
        let index = current.flatMap { verses.firstIndex(of: $0) } ?? -1
        content.verse = verses[(index + 1) % verses.count]
    }

    // MARK: Loading

    func load(library: Library?) async {
        guard !isLoaded else { return }
        let path = item.artworkPath
        var image: PlatformImage?
        if let url = library?.imageURL(path, points: 1200) { image = await ImageCache.shared.image(for: url) }
        if image == nil, let path, let file = DownloadFiles.existingArtworkFile(for: path) {
            image = await ImageCache.shared.image(contentsOf: file)
        }
        if image == nil { image = ImageCache.shared.anySize(for: path) }
        if let cover = image?.asCGImage {
            content.cover = cover
            content.pixels = PixelGrid(cover)
        }

        tracks = if item.kind == .track { [item] } else { (try? await library?.tracks(for: item)) ?? [] }
        content.facts = facts()
        isLoaded = true

        if item.kind == .track, let lyrics = await library?.lyrics(for: item) {
            var seen = Set<String>()
            verses = lyrics.lines.map { $0.text.trimmingCharacters(in: .whitespaces) }
                .filter { (6...90).contains($0.count) && seen.insert($0).inserted }
            content.verse = verses.first
        }
        // Songs heard before need no listening.
        let prints = tracks.map { PrintStore.print(for: $0, library: library) }
        if !prints.isEmpty, prints.allSatisfy({ $0 != nil }) { finish(prints.compactMap(\.self)) }
        if content.levels.isEmpty { await loadLevels(library: library) }
    }

    /// The server's own analysis, when it has one: no listening needed.
    private func loadLevels(library: Library?) async {
        let tracks = tracks
        let loaded = await withTaskGroup(of: (Int, [Float]?).self) { group in
            for (index, track) in tracks.enumerated() {
                group.addTask { (index, await WaveformCache.shared.levels(for: track, library: library)) }
            }
            var levels = [[Float]?](repeating: nil, count: tracks.count)
            for await (index, value) in group { levels[index] = value }
            return levels
        }
        // All or nothing: an album missing a song would draw the wrong record.
        if !loaded.isEmpty, loaded.allSatisfy({ $0 != nil }) { content.levels = loaded.compactMap(\.self) }
    }

    private func facts() -> String {
        var parts: [String] = []
        if let year = item.year ?? item.parentYear { parts.append(String(year)) }
        if item.kind != .track, !tracks.isEmpty { parts.append(String(localized: "\(tracks.count) songs")) }
        let seconds = tracks.compactMap(\.durationSeconds).reduce(0, +)
        if item.kind == .track, seconds > 0 {
            parts.append(seconds.minutesSeconds)
        } else if seconds > 0 {
            parts.append(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Listening

    private typealias Opener = @Sendable () async throws -> any AudioTrackSource

    /// How to read `track`, best first: its download; else a light conversion from the
    /// server, asked for twice, then what the player would stream.
    ///
    /// 128 kbps and not less: a picture can't tell it from the original, and the server
    /// takes as long to make a smaller one, which would lose the highest notes.
    private static func openers(for track: PlexMetadata, player: PlayerModel, library: Library?) -> [Opener] {
        let streamed = player.sourceResolver?(track)
        if let streamed, streamed.isLocal { return [streamed.open] }
        guard let server = library?.server else { return [] }
        let light = server.audioSource(for: track, quality: .low, localFile: nil)
        return [light, light] + (streamed.map { [$0.open] } ?? [])
    }

    @concurrent
    private static func print(
        from openers: [Opener], duration: TimeInterval, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> SongPrint {
        for open in openers.dropLast() {
            do {
                return try await SongPrint.listen(to: try await open(), duration: duration, requiresWhole: true, progress: progress)
            } catch {
                // Dropped, cut short or a conversion the server won't do: on to the next.
                try Task.checkCancellation()
            }
        }
        guard let last = openers.last else { throw SongPrint.PrintError.empty }
        return try await SongPrint.listen(to: try await last(), duration: duration, progress: progress)
    }

    /// Reads every song from start to end and keeps its spectrogram for next time.
    func listen(player: PlayerModel, library: Library?) {
        guard listening == nil, !tracks.isEmpty else { return }
        listening = 0
        listenFailed = false
        let tracks = tracks
        task = Task {
            do {
                var prints = tracks.map { PrintStore.print(for: $0, library: library) }
                parts = prints.map { $0 == nil ? 0 : 1 }
                let missing = try prints.indices.filter { prints[$0] == nil }.map { index in
                    let openers = Self.openers(for: tracks[index], player: player, library: library)
                    guard !openers.isEmpty, let duration = tracks[index].durationSeconds else {
                        throw SongPrint.PrintError.empty
                    }
                    return (index: index, openers: openers, duration: duration)
                }
                // A few at a time: most of the wait is the server converting.
                var next = 0
                try await withThrowingTaskGroup(of: (Int, SongPrint).self) { group in
                    while next < missing.count || !group.isEmpty {
                        while next < missing.count, next - prints.count(where: { $0 != nil }) + (tracks.count - missing.count) < 6 {
                            let song = missing[next]
                            next += 1
                            group.addTask {
                                (song.index, try await Self.print(from: song.openers, duration: song.duration) { part in
                                    Task { @MainActor in self.advance(song.index, to: part) }
                                })
                            }
                        }
                        guard let (index, print) = try await group.next() else { break }
                        PrintStore.store(print, for: tracks[index], library: library)
                        prints[index] = print
                    }
                }
                finish(prints.compactMap(\.self))
            } catch {
                // Cancelled by stopListening, which may already have been followed by another start.
                if Task.isCancelled { return }
                listenFailed = true
            }
            listening = nil
        }
    }

    func stopListening() {
        task?.cancel()
        task = nil
        listening = nil
    }

    private func advance(_ index: Int, to part: Double) {
        guard listening != nil, parts.indices.contains(index) else { return }
        parts[index] = max(parts[index], part)
        listening = parts.reduce(0, +) / Double(parts.count)
    }

    private func finish(_ prints: [SongPrint]) {
        content.print = prints.count == 1 ? prints[0] : joined(prints)
        guard content.levels.isEmpty else { return }
        content.levels = prints.map { print in
            let sums = (0..<print.columns).map { column in
                (0..<print.bands).reduce(Float(0)) { $0 + print[column, $1] } / Float(print.bands)
            }
            let low = sums.min() ?? 0, high = max(sums.max() ?? 1, low + 0.05)
            return sums.map { 0.1 + 0.9 * ($0 - low) / (high - low) }
        }
    }

    /// One print for a whole album, each song as long as it lasts.
    private func joined(_ prints: [SongPrint]) -> SongPrint? {
        guard let bands = prints.first?.bands else { return nil }
        let durations = tracks.map { $0.durationSeconds ?? 1 }
        let total = durations.reduce(0, +)
        var values = Data()
        var columns = 0
        for (print, duration) in zip(prints, durations) {
            let count = max(Int((duration / total * 400).rounded()), 2)
            for column in 0..<count {
                let start = print.values.startIndex + column * print.columns / count * bands
                values.append(print.values[start..<(start + bands)])
            }
            columns += count
        }
        return SongPrint(columns: columns, bands: bands, values: values)
    }
}

/// Spectrograms already made, on disk (about 23 KB a song).
private enum PrintStore {
    private static func file(for track: PlexMetadata, library: Library?) -> URL? {
        let folder = URL.cachesDirectory.appending(path: "Prints", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(library?.server.id ?? "offline")-\(track.ratingKey)"
            .map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "_" }.joined()
        return folder.appending(path: name + ".json")
    }

    static func print(for track: PlexMetadata, library: Library?) -> SongPrint? {
        guard let file = file(for: track, library: library), let data = try? Data(contentsOf: file),
              let print = try? JSONDecoder().decode(SongPrint.self, from: data),
              print.columns > 0, print.bands > 0, print.values.count == print.columns * print.bands else { return nil }
        return print
    }

    static func store(_ print: SongPrint, for track: PlexMetadata, library: Library?) {
        guard let file = file(for: track, library: library), let data = try? JSONEncoder().encode(print) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
