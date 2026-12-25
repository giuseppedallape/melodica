import SwiftUI
import PlexKit

// MARK: - Artists

struct WatchArtistsView: View {
    @Environment(WatchModel.self) private var model
    @State private var sections: [LetterSection]?

    var body: some View {
        LetterList(sections: sections) { artist in
            NavigationLink {
                WatchArtistView(artist: artist)
            } label: {
                HStack(spacing: 10) {
                    WatchArtwork(path: artist.thumb, size: 36, isCircle: true)
                    Text(artist.title).lineLimit(2)
                }
            }
        }
        .navigationTitle("Artists")
        .task {
            guard let library = model.server?.libraryID else { return }
            for await artists in model.list("artists-\(library)", maxAge: CachePolicy.library, fetch: {
                try await $0.artists(limit: nil)
            }) {
                sections = LetterSection.group(artists)
            }
        }
    }
}

/// An artist: play everything, or pick one of the albums (newest first).
struct WatchArtistView: View {
    @Environment(WatchModel.self) private var model
    @Environment(PlayerController.self) private var player
    let artist: PlexMetadata

    @State private var albums: [PlexMetadata]?
    @State private var isStarting = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    WatchArtwork(path: artist.thumb, size: 100, isCircle: true)
                    Text(artist.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)

                HStack {
                    Button { start(shuffled: false) } label: {
                        Image(systemName: "play.fill")
                    }
                    .accessibilityLabel(Text("Play"))
                    Button { start(shuffled: true) } label: {
                        Image(systemName: "shuffle")
                    }
                    .accessibilityLabel(Text("Shuffle"))
                }
                .buttonStyle(.bordered)
                .disabled(isStarting)
                .listRowBackground(Color.clear)
            }

            if let albums {
                ForEach(albums) { album in
                    NavigationLink {
                        WatchTrackListView(album: album)
                    } label: {
                        WatchItemRow(item: album, subtitle: album.year.map(String.init))
                    }
                }
            } else {
                ProgressView()
            }
        }
        .artworkBackground(artist.thumb)
        .task {
            for await items in model.list("artist-\(artist.ratingKey)", maxAge: CachePolicy.artist, fetch: {
                try await $0.albums(ofArtist: artist.ratingKey)
            }) {
                albums = items.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
            }
        }
    }

    private func start(shuffled: Bool) {
        isStarting = true
        Task {
            let tracks = await model.items("artist-tracks-\(artist.ratingKey)", maxAge: CachePolicy.artist) {
                try await $0.allTracks(of: artist.ratingKey)
            }
            player.play(tracks, shuffled: shuffled, source: .artist(artist.ratingKey))
            isStarting = false
        }
    }
}

// MARK: - Albums

struct WatchAlbumsView: View {
    @Environment(WatchModel.self) private var model
    @State private var sections: [LetterSection]?

    var body: some View {
        LetterList(sections: sections) { album in
            NavigationLink {
                WatchTrackListView(album: album)
            } label: {
                WatchItemRow(item: album)
            }
        }
        .navigationTitle("Albums")
        .task {
            guard let library = model.server?.libraryID else { return }
            for await albums in model.list("albums-\(library)", maxAge: CachePolicy.library, fetch: {
                try await $0.albums(start: 0, limit: nil)
            }) {
                sections = LetterSection.group(albums)
            }
        }
    }
}

// MARK: - Playlists

struct WatchPlaylistsView: View {
    @Environment(WatchModel.self) private var model
    @State private var playlists: [PlexMetadata]?

    var body: some View {
        List {
            if let playlists {
                ForEach(playlists) { playlist in
                    NavigationLink {
                        WatchTrackListView(playlist: playlist)
                    } label: {
                        WatchItemRow(item: playlist)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Playlists")
        .task {
            for await items in model.list("playlists", maxAge: CachePolicy.library, fetch: {
                try await $0.playlists()
            }) {
                playlists = items
            }
        }
    }
}

// MARK: - Building blocks

/// A long list split by initial, built for the Digital Crown.
///
/// Turn the Crown fast (or tap a letter header, or the A–Z button) and the list switches
/// to letter mode: each Crown detent is a letter, a tap jumps there.
private struct LetterList<Row: View>: View {
    let sections: [LetterSection]?
    @ViewBuilder let row: (PlexMetadata) -> Row

    @State private var tracker = ScrollTracker()
    @State private var picking: PickStart?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let sections {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.items) { item in
                                row(item)
                                    .onAppear { tracker.visible.insert(item.id) }
                                    .onDisappear { tracker.visible.remove(item.id) }
                            }
                        } header: {
                            Button {
                                picking = PickStart(letter: section.letter)
                            } label: {
                                Text(section.letter)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, offset in
                guard picking == nil, let sections, sections.count > 1, tracker.isSpinning(at: offset) else { return }
                picking = PickStart(letter: tracker.currentLetter(in: sections))
            }
            .toolbar {
                if let sections, sections.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            picking = PickStart(letter: tracker.currentLetter(in: sections))
                        } label: {
                            Image(systemName: "textformat.abc")
                        }
                        .accessibilityLabel(Text("Jump to Letter"))
                    }
                }
            }
            .fullScreenCover(item: $picking) { start in
                LetterPicker(letters: sections?.map(\.letter) ?? [], start: start.letter) { letter in
                    picking = nil
                    tracker.reset()
                    guard let first = sections?.first(where: { $0.letter == letter })?.items.first else { return }
                    proxy.scrollTo(first.id, anchor: .top)
                }
            }
        }
    }
}

private struct PickStart: Identifiable {
    let letter: String
    var id: String { letter }
}

/// Watches the list's scrolling: which rows are on screen, and whether the Crown is
/// being spun fast (a sustained high speed, unlike a short finger flick).
private final class ScrollTracker {
    var visible: Set<String> = []
    private var lastOffset: CGFloat?
    private var lastTime: TimeInterval = 0
    private var fastSince: TimeInterval?

    /// Points per second, and how long it has to last.
    private let speed: CGFloat = 1500
    private let duration: TimeInterval = 0.35

    func isSpinning(at offset: CGFloat) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer {
            lastOffset = offset
            lastTime = now
        }
        guard let lastOffset, now > lastTime else { return false }
        let velocity = abs(offset - lastOffset) / (now - lastTime)
        // Ignore frames far apart (a pause, not a speed).
        guard velocity > speed, now - lastTime < 0.2 else {
            fastSince = nil
            return false
        }
        let since = fastSince ?? now
        fastSince = since
        return now - since >= duration
    }

    func reset() {
        lastOffset = nil
        fastSince = nil
    }

    /// The letter of the topmost row on screen.
    func currentLetter(in sections: [LetterSection]) -> String {
        sections.first { section in section.items.contains { visible.contains($0.id) } }?.letter
            ?? sections.first?.letter ?? "A"
    }
}

/// Letter mode: one Crown detent per letter, tap to jump.
private struct LetterPicker: View {
    let letters: [String]
    let onPick: (String?) -> Void

    @State private var position: Double
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(letters: [String], start: String, onPick: @escaping (String?) -> Void) {
        self.letters = letters
        self.onPick = onPick
        _position = State(initialValue: Double(letters.firstIndex(of: start) ?? 0))
    }

    private var index: Int { min(max(Int(position.rounded()), 0), max(letters.count - 1, 0)) }

    var body: some View {
        VStack(spacing: 4) {
            Text(neighbor(-1))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(letters.isEmpty ? "" : letters[index])
                .font(.system(size: 80, weight: .bold, design: .rounded))
                .foregroundStyle(.tint)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.15), value: index)
            Text(neighbor(1))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .focusable()
        .focused($isFocused)
        .digitalCrownRotation(
            $position,
            from: 0,
            through: Double(max(letters.count - 1, 0)),
            by: 1,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onTapGesture {
            onPick(letters.isEmpty ? nil : letters[index])
        }
        .onAppear { isFocused = true }
        .accessibilityLabel(Text(letters.isEmpty ? "" : letters[index]))
    }

    private func neighbor(_ offset: Int) -> String {
        let i = index + offset
        return letters.indices.contains(i) ? letters[i] : " "
    }
}

struct WatchItemRow: View {
    let item: PlexMetadata
    var subtitle: String?

    init(item: PlexMetadata, subtitle: String? = nil) {
        self.item = item
        self.subtitle = subtitle ?? item.artistName
    }

    var body: some View {
        HStack(spacing: 10) {
            WatchArtwork(path: item.artworkPath, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .lineLimit(2)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

// MARK: - Tracks

/// An album, playlist or downloaded album: play, shuffle, download, and the tracks.
struct WatchTrackListView: View {
    @Environment(PlayerController.self) private var player
    @Environment(PlexDownloadManager.self) private var downloads
    @Environment(WatchModel.self) private var model

    enum Source {
        /// Already on the Watch (downloads).
        case local([PlexMetadata])
        /// From the server, through the list cache.
        case remote(key: String, maxAge: TimeInterval, fetch: (any MusicServer) async throws -> [PlexMetadata])
    }

    let title: String
    let subtitle: String?
    let artworkPath: String?
    var year: Int?
    /// Albums number their songs; playlists show each song's cover.
    var isAlbum = true
    let source: Source
    /// For the iPhone, when it plays: where the list comes from.
    var remoteSource: RemoteQueueSource = .songs

    @State private var tracks: [PlexMetadata]?

    init(title: String, subtitle: String?, artworkPath: String?, year: Int? = nil, isAlbum: Bool = true, source: Source) {
        self.title = title
        self.subtitle = subtitle
        self.artworkPath = artworkPath
        self.year = year
        self.isAlbum = isAlbum
        self.source = source
    }

    init(album: PlexMetadata) {
        self.init(title: album.title, subtitle: album.artistName, artworkPath: album.artworkPath, year: album.year, source: .remote(
            key: "album-\(album.ratingKey)", maxAge: CachePolicy.album, fetch: { try await $0.children(of: album.ratingKey) }
        ))
        remoteSource = .album(album.ratingKey)
    }

    init(playlist: PlexMetadata) {
        self.init(title: playlist.title, subtitle: nil, artworkPath: playlist.artworkPath, isAlbum: false, source: .remote(
            key: "playlist-\(playlist.ratingKey)", maxAge: CachePolicy.playlist, fetch: { try await $0.playlistItems(playlist.ratingKey) }
        ))
        remoteSource = .playlist(playlist.ratingKey)
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)

                if let tracks, !tracks.isEmpty {
                    HStack {
                        Button {
                            play(tracks)
                        } label: {
                            Image(systemName: "play.fill")
                        }
                        .accessibilityLabel(Text("Play"))
                        Button {
                            play(tracks, shuffled: true)
                        } label: {
                            Image(systemName: "shuffle")
                        }
                        .accessibilityLabel(Text("Shuffle"))
                        downloadButton(tracks)
                    }
                    .buttonStyle(.bordered)
                    .listRowBackground(Color.clear)
                }
            }

            if let tracks {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    Button {
                        play(tracks, startingAt: index)
                    } label: {
                        row(track, number: track.index ?? index + 1)
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .artworkBackground(artworkPath)
        .task {
            switch source {
            case .local(let items):
                tracks = items
            case let .remote(key, maxAge, fetch):
                for await items in model.list(key, maxAge: maxAge, fetch: fetch) {
                    tracks = items
                }
            }
        }
    }

    /// Downloads play on the Watch; the rest where the Watch plays.
    private func play(_ tracks: [PlexMetadata], startingAt index: Int = 0, shuffled: Bool = false) {
        var localOnly = false
        if case .local = source { localOnly = true }
        player.play(tracks, startingAt: index, shuffled: shuffled, source: remoteSource, localOnly: localOnly)
    }

    private var header: some View {
        VStack(spacing: 4) {
            WatchArtwork(path: artworkPath, size: 120)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                .padding(.bottom, 4)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.tint)
                    .multilineTextAlignment(.center)
            }
            if let details {
                Text(details)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// "2010 · 9 songs · 42 min"
    private var details: String? {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        if let tracks, !tracks.isEmpty {
            parts.append(String(localized: "\(tracks.count) songs"))
            let seconds = tracks.compactMap(\.durationSeconds).reduce(0, +)
            if seconds >= 60 {
                parts.append(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func row(_ track: PlexMetadata, number: Int) -> some View {
        let isCurrent = player.current?.id == track.id
        return HStack(spacing: 8) {
            Group {
                if isCurrent {
                    PlayingGlyph(isPlaying: player.isPlaying)
                } else if isAlbum {
                    Text(number, format: .number)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    WatchArtwork(path: track.artworkPath, size: 30)
                }
            }
            .frame(minWidth: isAlbum ? 18 : 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .lineLimit(2)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if let line = secondLine(track) {
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 2)
            indicator(for: track)
        }
    }

    /// The artist when it isn't the album's, then the length: "Fabrizio De André · 3:42".
    private func secondLine(_ track: PlexMetadata) -> String? {
        var parts: [String] = []
        if let artist = isAlbum ? track.originalTitle : track.artistName { parts.append(artist) }
        if let seconds = track.durationSeconds {
            parts.append(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func downloadButton(_ tracks: [PlexMetadata]) -> some View {
        switch downloads.state(of: tracks) {
        case nil:
            Button {
                downloads.download(tracks)
            } label: {
                Image(systemName: "arrow.down")
            }
            .disabled(model.phase != .ready)
            .accessibilityLabel(Text("Download"))
        case .downloading(let progress):
            Gauge(value: progress) {
                EmptyView()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(.accentColor)
            .scaleEffect(0.5)
            .frame(maxWidth: .infinity)
        case .downloaded:
            Button(role: .destructive) {
                downloads.remove(tracks)
            } label: {
                Image(systemName: "checkmark.circle.fill")
            }
            .accessibilityLabel(Text("Remove Download"))
        }
    }

    @ViewBuilder
    private func indicator(for track: PlexMetadata) -> some View {
        switch downloads.state(of: track) {
        case .downloaded:
            Image(systemName: "arrow.down.circle.fill")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .accessibilityLabel(Text("Downloaded"))
        case .downloading:
            ProgressView()
                .controlSize(.mini)
                .frame(width: 14)
        case nil:
            EmptyView()
        }
    }
}
