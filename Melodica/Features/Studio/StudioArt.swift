import SwiftUI
import PlexKit

/// Everything a picture can be drawn from.
struct StudioContent {
    var title = ""
    var subtitle = ""
    var cover: CGImage?
    var pixels: PixelGrid?
    /// Loudness 0…1 along each song: one for a song, one per track for an album.
    var levels: [[Float]] = []
    var print: SongPrint?
    /// The chosen line of the lyrics.
    var verse: String?
    /// "1973 · 8 songs · 41 min"
    var facts = ""

    /// The loudness of it all, from start to end.
    func loudness(_ count: Int) -> [Double] {
        Self.resample(levels.flatMap(\.self).map(Double.init), to: count)
    }

    static func resample(_ values: [Double], to count: Int) -> [Double] {
        guard values.count > 1, count > 1 else { return Array(repeating: 0.3, count: max(count, 0)) }
        if values.count >= count {
            return (0..<count).map { index in
                let start = index * values.count / count
                let end = max((index + 1) * values.count / count, start + 1)
                return values[start..<end].reduce(0, +) / Double(end - start)
            }
        }
        return (0..<count).map { index in
            let at = Double(index) / Double(count - 1) * Double(values.count - 1)
            let low = min(Int(at), values.count - 2)
            return values[low] + (values[low + 1] - values[low]) * (at - Double(low))
        }
    }
}

/// One picture. The same drawing at any size: thumbnail, preview and file.
struct StudioArt: View {
    let style: StudioStyle
    let colors: StudioColors
    let content: StudioContent
    var seed = 0
    var showsTitle = true

    var body: some View {
        let ink = StudioInk(colors, cover: content.pixels)
        Canvas(opaque: true) { context, size in
            var painter = StudioPainter(context: context, size: size, ink: ink, content: content, seed: seed)
            painter.paint(style, title: showsTitle)
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text("\(content.title), \(content.subtitle)"))
    }
}

private struct StudioPainter {
    var context: GraphicsContext
    let size: CGSize
    let ink: StudioInk
    let content: StudioContent
    let seed: Int

    /// A hundredth of the short side: everything is measured in it.
    private var u: CGFloat { min(size.width, size.height) / 100 }
    private var isTall: Bool { size.height > size.width * 1.6 }
    private var isWide: Bool { size.width > size.height * 1.2 }
    /// On a phone the clock has the top: what matters sits below it.
    private var focus: CGPoint { CGPoint(x: size.width / 2, y: size.height * (isTall ? 0.55 : 0.5)) }

    mutating func paint(_ style: StudioStyle, title: Bool) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ink.background.color))
        switch style {
        case .spectrum: spectrum()
        case .ridges: ridges()
        case .disc: disc()
        case .bars: bars()
        case .waves: waves()
        case .aura: aura()
        case .dots: dots()
        case .poster: poster()
        case .verse: verse()
        }
        grain()
        if title, style != .poster { caption(shaded: style != .aura && style != .verse && style != .disc) }
    }

    // MARK: Spectrum

    /// 0…1 between the print's own quiet and loud, so every song fills its colours.
    private func stretched(_ print: SongPrint) -> [Float] {
        let raw = print.values.map { Float($0) / 255 }
        let sorted = stride(from: 0, to: raw.count, by: 7).map { raw[$0] }.sorted()
        guard let top = sorted.last, top > 0 else { return raw }
        let low = sorted[sorted.count / 8]
        let high = max(sorted[min(Int(Double(sorted.count) * 0.985), sorted.count - 1)], low + 0.05)
        return raw.map { min(max(($0 - low) / (high - low), 0), 1) }
    }

    private mutating func spectrum() {
        guard let print = content.print else { return }
        let values = stretched(print)
        let columns = print.columns, bands = print.bands
        // Bass on the axis, treble towards both edges: a song becomes a figure.
        let width = bands * 2
        var bytes = [UInt8](repeating: 255, count: width * columns * 4)
        let lookup = (0..<256).map { ink.rgb(pow(Double($0) / 255, 1.35)) }
        for column in 0..<columns {
            for band in 0..<bands {
                let color = lookup[Int(values[column * bands + band] * 255)]
                let rgb = [color.red, color.green, color.blue].map { UInt8(min(max($0, 0), 1) * 255) }
                // The start is at the bottom: the song climbs.
                let row = columns - 1 - column
                for x in [bands + band, bands - 1 - band] {
                    let at = (row * width + x) * 4
                    bytes[at] = rgb[0]; bytes[at + 1] = rgb[1]; bytes[at + 2] = rgb[2]
                }
            }
        }
        guard let image = Self.image(bytes, width: width, height: columns) else { return }
        let drawn = Image(decorative: image, scale: 1).interpolation(.high)
        if isWide {
            // Sideways: from left to right, as a song is read.
            var turned = context
            turned.translateBy(x: size.width, y: 0)
            turned.rotate(by: .degrees(90))
            turned.draw(drawn, in: CGRect(x: 0, y: 0, width: size.height, height: size.width))
        } else {
            context.draw(drawn, in: CGRect(origin: .zero, size: size))
        }
    }

    private static func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    // MARK: Ridges

    private mutating func ridges() {
        guard let print = content.print else { return }
        let values = stretched(print)
        let bands = print.bands
        let lines = isTall ? 46 : 34
        let top = size.height * (isTall ? 0.36 : 0.22), bottom = size.height * (isTall ? 0.8 : 0.86)
        let gap = (bottom - top) / CGFloat(lines - 1)
        let inset = isWide ? size.width * 0.16 : size.width * 0.07
        let width = size.width - inset * 2
        let points = 110
        for line in 0..<lines {
            let first = line * print.columns / lines
            let last = max((line + 1) * print.columns / lines, first + 1)
            // Bass in the middle again, falling to calm at both ends.
            let heights = (0..<points).map { index -> Double in
                let across = abs(Double(index) / Double(points - 1) * 2 - 1)
                let band = across * Double(bands - 1) * 0.92
                let low = min(Int(band), bands - 2), part = band - Double(low)
                var sum = 0.0
                for column in first..<last {
                    let a = Double(values[column * bands + low]), b = Double(values[column * bands + low + 1])
                    sum += a + (b - a) * part
                }
                return pow(sum / Double(last - first), 1.5) * (1 - pow(across, 3))
            }
            // Single notes are needles: softened into peaks.
            let soft = heights.indices.map { index -> Double in
                let kernel = [0.1, 0.22, 0.36, 0.22, 0.1]
                return kernel.enumerated().reduce(0) { $0 + $1.element * heights[min(max(index + $1.offset - 2, 0), points - 1)] }
            }
            let y = top + CGFloat(line) * gap
            let path = smooth(soft.enumerated().map { index, height in
                CGPoint(x: inset + width * CGFloat(index) / CGFloat(points - 1), y: y - CGFloat(height) * gap * 6.5)
            })
            var solid = path
            solid.addLine(to: CGPoint(x: inset + width, y: y + gap * 1.2))
            solid.addLine(to: CGPoint(x: inset, y: y + gap * 1.2))
            solid.closeSubpath()
            context.fill(solid, with: .color(ink.background.color))
            let tone = 0.5 + 0.45 * Double(line) / Double(lines - 1)
            context.stroke(path, with: .color(ink.color(tone)), style: StrokeStyle(lineWidth: max(u * 0.42, 0.5), lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Grooves

    private mutating func disc() {
        var random = SeededRandom(seed)
        let turn = seed == 0 ? -Double.pi / 2 : Double.random(in: 0..<(2 * .pi), using: &random)
        let center = focus
        let outer = (isWide ? size.height * 0.47 : size.width * 0.47)
        let label = outer * 0.36
        let songs = content.levels.isEmpty ? [[0.3, 0.3]] : content.levels
        // A song winds in as many grooves as fit; an album gives each song its share.
        let grooves = max(44, min(songs.count * 5, 72))
        let gap = (outer - label * 1.12) / CGFloat(grooves)

        glow(at: center, radius: outer * 1.5, tone: 0.45, opacity: 0.5)
        context.fill(circle(center, outer + gap * 1.5), with: .color(ink.background.mixed(with: ink.isLight ? .hsb(0, 0, 1) : .hsb(0, 0, 0), 0.45).color))

        let samplesPerSong = songs.map { StudioContent.resample($0.map(Double.init), to: 400) }
        let steps = 360
        for groove in 0..<grooves {
            let part = Double(groove) / Double(grooves)
            let index = min(Int(part * Double(songs.count)), songs.count - 1)
            let radius = outer - CGFloat(groove) * gap
            // Where this groove is in its song: they run in one long spiral.
            let within = part * Double(songs.count) - Double(index)
            let share = Double(songs.count) / Double(grooves)
            let samples = samplesPerSong[index]
            var points: [CGPoint] = []
            var loud = 0.0
            for step in 0...steps {
                let round = Double(step) / Double(steps)
                let at = min(max(within + share * round, 0), 1)
                let level = samples[min(Int(at * 399), 399)]
                // The end meets the start of the same groove, or a seam would show.
                let ease = min(round, 1 - round) < 0.02 ? min(round, 1 - round) / 0.02 : 1
                loud += level
                let shake = sin(Double(step) * 1.05 + Double(groove)) * level * level * ease
                let r = radius + CGFloat(shake) * gap * 0.75
                let angle = turn + round * 2 * .pi
                points.append(CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r))
            }
            var path = smooth(points)
            path.closeSubpath()
            let isPause = songs.count > 1 && within < share && groove > 0
            let tone = songs.count > 1 ? 0.35 + 0.6 * Double(index) / Double(max(songs.count - 1, 1)) : 0.3 + 0.65 * loud / Double(steps)
            context.stroke(path, with: .color(ink.color(tone).opacity(isPause ? 0.15 : 0.9)), lineWidth: max(gap * 0.34, 0.3))
        }

        if let cover = content.cover {
            var clipped = context
            clipped.clip(to: circle(center, label))
            clipped.draw(Image(decorative: cover, scale: 1).interpolation(.high), in: square(center, label))
        }
        context.stroke(circle(center, label), with: .color(ink.background.color.opacity(0.6)), lineWidth: u * 0.5)
        context.fill(circle(center, label * 0.07), with: .color(ink.background.color))
    }

    // MARK: Bars

    private mutating func bars() {
        let count = isWide ? 110 : 84
        let levels = content.loudness(count)
        // Up the phone, along the desktop.
        let length = isWide ? size.width * 0.86 : size.height * (isTall ? 0.52 : 0.76)
        let start = isWide ? size.width * 0.07 : (isTall ? size.height * 0.3 : size.height * 0.1)
        let reach = isWide ? size.height * 0.34 : size.width * 0.38
        let step = length / CGFloat(count)
        let thickness = step * 0.62
        glow(at: focus, radius: max(reach * 1.9, length * 0.45), tone: 0.4, opacity: 0.55)
        for (index, level) in levels.enumerated() {
            let part = (Double(index) + 0.5) / Double(count)
            let half = max(reach * CGFloat(pow(level, 1.25)), thickness / 2)
            let along = start + CGFloat(index) * step
            let rect = isWide
                ? CGRect(x: along, y: size.height / 2 - half, width: thickness, height: half * 2)
                : CGRect(x: size.width / 2 - half, y: along, width: half * 2, height: thickness)
            // From the theme's middle to its brightest along the song, louder is brighter.
            let color = ink.color(0.42 + 0.3 * part + 0.28 * level)
            context.fill(Path(roundedRect: rect, cornerRadius: thickness / 2), with: .color(color))
        }
    }

    // MARK: Waves

    private mutating func waves() {
        var random = SeededRandom(seed &+ 11)
        glow(at: CGPoint(x: size.width * .random(in: 0.2...0.8, using: &random), y: size.height * 0.3),
             radius: max(size.width, size.height) * 0.6, tone: 0.5, opacity: 0.6)
        let layers = 9
        let points = 14
        for layer in 0..<layers {
            let part = Double(layer) / Double(layers - 1)
            // Each layer is a stretch of the song, the last one in front.
            let all = content.loudness(points * layers)
            var heights = Array(all[(layer * points)..<((layer + 1) * points)])
            // Loud songs are flat at the top: what counts is how each stretch moves.
            let low = heights.min() ?? 0, high = heights.max() ?? 1
            heights = heights.map { 0.25 + 0.75 * ($0 - low) / max(high - low, 0.12) }
            let phase = Double.random(in: 0..<(2 * .pi), using: &random)
            let base = size.height * (isTall ? 0.36 + 0.5 * part : 0.22 + 0.6 * part)
            let swing = size.height * (isTall ? 0.1 : 0.17)
            let spots = heights.enumerated().map { index, height in
                let drift = sin(Double(index) * 0.75 + phase) * 0.45
                return CGPoint(x: size.width * (CGFloat(index) / CGFloat(points - 1) * 1.1 - 0.05),
                               y: base - swing * CGFloat(height * 0.75 + drift))
            }
            var path = smooth(spots)
            path.addLine(to: CGPoint(x: size.width * 1.05, y: size.height))
            path.addLine(to: CGPoint(x: -size.width * 0.05, y: size.height))
            path.closeSubpath()
            let tone = 0.95 - 0.8 * part
            context.fill(path, with: .linearGradient(
                Gradient(colors: [ink.color(tone).opacity(0.85), ink.color(max(tone - 0.28, 0)).opacity(0.95)]),
                startPoint: CGPoint(x: 0, y: base - swing), endPoint: CGPoint(x: size.width * 0.3, y: base + swing * 2.4)
            ))
        }
    }

    private func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.move(to: points[0])
        for index in 0..<(points.count - 1) {
            let before = points[max(index - 1, 0)], a = points[index]
            let b = points[index + 1], after = points[min(index + 2, points.count - 1)]
            path.addCurve(to: b,
                          control1: CGPoint(x: a.x + (b.x - before.x) / 6, y: a.y + (b.y - before.y) / 6),
                          control2: CGPoint(x: b.x - (after.x - a.x) / 6, y: b.y - (after.y - a.y) / 6))
        }
        return path
    }

    // MARK: Aura

    private mutating func aura(quiet: Bool = false) {
        var random = SeededRandom(seed &+ 3)
        let long = max(size.width, size.height)
        for index in 0..<9 {
            let center = CGPoint(x: size.width * .random(in: -0.1...1.1, using: &random),
                                 y: size.height * .random(in: -0.05...1.05, using: &random))
            let tone = [0.3, 0.55, 0.75, 0.45, 0.68, 0.25, 0.6, 0.82, 0.5][index]
            glow(at: center, radius: long * .random(in: 0.28...0.55, using: &random),
                 tone: quiet ? tone * 0.6 : tone, opacity: quiet ? 0.6 : 0.85)
        }
    }

    /// Light that fades out softly, with no edge to see.
    private func glow(at center: CGPoint, radius: CGFloat, tone: Double, opacity: Double) {
        let color = ink.color(tone)
        let stops = (0...10).map { step -> Gradient.Stop in
            let x = Double(step) / 10
            return .init(color: color.opacity(opacity * pow(cos(x * .pi / 2), 2)), location: x)
        }
        context.fill(circle(center, radius), with: .radialGradient(Gradient(stops: stops), center: center, startRadius: 0, endRadius: radius))
    }

    // MARK: Dots

    private mutating func dots() {
        guard let pixels = content.pixels else { return }
        let kind = seed % 3
        let across = isWide ? 92 : 46
        let cell = size.width / CGFloat(across)
        let down = Int((size.height / cell).rounded(.up))
        // The cover fills the picture, cut at the sides.
        let side = max(size.width, size.height)
        for row in 0...down {
            for column in 0...across {
                let shift = kind == 0 && row % 2 == 1 ? cell / 2 : 0
                let center = CGPoint(x: (CGFloat(column) + 0.5) * cell + shift - cell / 2, y: (CGFloat(row) + 0.5) * cell)
                let x = Double((center.x - size.width / 2) / side + 0.5), y = Double((center.y - size.height / 2) / side + 0.5)
                let pixel = pixels[x, y]
                let light = pow(pixel.luminance, 0.75)
                let amount = ink.isLight ? 1 - light : light
                let radius = cell * CGFloat(0.1 + 0.42 * amount)
                let color = isCoverColoured ? pixel.mixed(with: .hsb(0, 0, 1), 0.08).color : ink.color(0.25 + 0.75 * amount)
                let shape = switch kind {
                case 0: circle(center, radius)
                case 1: Path(roundedRect: square(center, radius), cornerRadius: radius * 0.28)
                default: diamond(center, radius * 1.25)
                }
                context.fill(shape, with: .color(color))
            }
        }
    }

    /// The cover's real colours rather than a ramp: in its own theme.
    private var isCoverColoured: Bool { ink == StudioInk(.cover, cover: content.pixels) }

    // MARK: Poster

    private mutating func poster() {
        glow(at: CGPoint(x: size.width / 2, y: focus.y), radius: max(size.width, size.height) * 0.7, tone: 0.42, opacity: 0.6)
        let side = isWide ? size.height * 0.56 : size.width * (isTall ? 0.74 : 0.62)
        let column = isWide ? size.width * 0.34 : side
        let cover = isWide
            ? CGRect(x: (size.width - side - column - u * 9) / 2, y: (size.height - side) / 2, width: side, height: side)
            : CGRect(x: (size.width - side) / 2, y: size.height * (isTall ? 0.31 : 0.11), width: side, height: side)

        if let image = content.cover {
            var shadowed = context
            shadowed.addFilter(.shadow(color: .black.opacity(0.45), radius: u * 4, y: u * 2))
            shadowed.fill(Path(roundedRect: cover, cornerRadius: u * 1.6), with: .color(ink.background.color))
            var clipped = context
            clipped.clip(to: Path(roundedRect: cover, cornerRadius: u * 1.6))
            clipped.draw(Image(decorative: image, scale: 1).interpolation(.high), in: cover)
        }

        let left = isWide ? cover.maxX + u * 9 : cover.minX
        var y = isWide ? cover.minY + side * 0.2 : cover.maxY + u * 6
        y += words(content.title, size: u * (isWide ? 7.6 : 6.6), weight: .heavy, width: column, at: CGPoint(x: left, y: y), lines: 2)
        y += words(content.subtitle, size: u * 4.2, weight: .medium, width: column, at: CGPoint(x: left, y: y + u), opacity: 0.75) + u * 5

        if !content.levels.isEmpty {
            let count = 64
            let step = column / CGFloat(count)
            for (index, level) in content.loudness(count).enumerated() {
                let height = max(u * 9 * CGFloat(pow(level, 1.3)), step * 0.55)
                let rect = CGRect(x: left + CGFloat(index) * step, y: y + (u * 9 - height) / 2, width: step * 0.55, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: step * 0.27), with: .color(ink.color(0.6 + 0.4 * level)))
            }
            y += u * 12
        }
        _ = words(content.facts, size: u * 3, weight: .medium, width: column, at: CGPoint(x: left, y: y), opacity: 0.55)
    }

    // MARK: Verse

    private mutating func verse() {
        aura(quiet: !ink.isLight)
        guard let verse = content.verse, !verse.isEmpty else { return }
        let width = size.width * (isWide ? 0.72 : 0.82)
        let room = size.height * (isTall ? 0.4 : 0.6)
        // As large as it fits, word by word: no word is ever split.
        var points = u * 22
        var text = resolved(verse, size: points, weight: .black)
        let words = verse.split(separator: " ").map(String.init)
        while points > u * 4 {
            text = resolved(verse, size: points, weight: .black)
            let widest = words.map { context.resolve(styled($0, size: points, weight: .black)).measure(in: CGSize(width: 10_000, height: 10_000)).width }.max() ?? 0
            if widest <= width, text.measure(in: CGSize(width: width, height: 10_000)).height <= room { break }
            points *= 0.94
        }
        let height = text.measure(in: CGSize(width: width, height: 10_000)).height
        context.draw(text, in: CGRect(x: (size.width - width) / 2, y: focus.y - height / 2, width: width, height: height + 2))
    }

    // MARK: Words

    private func styled(_ string: String, size: CGFloat, weight: Font.Weight, opacity: Double = 1) -> Text {
        Text(verbatim: string)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(ink.text.color.opacity(opacity))
    }

    private func resolved(_ string: String, size: CGFloat, weight: Font.Weight) -> GraphicsContext.ResolvedText {
        context.resolve(styled(string, size: size, weight: weight))
    }

    /// Draws a paragraph, smaller if it needs more than `lines`; returns its height.
    private func words(_ string: String, size: CGFloat, weight: Font.Weight, width: CGFloat, at point: CGPoint, lines: Int = 1, opacity: Double = 1) -> CGFloat {
        guard !string.isEmpty else { return 0 }
        var points = size
        var text = context.resolve(styled(string, size: points, weight: weight, opacity: opacity))
        var height = text.measure(in: CGSize(width: width, height: 10_000)).height
        while height > points * 1.3 * CGFloat(lines), points > size * 0.45 {
            points *= 0.94
            text = context.resolve(styled(string, size: points, weight: weight, opacity: opacity))
            height = text.measure(in: CGSize(width: width, height: 10_000)).height
        }
        height = min(height, points * 1.3 * CGFloat(lines))
        context.draw(text, in: CGRect(x: point.x, y: point.y, width: width, height: height + 1))
        return height
    }

    /// Title and artist at the bottom, over the picture.
    private mutating func caption(shaded: Bool) {
        let width = size.width * (isWide ? 0.5 : 0.8)
        // A phone's lower corners have the torch and the camera.
        let bottom = size.height * (isTall ? 0.885 : 0.94)
        let left = size.width * (isWide ? 0.05 : 0.1)
        if shaded {
            let height = size.height * 0.34
            context.fill(
                Path(CGRect(x: 0, y: size.height - height, width: size.width, height: height)),
                with: .linearGradient(
                    .fade(to: ink.background.color, opacity: 0.85),
                    startPoint: CGPoint(x: 0, y: size.height - height), endPoint: CGPoint(x: 0, y: size.height * 0.95)
                )
            )
        }
        let small = u * (isTall ? 3.7 : 2.6), large = u * (isTall ? 5.4 : 4)
        // A long title goes on two lines, up from the artist, rather than smaller than it.
        let oneLine = resolved(content.title, size: large, weight: .bold).measure(in: CGSize(width: 10_000, height: 10_000)).width
        let isLong = oneLine * 0.8 > width
        let points = isLong ? large * 0.85 : large
        _ = words(content.title, size: points, weight: .bold, width: width,
                  at: CGPoint(x: left, y: bottom - small * 1.4 - points * (isLong ? 2.55 : 1.35)), lines: isLong ? 2 : 1)
        _ = words(content.subtitle, size: small, weight: .medium, width: width, at: CGPoint(x: left, y: bottom - small * 1.3), opacity: 0.72)
    }

    // MARK: Shapes

    /// A breath of film grain: it keeps the gradients from showing bands.
    private func grain() {
        guard let noise = Self.noise else { return }
        var over = context
        over.blendMode = .overlay
        over.opacity = ink.isLight ? 0.1 : 0.16
        over.fill(Path(CGRect(origin: .zero, size: size)), with: .tiledImage(Image(decorative: noise, scale: 2)))
    }

    private static let noise: CGImage? = {
        var random = SeededRandom(99)
        let side = 256
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        for index in 0..<(side * side) {
            let value = UInt8(truncatingIfNeeded: random.next())
            bytes[index * 4] = value; bytes[index * 4 + 1] = value; bytes[index * 4 + 2] = value
        }
        return image(bytes, width: side, height: side)
    }()

    private func square(_ center: CGPoint, _ radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path { Path(ellipseIn: square(center, radius)) }

    private func diamond(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: center.x, y: center.y - radius))
            path.addLine(to: CGPoint(x: center.x + radius, y: center.y))
            path.addLine(to: CGPoint(x: center.x, y: center.y + radius))
            path.addLine(to: CGPoint(x: center.x - radius, y: center.y))
            path.closeSubpath()
        }
    }
}
