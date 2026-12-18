import SwiftUI
import PlexKit

// MARK: Navigation

extension View {
    /// Routes any `PlexMetadata` navigation value to its detail screen.
    func plexDestinations(_ context: PageContext) -> some View {
        navigationDestination(for: PlexPage.self) { page in
            PlexDetail(item: page.item)
                .zoomDestination(page.zoomID)
                .plexPage(context)
        }
        .navigationDestination(for: PlexMetadata.self) { item in
            PlexDetail(item: item)
                .plexPage(context)
        }
        .navigationDestination(for: ArtistAlbumsPage.self) { page in
            ArtistAlbumsView(page: page)
                .plexPage(context)
        }
        .navigationDestination(for: ArtistPage.self) { page in
            ArtistDetailView(artist: page.artist, fallbackArtwork: page.fallbackArtwork)
                #if os(macOS)
                .toolbar(removing: .title)
                #endif
                .plexPage(context)
        }
    }
}

/// The page for an artist, playlist or album.
private struct PlexDetail: View {
    let item: PlexMetadata

    var body: some View {
        Group {
            switch item.kind {
            case .artist: ArtistDetailView(artist: item)
            case .playlist: PlaylistDetailView(playlist: item)
            default: AlbumDetailView(album: item)
            }
        }
        #if os(macOS)
        // The page shows its own big title; the toolbar has the player instead.
        .toolbar(removing: .title)
        #endif
    }
}

// MARK: Album card & shelf

struct AlbumCard: View {
    let album: PlexMetadata
    var showsArtist = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(path: album.artworkPath, size: 360)
                .zoomSourceHere()
                .cardHoverControls(for: album)
            VStack(alignment: .leading, spacing: 1) {
                Text(album.title)
                    .font(Self.font)
                    .lineLimit(1)
                if showsArtist, let artist = album.artistName {
                    Text(artist)
                        .font(Self.font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let year = album.year {
                    Text(String(year))
                        .font(Self.font)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(.rect)
    }

    /// The Mac's body size (13 pt), as Music's grids; the iPhone's subheadline elsewhere.
    #if os(macOS)
    static let font = Font.body
    #else
    static let font = Font.subheadline
    #endif
}

/// A titled horizontal row of albums, like Apple Music's Home shelves.
struct AlbumShelf: View {
    let title: LocalizedStringKey
    /// Unique on the screen: where pages zoom out of (see `PlexLink`).
    let context: String
    let albums: [PlexMetadata]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title2.bold())
                .padding(.horizontal, ShelfMetrics.margin)
            ShelfScrollView {
                LazyHStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(albums) { album in
                        PlexLink(item: album, context: context) {
                            AlbumCard(album: album)
                                .frame(width: Self.cardWidth)
                        }
                        .buttonStyle(.pressableCard)
                        .playbackContextMenu(for: album)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    #if os(macOS)
    private static let cardWidth: CGFloat = 176
    private static let spacing: CGFloat = 20
    #else
    private static let cardWidth: CGFloat = 160
    private static let spacing: CGFloat = 14
    #endif
}

struct AlbumGrid: View {
    let albums: [PlexMetadata]
    var showsArtist = true
    var context = "grid"
    var minimumWidth = Self.minimumWidth

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: Self.spacing)], spacing: Self.spacing + 6) {
            ForEach(albums) { album in
                PlexLink(item: album, context: context) {
                    AlbumCard(album: album, showsArtist: showsArtist)
                }
                .buttonStyle(.pressableCard)
                .playbackContextMenu(for: album)
            }
        }
        .padding(.horizontal, ShelfMetrics.margin)
    }

    #if os(macOS)
    static let minimumWidth: CGFloat = 170
    static let spacing: CGFloat = 22
    #else
    static let minimumWidth: CGFloat = 150
    static let spacing: CGFloat = 16
    #endif
}

// MARK: Tracks

struct TrackRow: View {
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings

    let track: PlexMetadata
    /// Album view shows the track number; lists show artwork.
    var showsArtwork = false
    /// Album pages leave it out, like Apple Music (the total is in the footer).
    var showsDuration = true
    /// On the Mac, under the pointer: the number (or the cover) becomes a play button.
    var onPlay: (() -> Void)?

    private var isCurrent: Bool { player.current?.id == track.id }
    private var density: RowDensity { settings.look.library.density }

    /// Covers in song rows: the density's, a little smaller for the Mac's pointer.
    private var artworkSize: CGFloat {
        #if os(macOS)
        density.artwork * 0.75
        #else
        density.artwork
        #endif
    }

    var body: some View {
        HStack(spacing: 12) {
            if showsArtwork {
                ArtworkView(path: track.artworkPath, size: artworkSize * 2, cornerRadius: density == .roomy ? 6 : 4)
                    .frame(width: artworkSize)
                    .overlay {
                        if let onPlay {
                            Button(action: onPlay) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(.black.opacity(0.4), in: .rect(cornerRadius: 4))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Play"))
                        }
                    }
            } else {
                Group {
                    if let onPlay {
                        Button(action: onPlay) {
                            Image(systemName: "play.fill")
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Play"))
                    } else if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                            .foregroundStyle(.tint)
                    } else {
                        Text(track.index.map(String.init) ?? "")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .frame(width: 24)
            }

            VStack(alignment: .leading, spacing: density == .compact ? 0 : 2) {
                Text(track.title)
                    .font(showsArtwork ? density.titleFont : .body)
                    .lineLimit(1)
                    .foregroundStyle(isCurrent && showsArtwork ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if showsArtwork || track.originalTitle != nil, let subtitle {
                    Text(subtitle)
                        .font(density == .compact ? .caption : .subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            DownloadIndicator(track: track)

            if showsDuration || density == .roomy, let seconds = track.durationSeconds {
                Text(seconds.minutesSeconds)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }

    /// The artist; roomy rows with covers add the album.
    private var subtitle: String? {
        guard let artist = track.artistName else { return nil }
        guard density == .roomy, showsArtwork, let album = track.parentTitle else { return artist }
        return artist + " · " + album
    }
}

/// Play / Shuffle pair under an album, playlist or artist header.
struct PlayShuffleButtons: View {
    let play: () -> Void
    let shuffle: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: play) {
                Label("Play", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            Button(action: shuffle) {
                Label("Shuffle", systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
            }
        }
        .font(.headline)
        .buttonStyle(.glass)
        .controlSize(.large)
        .foregroundStyle(.tint)
    }
}

/// A track in an album or playlist page: tap to play the list from it, "…" for the
/// playback actions. Clear background, for pages tinted by their cover.
struct TrackListRow: View {
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings
    /// Wide pages have room for the durations, as in Apple Music on the iPad and Mac.
    @Environment(\.isWide) private var isWide

    let track: PlexMetadata
    let tracks: [PlexMetadata]
    var showsArtwork = false

    #if os(macOS)
    @State private var isHovered = false

    /// As in Music on the Mac: a highlight under the pointer, where the number turns into
    /// a play button and "…" appears; double-click plays from the song.
    var body: some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, (showsArtwork ? 2 : 3) * settings.look.library.density.rowInset / 8)
            .background(highlight)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .onTapGesture(count: 2) { play() }
            .playbackContextMenu(for: track)
            .accessibilityAction(named: Text("Play")) { play() }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private var content: some View {
        let onPlay: (() -> Void)? = isHovered ? { play() } : nil
        return HStack(spacing: 4) {
            TrackRow(track: track, showsArtwork: showsArtwork, showsDuration: true, onPlay: onPlay)
            moreMenu
        }
    }

    private var moreMenu: some View {
        Menu {
            PlaybackMenu(item: track)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(isHovered ? 1 : 0)
        .accessibilityLabel(Text("More"))
    }

    private var highlight: some View {
        RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(isHovered ? 0.07 : 0))
    }
    #else
    var body: some View {
        HStack(spacing: 4) {
            Button(action: play) {
                TrackRow(track: track, showsArtwork: showsArtwork, showsDuration: isWide)
            }
            .buttonStyle(.plain)

            Menu {
                PlaybackMenu(item: track)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
        }
        .playbackContextMenu(for: track)
        .listRowInsets(.vertical, settings.look.library.density.rowInset)
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(.primary.opacity(0.15))
    }
    #endif

    private func play() {
        player.play(tracks, startingAt: tracks.firstIndex(of: track) ?? 0)
    }
}

/// Apple Music's page header buttons: a round glass button…
struct RoundGlassButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var diameter: CGFloat = Self.defaultDiameter
    let action: () -> Void

    /// The page header's round buttons: smaller for the Mac's pointer.
    #if os(macOS)
    static let defaultDiameter: CGFloat = 34
    #else
    static let defaultDiameter: CGFloat = 50
    #endif

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(diameter < 40 ? .body.weight(.semibold) : .title3.weight(.semibold))
                .frame(width: diameter, height: diameter)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(title))
        // The circle doesn't grow: larger symbols would spill out of it.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// …and the solid "Play" capsule between them, filled with the page's contrast colour
/// and lettered in the page colour.
struct PlayCapsuleButton: View {
    var title: LocalizedStringKey = "Play"
    var systemImage = "play.fill"
    let palette: ArtworkPalette?
    let action: () -> Void

    var body: some View {
        #if os(macOS)
        // As Music on the Mac: the accent colour, whatever the cover.
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(Self.font)
                .frame(minWidth: Self.minWidth - 24)
                .padding(.vertical, 3)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        #else
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(Self.font)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle((palette ?? .neutral).backgroundColor)
                .frame(minWidth: Self.minWidth, minHeight: RoundGlassButton.defaultDiameter)
                .padding(.horizontal, 12)
                .background(Capsule().fill((palette ?? .neutral).isLight ? Color.black : .white))
                .contentShape(.capsule)
        }
        .buttonStyle(.pressableCard)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        #endif
    }

    #if os(macOS)
    private static let font = Font.body.weight(.semibold)
    private static let minWidth: CGFloat = 110
    #else
    private static let font = Font.headline
    private static let minWidth: CGFloat = 150
    #endif
}

extension TimeInterval {
    /// "3:07"
    var minutesSeconds: String {
        Duration.seconds(max(self, 0)).formatted(.time(pattern: .minuteSecond))
    }
}

// MARK: Press feedback

/// Cards shrink slightly while pressed, like Apple Music's tiles.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableCardStyle {
    static var pressableCard: PressableCardStyle { PressableCardStyle() }
}
