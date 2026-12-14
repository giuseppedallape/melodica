import SwiftUI
import WidgetKit
import ImageIO

// MARK: Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// The gallery and placeholders: sample content, no files needed.
    var isSample = false
}

/// The app's snapshot as it is now. The app asks for reloads when something changes,
/// so the widgets never poll.
struct SnapshotProvider: TimelineProvider {
    /// Ask again at midnight (the album of the day changes), otherwise only when told.
    var refreshesDaily = false

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .sample, isSample: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(Self.entry(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let policy: TimelineReloadPolicy = refreshesDaily
            ? .after(Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400 + 60))
            : .never
        completion(Timeline(entries: [Self.entry(preview: false)], policy: policy))
    }

    /// The real snapshot; in the gallery, the sample until the app has written one.
    static func entry(preview: Bool) -> SnapshotEntry {
        let snapshot = WidgetStore.read()
        let isEmpty = snapshot.nowPlaying == nil && snapshot.recent.isEmpty && snapshot.albumOfTheDay == nil
        if preview && isEmpty { return SnapshotEntry(date: .now, snapshot: .sample, isSample: true) }
        return SnapshotEntry(date: .now, snapshot: snapshot)
    }
}

extension WidgetSnapshot {
    /// What the gallery shows before the app has run.
    static var sample: WidgetSnapshot {
        let colors = [
            WidgetColors(background: [0.55, 0.24, 0.18], corners: [[0.4, 0.15, 0.12], [0.6, 0.3, 0.2], [0.25, 0.1, 0.1], [0.45, 0.2, 0.15]], isLight: false),
            WidgetColors(background: [0.16, 0.3, 0.5], corners: [[0.1, 0.2, 0.4], [0.2, 0.35, 0.55], [0.05, 0.1, 0.25], [0.15, 0.25, 0.45]], isLight: false),
            WidgetColors(background: [0.2, 0.45, 0.35], corners: [[0.1, 0.3, 0.25], [0.25, 0.5, 0.4], [0.05, 0.2, 0.15], [0.15, 0.35, 0.3]], isLight: false),
        ]
        func album(_ index: Int, _ title: String, _ artist: String, _ year: Int, plays: Int? = nil) -> WidgetAlbum {
            WidgetAlbum(key: "sample\(index)", title: title, artist: artist, year: year, plays: plays, colors: colors[index % colors.count])
        }
        let albums = [
            album(0, "Midnight Drive", "The Lanterns", 1979, plays: 42),
            album(1, "Blue Hours", "Clara Vale", 1984, plays: 31),
            album(2, "Field Notes", "Orchard", 2012, plays: 24),
            album(3, "Paper Moons", "Ines Ray", 1971, plays: 19),
            album(4, "Northern Line", "Static Bloom", 1996, plays: 15),
            album(5, "Slow Rivers", "Hollow Pines", 2008, plays: 11),
        ]
        var snapshot = WidgetSnapshot()
        snapshot.nowPlaying = WidgetTrack(
            key: "sample", title: "Night Swimming", artist: "The Lanterns", album: "Midnight Drive",
            albumKey: "sample0", artistKey: nil, duration: 245, elapsed: 92, at: .now, isPlaying: true, colors: colors[0]
        )
        snapshot.albumOfTheDay = albums[1]
        snapshot.recent = albums
        snapshot.top = albums
        snapshot.favoritesCount = 128
        return snapshot
    }
}

// MARK: Covers

/// A cover saved by the app, sized down for the widget (they have little memory).
struct CoverImage: View {
    let albumKey: String?
    var colors: WidgetColors?
    /// Pixels wanted on the long side.
    var pixels: CGFloat = 400
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if let image = Self.load(albumKey, pixels: pixels) {
            Image(uiImage: image)
                .resizable()
                // Only when tinted: in full colour this modifier hosts the image apart from
                // the widget and taps on it no longer reach the album's `Link`.
                .widgetAccentedRenderingMode(renderingMode == .accented ? .accentedDesaturated : nil)
                .scaledToFill()
        } else {
            // No file (yet, or the sample): the cover's colours with a note.
            ZStack {
                (colors?.gradient ?? WidgetColors.fallbackGradient)
                Image(systemName: "music.note")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    /// Decoded straight at the size drawn, with ImageIO: widgets have very little
    /// memory, and a full-size decode can fail and leave the widget stale.
    static func load(_ albumKey: String?, pixels: CGFloat) -> UIImage? {
        guard let file = WidgetStore.cover(for: albumKey),
              let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(pixels),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

extension WidgetColors {
    func color(_ rgb: [Double]) -> Color {
        guard rgb.count == 3 else { return .gray }
        return Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    var backgroundColor: Color { color(background) }

    /// From the cover's colour to its darkest corner: depth without noise.
    var gradient: LinearGradient {
        let darkest = corners.min { $0.reduce(0, +) < $1.reduce(0, +) } ?? background
        return LinearGradient(colors: [backgroundColor, color(darkest)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Text on this colour.
    var foreground: Color { isLight ? .black : .white }

    static let fallbackGradient = LinearGradient(
        colors: [Color(white: 0.32), Color(white: 0.16)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

// MARK: Pieces

/// A record: grooves, a sheen, the cover as its label.
struct VinylDisc: View {
    let albumKey: String?
    var colors: WidgetColors?

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(Color(white: 0.06))
                ForEach(0..<7, id: \.self) { ring in
                    Circle()
                        .stroke(.white.opacity(0.05), lineWidth: 0.6)
                        .padding(side * (0.06 + CGFloat(ring) * 0.045))
                }
                Circle()
                    .fill(AngularGradient(
                        colors: [.clear, .white.opacity(0.16), .clear, .clear, .white.opacity(0.1), .clear],
                        center: .center
                    ))
                CoverImage(albumKey: albumKey, colors: colors, pixels: 300)
                    .frame(width: side * 0.4, height: side * 0.4)
                    .clipShape(.circle)
                Circle()
                    .fill(Color(white: 0.06))
                    .frame(width: side * 0.04)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }
}

/// Small capital letters above a title, as Apple Music's.
struct Eyebrow: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.4)
            .lineLimit(1)
    }
}

extension Color {
    /// Melodica's colour (the app's accent).
    static let brand = Color("AccentColor")
}
