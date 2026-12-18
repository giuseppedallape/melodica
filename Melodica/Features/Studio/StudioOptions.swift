import SwiftUI
import PlexKit

/// What a picture is drawn from: some need the server's waveform, some the song itself.
nonisolated enum StudioNeed {
    case cover, levels, print, lyrics
}

/// The ways Melodica draws a song or an album.
nonisolated enum StudioStyle: String, LookOption {
    /// The whole spectrogram, mirrored: time runs up the screen, bass in the middle.
    case spectrum
    /// The spectrogram as a mountain range, a ridge per moment.
    case ridges
    /// Grooves around the cover; an album has a band of grooves per song.
    case disc
    /// The loudness as bars, coloured by the cover.
    case bars
    /// The loudness as translucent hills.
    case waves
    /// The cover's colours melting into each other.
    case aura
    /// The cover redrawn in dots.
    case dots
    /// The cover framed, with the song's name and shape.
    case poster
    /// A line of the lyrics, as large as it fits.
    case verse

    var title: LocalizedStringKey {
        switch self {
        case .spectrum: "Spectrum"
        case .ridges: "Ridges"
        case .disc: "Grooves"
        case .bars: "Bars"
        case .waves: "Waves"
        case .aura: "Aura"
        case .dots: "Dots"
        case .poster: "Poster"
        case .verse: "Verse"
        }
    }

    var systemImage: String {
        switch self {
        case .spectrum: "waveform.badge.magnifyingglass"
        case .ridges: "mountain.2"
        case .disc: "opticaldisc"
        case .bars: "waveform"
        case .waves: "water.waves"
        case .aura: "aqi.medium"
        case .dots: "circle.grid.3x3"
        case .poster: "photo.artframe"
        case .verse: "textformat"
        }
    }

    var need: StudioNeed {
        switch self {
        case .spectrum, .ridges: .print
        case .disc, .bars, .waves: .levels
        case .aura, .dots, .poster: .cover
        case .verse: .lyrics
        }
    }

    /// Another roll of the dice draws it differently.
    var varies: Bool {
        switch self {
        case .waves, .aura, .dots, .disc, .verse: true
        case .spectrum, .ridges, .bars, .poster: false
        }
    }

    /// The name is part of the picture.
    var alwaysTitled: Bool { self == .poster }
}

nonisolated enum StudioColors: String, LookOption {
    case cover, night, paper, mono

    var title: LocalizedStringKey {
        switch self {
        case .cover: "From the Cover"
        case .night: "Night"
        case .paper: "Paper"
        case .mono: "Black & White"
        }
    }

    var systemImage: String {
        switch self {
        case .cover: "paintpalette"
        case .night: "moon.stars"
        case .paper: "doc"
        case .mono: "circle.lefthalf.filled"
        }
    }
}

nonisolated enum StudioFormat: String, LookOption {
    case phone, pad, desktop, ultrawide, square

    var title: LocalizedStringKey {
        switch self {
        case .phone: "iPhone"
        case .pad: "iPad"
        case .desktop: "Mac"
        case .ultrawide: "Ultrawide"
        case .square: "Square"
        }
    }

    var systemImage: String {
        switch self {
        case .phone: "iphone"
        case .pad: "ipad"
        case .desktop: "desktopcomputer"
        case .ultrawide: "rectangle"
        case .square: "square"
        }
    }

    /// The picture in points, and how many pixels each is worth when saved.
    var size: CGSize {
        switch self {
        case .phone: CGSize(width: 440, height: 956)
        case .pad: CGSize(width: 1032, height: 1376)
        case .desktop: CGSize(width: 1920, height: 1080)
        case .ultrawide: CGSize(width: 1720, height: 720)
        case .square: CGSize(width: 1080, height: 1080)
        }
    }

    var scale: CGFloat { self == .phone ? 3 : 2 }

    /// The one for the screen in front of you.
    @MainActor static var current: Self {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        #else
        guard let frame = ((NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain })?.screen ?? NSScreen.main)?.frame, frame.height > 0 else { return .desktop }
        return frame.width / frame.height > 2 ? .ultrawide : .desktop
        #endif
    }
}

// MARK: - Colours

/// The colours a picture is drawn with: a background and a ramp from quiet to loud.
nonisolated struct StudioInk: Equatable {
    typealias RGB = ArtworkPalette.RGB

    let background: RGB
    /// Quiet to loud; the first is close to the background.
    let ramp: [RGB]
    /// For words.
    let text: RGB
    let isLight: Bool

    func rgb(_ value: Double) -> RGB {
        let at = min(max(value, 0), 1) * Double(ramp.count - 1)
        let index = min(Int(at), ramp.count - 2)
        return ramp[index].mixed(with: ramp[index + 1], at - Double(index))
    }

    func color(_ value: Double) -> Color { rgb(value).color }

    init(_ colors: StudioColors, cover: PixelGrid?) {
        let (first, second) = cover?.livelyPair ?? (Tone(hue: 0.62, saturation: 0.05), Tone(hue: 0.75, saturation: 0.05))
        let s1 = first.saturation, s2 = second.saturation
        switch colors {
        case .cover:
            background = .hsb(first.hue, s1 * 0.85, 0.13)
            ramp = [background, .hsb(first.hue, s1, 0.42), .hsb(first.hue, s1 * 0.95, 0.85),
                    .hsb(second.hue, s2 * 0.85, 0.98), .hsb(second.hue, s2 * 0.2, 1)]
            text = RGB(red: 1, green: 1, blue: 1)
            isLight = false
        case .night:
            background = RGB(red: 0, green: 0, blue: 0)
            ramp = [background, .hsb(first.hue, s1, 0.3), .hsb(first.hue, s1, 0.75),
                    .hsb(second.hue, s2 * 0.9, 0.95), .hsb(second.hue, s2 * 0.25, 1)]
            text = RGB(red: 1, green: 1, blue: 1)
            isLight = false
        case .paper:
            background = .hsb(first.hue, min(s1, 0.5) * 0.12, 0.96)
            ramp = [background, .hsb(second.hue, s2 * 0.35, 0.92), .hsb(second.hue, s2 * 0.8, 0.82),
                    .hsb(first.hue, s1, 0.55), .hsb(first.hue, s1, 0.22)]
            text = .hsb(first.hue, s1 * 0.7, 0.16)
            isLight = true
        case .mono:
            background = RGB(red: 0.02, green: 0.02, blue: 0.02)
            ramp = [background, .hsb(0, 0, 0.25), .hsb(0, 0, 0.55), .hsb(0, 0, 0.85), .hsb(0, 0, 1)]
            text = RGB(red: 1, green: 1, blue: 1)
            isLight = false
        }
    }
}

nonisolated extension ArtworkPalette.RGB {
    static func hsb(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Self {
        let h = (hue - hue.rounded(.down)) * 6
        let s = min(max(saturation, 0), 1), b = min(max(brightness, 0), 1)
        func channel(_ n: Double) -> Double {
            let k = (n + h).truncatingRemainder(dividingBy: 6)
            return b - b * s * max(0, min(k, 4 - k, 1))
        }
        return Self(red: channel(5), green: channel(3), blue: channel(1))
    }

    func mixed(with other: Self, _ amount: Double) -> Self {
        Self(red: red + (other.red - red) * amount,
             green: green + (other.green - green) * amount,
             blue: blue + (other.blue - blue) * amount)
    }

    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    var hueAndSaturation: (hue: Double, saturation: Double) {
        let high = max(red, green, blue), low = min(red, green, blue), delta = high - low
        guard delta > 0.0001 else { return (0, 0) }
        let h = if high == red { (green - blue) / delta }
            else if high == green { 2 + (blue - red) / delta }
            else { 4 + (red - green) / delta }
        return (h < 0 ? h / 6 + 1 : h / 6, delta / high)
    }
}

nonisolated struct Tone: Equatable {
    var hue, saturation: Double
}

/// The cover as a small grid of colours.
nonisolated struct PixelGrid: Equatable {
    static let side = 72
    let pixels: [ArtworkPalette.RGB]

    init?(_ image: CGImage) {
        let side = Self.side
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        pixels = stride(from: 0, to: bytes.count, by: 4).map {
            .init(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255)
        }
    }

    /// The colour at a point of the cover, 0…1 each way.
    subscript(x: Double, y: Double) -> ArtworkPalette.RGB {
        let side = Self.side
        let column = min(max(Int(x * Double(side)), 0), side - 1)
        let row = min(max(Int(y * Double(side)), 0), side - 1)
        return pixels[row * side + column]
    }

    /// The cover's two most present hues, apart from each other. A cover with one hue
    /// gets a neighbour of it, a grey one stays grey.
    var livelyPair: (Tone, Tone) {
        var weights = [Double](repeating: 0, count: 24)
        var saturations = [Double](repeating: 0, count: 24)
        var hueX = weights, hueY = weights
        for pixel in pixels {
            let (hue, saturation) = pixel.hueAndSaturation
            let brightness = max(pixel.red, pixel.green, pixel.blue)
            guard saturation > 0.18, brightness > 0.14 else { continue }
            let weight = saturation * brightness
            let bucket = min(Int(hue * 24), 23)
            weights[bucket] += weight
            saturations[bucket] += saturation * weight
            hueX[bucket] += cos(hue * 2 * .pi) * weight
            hueY[bucket] += sin(hue * 2 * .pi) * weight
        }
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }),
              weights[best] > Double(pixels.count) * 0.008 else {
            return (Tone(hue: 0.6, saturation: 0.04), Tone(hue: 0.1, saturation: 0.04))
        }
        func tone(_ bucket: Int) -> Tone {
            let hue = atan2(hueY[bucket], hueX[bucket]) / (2 * .pi)
            return Tone(hue: hue < 0 ? hue + 1 : hue, saturation: min(max(saturations[bucket] / weights[bucket], 0.45) * 1.1, 0.95))
        }
        let far = weights.indices.filter { min(abs($0 - best), 24 - abs($0 - best)) >= 3 }
        let first = tone(best)
        if let other = far.max(by: { weights[$0] < weights[$1] }), weights[other] > weights[best] * 0.06 {
            return (first, tone(other))
        }
        return (first, Tone(hue: (first.hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: first.saturation * 0.85))
    }
}

/// Random numbers that come out the same for the same seed: a picture saved is the
/// picture seen.
nonisolated struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234_5678 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
