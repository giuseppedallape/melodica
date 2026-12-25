import SwiftUI
import PlexKit

/// One kind of an artist's releases (albums, singles, live) on their page: a row of covers to scroll, or "exposed", every album
/// with its details and all its songs below it. "See All" opens them on their own page.
struct ArtistAlbumsSection: View {
    @Environment(\.openPage) private var openPage

    let artist: PlexMetadata
    let kind: ReleaseKind
    let albums: [PlexMetadata]
    let margin: CGFloat

    /// Remembered per kind: whoever likes them exposed sees them so on every artist.
    @AppStorage private var exposed: Bool

    init(artist: PlexMetadata, kind: ReleaseKind, albums: [PlexMetadata], margin: CGFloat) {
        self.artist = artist
        self.kind = kind
        self.albums = albums
        self.margin = margin
        _exposed = AppStorage(wrappedValue: false, kind.exposedKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: exposed ? 18 : 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(kind.title)
                    .font(.title2.bold())
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.smooth) { exposed.toggle() }
                    } label: {
                        Label(exposed ? "Collapse" : "Expose", systemImage: exposed ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    Button {
                        openPage(ArtistAlbumsPage(artist: artist, kind: kind, albums: albums))
                    } label: {
                        Label("See All", systemImage: "chevron.forward")
                            .labelStyle(.titleOnly)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(.horizontal, margin)

            if exposed {
                ExposedAlbums(artist: artist, albums: albums)
                    .padding(.horizontal, margin)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                shelf
                    .transition(.opacity)
            }
        }
    }

    private var shelf: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(albums) { album in
                    PlexLink(item: album, context: "artistAlbums") {
                        AlbumCard(album: album, showsArtist: false)
                            .frame(width: 160)
                    }
                    .buttonStyle(.pressableCard)
                    .playbackContextMenu(for: album)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

/// Every album of an artist, newest first, each with its cover, year, length and songs:
/// a whole discography to read down and play from anywhere.
struct ExposedAlbums: View {
    @Environment(Library.self) private var library

    let artist: PlexMetadata
    let albums: [PlexMetadata]

    @State private var tracks: [String: [PlexMetadata]]?
    @State private var failed = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 30) {
            ForEach(albums) { album in
                ExposedAlbum(album: album, tracks: tracks?[album.ratingKey])
            }
        }
        .task(id: artist.ratingKey) {
            guard tracks == nil else { return }
            // One request for the whole discography, sorted out by album here.
            guard let all = try? await library.server.allTracks(of: artist.ratingKey) else {
                failed = true
                return
            }
            let grouped = Dictionary(grouping: all) { $0.parentRatingKey ?? "" }
                .mapValues { $0.sorted { ($0.parentIndex ?? 1, $0.index ?? 0) < ($1.parentIndex ?? 1, $1.index ?? 0) } }
            withAnimation(.smooth) { tracks = grouped }
        }
    }
}

private struct ExposedAlbum: View {
    @Environment(PlayerModel.self) private var player

    let album: PlexMetadata
    let tracks: [PlexMetadata]?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                PlexLink(item: album, context: "exposedAlbums") {
                    ArtworkView(path: album.artworkPath, size: 110, cornerRadius: 8)
                        .frame(width: 110)
                        .zoomSourceHere()
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                }
                .buttonStyle(.pressableCard)
                .playbackContextMenu(for: album)

                VStack(alignment: .leading, spacing: 4) {
                    Text(album.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(spacing: 10) {
                        Button {
                            if let tracks { player.play(tracks) }
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .padding(.horizontal, 6)
                        }
                        .buttonStyle(.glass)
                        Button {
                            if let tracks { player.play(tracks, shuffled: true) }
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.glass)
                    }
                    .controlSize(.small)
                    .font(.subheadline.weight(.semibold))
                    .disabled(tracks == nil)
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }

            if let tracks {
                VStack(spacing: 0) {
                    ForEach(tracks) { track in
                        Button {
                            player.play(tracks, startingAt: tracks.firstIndex(of: track) ?? 0)
                        } label: {
                            TrackRow(track: track)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                        .playbackContextMenu(for: track)
                        if track != tracks.last {
                            Divider().padding(.leading, 36)
                        }
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
    }

    /// "1983 · 9 songs · 42 min"
    private var details: String {
        var parts: [String] = []
        if let year = album.year { parts.append(String(year)) }
        let count = tracks?.count ?? album.leafCount
        if let count { parts.append(String(localized: "\(count) songs")) }
        if let tracks {
            let seconds = tracks.compactMap(\.durationSeconds).reduce(0, +)
            if seconds > 0 {
                parts.append(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// "See All": an artist's albums on their own page, as covers or exposed.
struct ArtistAlbumsPage: Hashable {
    let artist: PlexMetadata
    let kind: ReleaseKind
    let albums: [PlexMetadata]
}

struct ArtistAlbumsView: View {
    let page: ArtistAlbumsPage

    @AppStorage private var exposed: Bool
    @Environment(\.isWide) private var isWide

    init(page: ArtistAlbumsPage) {
        self.page = page
        _exposed = AppStorage(wrappedValue: false, page.kind.exposedKey)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                #if os(macOS)
                PageTitle(page.kind.title)
                #endif
                if exposed {
                    ExposedAlbums(artist: page.artist, albums: page.albums)
                        .padding(.horizontal, PageMargin.horizontal(isWide: isWide))
                } else {
                    AlbumGrid(albums: page.albums, showsArtist: false, context: "artistAllAlbums")
                }
            }
            .padding(.vertical)
            .animation(.smooth, value: exposed)
        }
        .navigationTitle(page.kind.title)
        #if os(iOS)
        .navigationSubtitle(page.artist.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("View As", selection: $exposed) {
                    Label("Grid", systemImage: "square.grid.2x2").tag(false)
                    Label("Expose", systemImage: "rectangle.expand.vertical").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        #endif
    }
}

extension ReleaseKind {
    var title: LocalizedStringKey {
        switch self {
        case .album: "Albums"
        case .single: "Singles & EPs"
        case .live: "Live Albums"
        }
    }

    fileprivate var exposedKey: String {
        switch self {
        case .album: "artist.albums.exposed"
        case .single: "artist.singles.exposed"
        case .live: "artist.live.exposed"
        }
    }
}
