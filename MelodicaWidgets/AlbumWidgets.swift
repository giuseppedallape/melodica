import SwiftUI
import WidgetKit
import AppIntents

// MARK: Album of the Day

/// One album a day from the library, to rediscover, ready to play.
struct AlbumOfTheDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.albumOfTheDay, provider: SnapshotProvider(refreshesDaily: true)) { entry in
            AlbumOfTheDayView(entry: entry)
        }
        .configurationDisplayName("Album of the Day")
        .description("An album from your library every day, ready to play.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

private struct AlbumOfTheDayView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let album = entry.snapshot.albumOfTheDay {
            Group {
                switch family {
                case .systemSmall: SmallAlbumOfTheDay(album: album)
                case .systemMedium: MediumAlbumOfTheDay(album: album)
                case .systemLarge: LargeAlbumOfTheDay(album: album)
                default: RectangularAlbumOfTheDay(album: album)
                }
            }
            .widgetURL(DeepLink.album(album.key).url)
        } else {
            WaitingForApp()
        }
    }
}

/// The cover, edge to edge, its title over a soft shade.
private struct SmallAlbumOfTheDay: View {
    let album: WidgetAlbum
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Spacer(minLength: 0)
            Eyebrow(text: "Album of the Day")
                .opacity(0.8)
            Text(album.title)
                .font(.headline)
                .lineLimit(2)
                .widgetAccentable()
            if let artist = album.artist {
                Text(artist)
                    .font(.caption)
                    .opacity(0.8)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(renderingMode == .fullColor ? .white : .primary)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            CoverImage(albumKey: album.key, colors: album.colors, pixels: 500)
                .overlay {
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.75), location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
        }
    }
}

/// A sleeve with its record half out, and the buttons to play it.
private struct MediumAlbumOfTheDay: View {
    let album: WidgetAlbum

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 12) {
                SleeveAndRecord(album: album)
                    .frame(width: proxy.size.height * 1.32, height: proxy.size.height)

                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "Album of the Day")
                        .foregroundStyle(.secondary)
                    Text(album.title)
                        .font(.headline)
                        .lineLimit(2)
                        .widgetAccentable()
                    Text(album.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    PlayButtons(album: album, compact: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(15)
        .trackBackground(album.colors)
    }
}

private struct LargeAlbumOfTheDay: View {
    let album: WidgetAlbum

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: "Album of the Day")
                Spacer()
                Text(Date.now, format: .dateTime.weekday(.wide).day().month())
                    .font(.caption2.weight(.semibold))
                    .textCase(.uppercase)
            }
            .foregroundStyle(.secondary)

            SleeveAndRecord(album: album)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.vertical, 12)

            Text(album.title)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .widgetAccentable()
            Text(album.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            PlayButtons(album: album)
                .padding(.top, 12)
        }
        .padding(18)
        .trackBackground(album.colors)
    }
}

private struct RectangularAlbumOfTheDay: View {
    let album: WidgetAlbum

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label { Eyebrow(text: "Album of the Day") } icon: { Image(systemName: "opticaldisc.fill") }
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            Text(album.title)
                .font(.headline)
                .lineLimit(1)
            if let artist = album.artist {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }
}

/// The cover with its record sliding out to the right, square, as tall as it can be.
private struct SleeveAndRecord: View {
    let album: WidgetAlbum

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.height, proxy.size.width / 1.32)
            ZStack(alignment: .leading) {
                VinylDisc(albumKey: album.key, colors: album.colors)
                    .frame(width: side * 0.92, height: side * 0.92)
                    .offset(x: side * 0.36)
                CoverImage(albumKey: album.key, colors: album.colors, pixels: 600)
                    .frame(width: side, height: side)
                    .clipShape(.rect(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            }
            .frame(maxHeight: .infinity)
        }
        .aspectRatio(1.32, contentMode: .fit)
    }
}

private struct PlayButtons: View {
    let album: WidgetAlbum
    /// Round buttons only, where a label wouldn't fit.
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: PlayAlbumIntent(albumKey: album.key)) {
                if compact {
                    Image(systemName: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(.primary.opacity(0.18), in: .circle)
                } else {
                    Label("Play", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(.primary.opacity(0.18), in: .capsule)
                }
            }
            .accessibilityLabel("Play")
            Button(intent: PlayAlbumIntent(albumKey: album.key, shuffled: true)) {
                Image(systemName: "shuffle")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .background(.primary.opacity(0.18), in: .circle)
            }
            .accessibilityLabel("Shuffle")
        }
        .buttonStyle(.plain)
    }
}

extension WidgetAlbum {
    var subtitle: String {
        [artist, year.map(String.init)].compactMap(\.self).joined(separator: " · ")
    }
}

// MARK: Recently Played

/// The albums just listened to, each a tap away.
struct RecentlyPlayedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.recent, provider: SnapshotProvider()) { entry in
            RecentlyPlayedView(entry: entry)
        }
        .configurationDisplayName("Recently Played")
        .description("Go back to the albums you've just listened to.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct RecentlyPlayedView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let albums = entry.snapshot.recent
        if albums.isEmpty {
            WaitingForApp()
        } else {
            switch family {
            case .systemSmall:
                // One tap target in a small widget: a mosaic that opens the latest.
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(title: "Recently Played", systemImage: "clock.fill")
                    Mosaic(albums: Array(albums.prefix(4)))
                }
                .widgetURL(DeepLink.album(albums[0].key).url)
                .plainBackground()
            case .systemMedium:
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(title: "Recently Played", systemImage: "clock.fill")
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(albums.prefix(4)) { album in
                            AlbumTile(album: album, showsArtist: true)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .plainBackground()
            default:
                VStack(alignment: .leading, spacing: 10) {
                    WidgetHeader(title: "Recently Played", systemImage: "clock.fill")
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        ForEach(0..<2, id: \.self) { row in
                            GridRow(alignment: .top) {
                                ForEach(0..<3, id: \.self) { column in
                                    let index = row * 3 + column
                                    if index < albums.count {
                                        AlbumTile(album: albums[index], showsArtist: true)
                                    } else {
                                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .plainBackground()
            }
        }
    }
}

private struct AlbumTile: View {
    let album: WidgetAlbum
    let showsArtist: Bool

    var body: some View {
        AlbumLink(album: album) {
            VStack(alignment: .leading, spacing: 3) {
                // Square whatever the cover's shape, so the titles line up.
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { CoverImage(albumKey: album.key, colors: album.colors, pixels: 300) }
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                Text(album.title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                if showsArtist, let artist = album.artist {
                    Text(artist)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Opens an album in the app: in a medium or large widget each album is its own link.
private struct AlbumLink<Label: View>: View {
    let album: WidgetAlbum
    @ViewBuilder let label: () -> Label

    var body: some View {
        Link(destination: DeepLink.album(album.key).url) {
            label()
                .contentShape(.rect)
        }
    }
}

private struct Mosaic: View {
    let albums: [WidgetAlbum]

    var body: some View {
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(0..<2, id: \.self) { column in
                        let index = row * 2 + column
                        CoverImage(albumKey: albums[safe: index]?.key, colors: albums[safe: index]?.colors, pixels: 200)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(.rect(cornerRadius: 7))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Top Albums

/// This month's most played, as a chart.
struct TopAlbumsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.top, provider: SnapshotProvider()) { entry in
            TopAlbumsView(entry: entry)
        }
        .configurationDisplayName("Top This Month")
        .description("The albums you've played most this month.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private struct TopAlbumsView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let albums = Array(entry.snapshot.top.prefix(family == .systemLarge ? 6 : 3))
        if albums.isEmpty {
            WaitingForApp()
        } else {
            let most = max(albums.compactMap(\.plays).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: family == .systemLarge ? 8 : 6) {
                WidgetHeader(title: entry.snapshot.topIsAllTime == true ? "Most Played" : "Top This Month",
                             systemImage: "chart.bar.fill")
                VStack(spacing: 0) {
                    ForEach(Array(albums.enumerated()), id: \.element.id) { rank, album in
                        ChartRow(rank: rank + 1, album: album, share: Double(album.plays ?? 0) / Double(most),
                                 isLarge: family == .systemLarge)
                            .frame(maxHeight: .infinity)
                    }
                }
            }
            .plainBackground()
        }
    }
}

private struct ChartRow: View {
    let rank: Int
    let album: WidgetAlbum
    /// Plays against the first: the bar's length.
    let share: Double
    let isLarge: Bool

    var body: some View {
        AlbumLink(album: album) {
            HStack(spacing: 10) {
                Text(rank, format: .number)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(rank == 1 ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.secondary))
                    .frame(width: 16)
                    .widgetAccentable()
                CoverImage(albumKey: album.key, colors: album.colors, pixels: 150)
                    .frame(width: isLarge ? 42 : 34, height: isLarge ? 42 : 34)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(album.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            if isLarge, let artist = album.artist {
                                Text(artist)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if let plays = album.plays {
                            Text("\(plays) plays")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    // The bar, in the album's colour.
                    GeometryReader { proxy in
                        Capsule()
                            .fill(album.colors?.backgroundColor ?? .accentColor)
                            .frame(width: max(proxy.size.width * share, 6))
                            .widgetAccentable()
                    }
                    .frame(height: 4)
                }
            }
        }
    }
}

// MARK: Favorites

/// The five-star songs, shuffled, in one tap.
struct FavoritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.favorites, provider: SnapshotProvider()) { entry in
            FavoritesView(entry: entry)
        }
        .configurationDisplayName("Shuffle Favorites")
        .description("Your five-star songs, shuffled, in one tap.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct FavoritesView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if family == .accessoryCircular {
            Button(intent: ShuffleFavoritesIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "heart.fill").font(.title3)
                        Image(systemName: "shuffle").font(.caption2.weight(.bold))
                    }
                    .widgetAccentable()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle Favorites")
            .containerBackground(.clear, for: .widget)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text("Favorite Songs")
                    .font(.headline)
                if let count = entry.snapshot.favoritesCount {
                    Text("\(count) songs")
                        .font(.caption)
                        .opacity(0.8)
                }
                Button(intent: ShuffleFavoritesIntent()) {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(.white.opacity(renderingMode == .fullColor ? 0.24 : 0.14), in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            .foregroundStyle(renderingMode == .fullColor ? .white : .primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: [Color(red: 1, green: 0.27, blue: 0.4), Color(red: 0.78, green: 0.1, blue: 0.35)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            }
        }
    }
}

// MARK: Shared

private struct WidgetHeader: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.brand)
                .widgetAccentable()
            Text(title)
                .lineLimit(1)
        }
        .font(.caption.weight(.semibold))
    }
}

/// Before the app has written anything.
private struct WaitingForApp: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note.house.fill")
                .font(.title2)
                .foregroundStyle(Color.brand)
            Text("Open Melodica to fill this widget.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .containerBackground(for: .widget) {
            family.isAccessory ? Color.clear : Color("WidgetBackground")
        }
    }
}

extension View {
    func plainBackground() -> some View {
        containerBackground(for: .widget) { Color("WidgetBackground") }
    }
}

extension WidgetFamily {
    var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        default: false
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
