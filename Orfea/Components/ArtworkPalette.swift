import SwiftUI
import CoreGraphics
import PlexKit

/// Colours taken from a cover, for pages and the player tinted like Apple Music.
///
/// `background` is the cover's dominant colour, tuned so white text stays readable
/// (very light, plain covers get a light page with dark text instead). `corners` are the
/// four quadrants' colours, darker, for the player's mesh gradient.
nonisolated struct ArtworkPalette: Equatable, Sendable {
    struct RGB: Equatable, Sendable {
        var red, green, blue: Double
        var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    }

    let background: RGB
    /// Top-left, top-right, bottom-left, bottom-right.
    let corners: [RGB]
    let isLight: Bool
    /// How bright the whole cover looks, 0…1.
    let luminance: Double

    /// `backgroundColor` for the player, whose text is always white: a pale cover's page
    /// colour would swallow it.
    var playerColor: Color {
        guard isLight else { return backgroundColor }
        let hsb = HSB(background)
        return HSB(hue: hsb.hue, saturation: min(hsb.saturation * 1.6, 0.3), brightness: 0.46).rgb.color
    }

    /// The black to lay over a picture of the cover so white text reads on it: `base` for
    /// a dark cover, more the brighter it is.
    func shade(_ base: Double) -> Double {
        min(base + max(luminance - 0.3, 0) * 0.65, 0.75)
    }

    var backgroundColor: Color { background.color }
    var cornerColors: [Color] { corners.map(\.color) }

    // MARK: Extraction

    private static let side = 12

    init?(image: CGImage) {
        let side = Self.side
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Rows go top to bottom in the buffer.
        let pixels: [RGB] = stride(from: 0, to: bytes.count, by: 4).map {
            RGB(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255)
        }

        let half = side / 2
        func quadrant(_ x0: Int, _ y0: Int) -> RGB {
            var block: [RGB] = []
            for y in y0..<(y0 + half) {
                for x in x0..<(x0 + half) { block.append(pixels[y * side + x]) }
            }
            return Self.average(block)
        }
        let quadrants = [quadrant(0, 0), quadrant(half, 0), quadrant(0, half), quadrant(half, half)]

        // Mostly white or pale, whatever else is drawn on it: the page is pale too.
        let pale = pixels.filter { let c = HSB($0); return c.brightness > 0.78 && c.saturation < 0.22 }
        let isMostlyPale = Double(pale.count) >= Double(pixels.count) * 0.6
        let dominant = isMostlyPale ? Self.average(pale) : Self.dominant(pixels)
        let hsb = HSB(dominant)
        if hsb.brightness > 0.78 && hsb.saturation < 0.22 {
            // A white or pale cover: light page, like Apple Music does.
            background = HSB(hue: hsb.hue, saturation: min(hsb.saturation, 0.12), brightness: max(hsb.brightness, 0.9)).rgb
            isLight = true
        } else {
            background = HSB(
                hue: hsb.hue,
                saturation: min(hsb.saturation * 1.25, 0.85),
                brightness: min(max(hsb.brightness, 0.24), 0.6)
            ).rgb
            isLight = false
        }
        let mean = Self.average(pixels)
        luminance = 0.2126 * mean.red + 0.7152 * mean.green + 0.0722 * mean.blue
        corners = quadrants.map {
            let c = HSB($0)
            return HSB(hue: c.hue, saturation: min(c.saturation * 1.25, 0.9), brightness: min(max(c.brightness, 0.16), 0.52)).rgb
        }
    }

    /// The most present colourful hue (weighted by saturation), or the plain average for
    /// black-and-white covers.
    private static func dominant(_ pixels: [RGB]) -> RGB {
        var buckets = [[RGB]](repeating: [], count: 12)
        var weights = [Double](repeating: 0, count: 12)
        for pixel in pixels {
            let hsb = HSB(pixel)
            guard hsb.saturation > 0.2, hsb.brightness > 0.15 else { continue }
            let bucket = min(Int(hsb.hue * 12), 11)
            buckets[bucket].append(pixel)
            weights[bucket] += hsb.saturation * (0.5 + hsb.brightness)
        }
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }),
              Double(buckets[best].count) >= Double(pixels.count) * 0.12 else {
            return average(pixels)
        }
        return average(buckets[best])
    }

    private static func average(_ pixels: [RGB]) -> RGB {
        guard !pixels.isEmpty else { return RGB(red: 0.3, green: 0.3, blue: 0.3) }
        let count = Double(pixels.count)
        return RGB(
            red: pixels.map(\.red).reduce(0, +) / count,
            green: pixels.map(\.green).reduce(0, +) / count,
            blue: pixels.map(\.blue).reduce(0, +) / count
        )
    }

    private struct HSB {
        var hue, saturation, brightness: Double

        init(hue: Double, saturation: Double, brightness: Double) {
            self.hue = hue
            self.saturation = saturation
            self.brightness = brightness
        }

        init(_ rgb: RGB) {
            let maxValue = max(rgb.red, rgb.green, rgb.blue)
            let minValue = min(rgb.red, rgb.green, rgb.blue)
            let delta = maxValue - minValue
            brightness = maxValue
            saturation = maxValue == 0 ? 0 : delta / maxValue
            guard delta > 0 else {
                hue = 0
                return
            }
            var h: Double
            if maxValue == rgb.red {
                h = (rgb.green - rgb.blue) / delta
            } else if maxValue == rgb.green {
                h = 2 + (rgb.blue - rgb.red) / delta
            } else {
                h = 4 + (rgb.red - rgb.green) / delta
            }
            h /= 6
            hue = h < 0 ? h + 1 : h
        }

        var rgb: RGB {
            let h = hue * 6
            let c = brightness * saturation
            let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
            let m = brightness - c
            let (r, g, b): (Double, Double, Double) = switch Int(h) % 6 {
            case 0: (c, x, 0)
            case 1: (x, c, 0)
            case 2: (0, c, x)
            case 3: (0, x, c)
            case 4: (x, 0, c)
            default: (c, 0, x)
            }
            return RGB(red: r + m, green: g + m, blue: b + m)
        }
    }
}

// MARK: - Cache

/// Palettes by artwork path, computed once from the cover already being loaded.
final class PaletteCache {
    static let shared = PaletteCache()

    private var palettes: [String: ArtworkPalette] = [:]
    private var inFlight: [String: Task<ArtworkPalette?, Never>] = [:]

    func cached(_ path: String?) -> ArtworkPalette? {
        path.flatMap { palettes[$0] }
    }

    /// For a page about to open: the palette if known, else computed right away from any
    /// copy of the cover already in memory (a 12×12 sample, well under a millisecond).
    func immediate(_ path: String?) -> ArtworkPalette? {
        guard let path else { return nil }
        if let palette = palettes[path] { return palette }
        guard let cgImage = ImageCache.shared.anySize(for: path)?.asCGImage,
              let palette = ArtworkPalette(image: cgImage) else { return nil }
        palettes[path] = palette
        return palette
    }

    /// Computed in the background from a cover just shown, ready for when it's opened.
    func learn(_ path: String?, from image: PlatformImage) {
        guard let path, palettes[path] == nil, inFlight[path] == nil,
              let cgImage = image.asCGImage else { return }
        let task = Task { await Self.compute(cgImage) }
        inFlight[path] = task
        Task {
            let palette = await task.value
            inFlight[path] = nil
            if let palette, palettes[path] == nil { palettes[path] = palette }
        }
    }

    /// Uses the same image (and cache entry) as a large `ArtworkView` of that path.
    func palette(for path: String?, library: Library?) async -> ArtworkPalette? {
        guard let path else { return nil }
        if let palette = palettes[path] { return palette }
        if let running = inFlight[path] { return await running.value }
        let task = Task { () -> ArtworkPalette? in
            var image = ImageCache.shared.anySize(for: path)
            if image == nil, let url = library?.imageURL(path, points: 600) {
                image = await ImageCache.shared.image(for: url)
            }
            if image == nil, let file = DownloadFiles.existingArtworkFile(for: path) {
                image = await ImageCache.shared.image(contentsOf: file)
            }
            guard let cgImage = image?.asCGImage else { return nil }
            return await Self.compute(cgImage)
        }
        inFlight[path] = task
        let palette = await task.value
        inFlight[path] = nil
        if let palette { palettes[path] = palette }
        return palette
    }

    @concurrent
    nonisolated private static func compute(_ image: CGImage) async -> ArtworkPalette? {
        ArtworkPalette(image: image)
    }
}

extension PlatformImage {
    var asCGImage: CGImage? {
        #if canImport(UIKit)
        cgImage
        #else
        cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }
}

// MARK: - Tinted pages

extension ArtworkPalette {
    /// While a cover's colours aren't known yet: a quiet dark page, so the real colour
    /// fades in over it instead of flashing from white.
    static let neutral = ArtworkPalette(
        background: RGB(red: 0.16, green: 0.16, blue: 0.17),
        corners: Array(repeating: RGB(red: 0.14, green: 0.14, blue: 0.15), count: 4),
        isLight: false
    )

    private init(background: RGB, corners: [RGB], isLight: Bool) {
        self.background = background
        self.corners = corners
        self.isLight = isLight
        luminance = 0.15
    }
}

extension View {
    /// Paints the page in the cover's colour (Apple Music style): background, light or dark
    /// text, white or black accents. The bar stays see-through: only its floating glass
    /// buttons show. No palette yet → `ArtworkPalette.neutral`.
    func artworkTinted(_ palette: ArtworkPalette?) -> some View {
        modifier(ArtworkTint(palette: palette ?? .neutral))
    }
}

private struct ArtworkTint: ViewModifier {
    let palette: ArtworkPalette
    @Environment(\.isDesktop) private var isDesktop

    func body(content: Content) -> some View {
        if isDesktop {
            // On the Mac, and the iPad laid out like it, the page keeps the window's colours:
            // the cover's colour washes down from the top of the page and fades into it.
            // The sidebar paints the same wash.
            content
                .scrollContentBackground(.hidden)
                .background(alignment: .top) { MacPageWash(palette: palette) }
                .animation(.easeInOut(duration: 0.4), value: palette)
                .modifier(SharesPageWash(palette: palette))
        } else {
            filled(content)
        }
    }

    /// The iPhone's page, filled with the cover's colour.
    @ViewBuilder
    private func filled(_ content: Content) -> some View {
        #if os(iOS)
        let scheme: ColorScheme = palette.isLight ? .light : .dark
        content
            .scrollContentBackground(.hidden)
            .background {
                palette.backgroundColor.ignoresSafeArea()
            }
            .environment(\.colorScheme, scheme)
            .tint(palette.isLight ? Color.black : Color.white)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbarColorScheme(scheme, for: .navigationBar)
            // Left to itself the glass sometimes stays light over a dark page.
            .toolbarColorScheme(scheme, for: .tabBar)
            .modifier(SharesPageScheme(scheme: scheme))
            .animation(.easeInOut(duration: 0.4), value: palette)
        #else
        content
        #endif
    }
}

#if os(iOS)
/// The light or dark of the tinted pages on screen, newest last. On the iPad the sidebar and
/// the mini player float over the page's colour: left light over a dark cover they turn it a
/// washed-out pastel, so they take the page's scheme while it shows.
@Observable
final class PageSchemes {
    private var pages: [UUID: (scheme: ColorScheme, order: Int)] = [:]
    private var counter = 0

    /// The scheme of the page shown last, or nil when no tinted page is on screen.
    var current: ColorScheme? { pages.values.max { $0.order < $1.order }?.scheme }

    func show(_ id: UUID, _ scheme: ColorScheme) {
        if let page = pages[id] {
            if page.scheme != scheme { pages[id]?.scheme = scheme }
        } else {
            counter += 1
            pages[id] = (scheme, counter)
        }
    }

    func hide(_ id: UUID) { pages[id] = nil }
}

private struct SharesPageScheme: ViewModifier {
    let scheme: ColorScheme
    @Environment(PageSchemes.self) private var schemes: PageSchemes?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { schemes?.show(id, scheme) }
            .onChange(of: scheme) { _, new in schemes?.show(id, new) }
            .onDisappear { schemes?.hide(id) }
    }
}
#endif
