import SwiftUI
import PlexKit
import WatchKit

/// Melodica's own Now Playing: the cover's colour behind, the song, its progress, the
/// controls, and the system volume on the Digital Crown.
struct WatchNowPlayingView: View {
    @Environment(WatchPlayer.self) private var player
    @State private var showsQueue = false

    var body: some View {
        Group {
            if let track = player.current {
                VStack(spacing: 0) {
                    header(track)
                    progress(track)
                        .padding(.top, 6)
                    Spacer(minLength: 4)
                    controls
                    Spacer(minLength: 4)
                    footer
                }
                .padding(.horizontal, 4)
                .artworkBackground(track.artworkPath)
            } else {
                ContentUnavailableView("Not Playing", systemImage: "music.note")
            }
        }
        .sheet(isPresented: $showsQueue) {
            WatchQueueView()
        }
    }

    private func header(_ track: PlexMetadata) -> some View {
        HStack(spacing: 8) {
            WatchArtwork(path: track.artworkPath, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.headline)
                    .lineLimit(1)
                if let artist = track.artistName {
                    Text(artist)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func progress(_ track: PlexMetadata) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let total = track.durationSeconds ?? 0
            let elapsed = min(player.position(), total)
            VStack(spacing: 3) {
                ProgressBar(fraction: total > 0 ? elapsed / total : 0)
                HStack {
                    Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond))
                    Spacer()
                    Text("-") + Text(Duration.seconds(max(total - elapsed, 0)), format: .time(pattern: .minuteSecond))
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Previous"))
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Next"))
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack {
            Button { showsQueue = true } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel(Text("Up Next"))
            Spacer()
            SystemVolumeControl()
                .frame(width: 32, height: 32)
            Spacer()
            Button { player.shuffleUpNext() } label: {
                Image(systemName: "shuffle")
            }
            .accessibilityLabel(Text("Shuffle"))
        }
        .buttonStyle(.plain)
        .font(.body)
        .padding(.horizontal, 10)
        .padding(.bottom, 2)
    }
}

/// A thin bar, like the Music app's.
private struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
        }
        .frame(height: 4)
        .animation(.linear(duration: 1), value: fraction)
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

/// The queue: what played, what's on, what's next. A tap jumps there.
struct WatchQueueView: View {
    @Environment(WatchPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                    Button {
                        player.jump(to: index)
                        dismiss()
                    } label: {
                        HStack(spacing: 8) {
                            WatchArtwork(path: track.artworkPath, size: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(track.title)
                                    .lineLimit(1)
                                    .foregroundStyle(index == player.index ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                                if let artist = track.artistName {
                                    Text(artist)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .opacity(index < (player.index ?? 0) ? 0.5 : 1)
                    }
                    .id(index)
                }
            }
            .navigationTitle("Up Next")
            .onAppear { proxy.scrollTo(player.index ?? 0, anchor: .top) }
        }
    }
}

/// The system volume (the one the Digital Crown turns in the Music app).
struct SystemVolumeControl: WKInterfaceObjectRepresentable {
    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        let control = WKInterfaceVolumeControl(origin: .local)
        control.setTintColor(.white)
        // The Crown turns the volume as soon as the screen is up.
        DispatchQueue.main.async { control.focus() }
        return control
    }

    func updateWKInterfaceObject(_ control: WKInterfaceVolumeControl, context: Context) {}
}

// MARK: - Artwork colour

extension View {
    /// The navigation background tinted with the cover's colour, like the Music app.
    func artworkBackground(_ path: String?) -> some View {
        modifier(ArtworkBackground(path: path))
    }
}

private struct ArtworkBackground: ViewModifier {
    @Environment(WatchModel.self) private var model
    let path: String?
    @State private var color: Color?

    func body(content: Content) -> some View {
        content
            .containerBackground((color ?? .gray.opacity(0.4)).gradient, for: .navigation)
            .animation(.easeInOut(duration: 0.4), value: color)
            .task(id: path) {
                guard let path else {
                    color = nil
                    return
                }
                let pixels = ArtworkCache.pixels(for: 40)
                var image = ArtworkCache.shared.cached(path, pixels: pixels)
                if image == nil {
                    image = await ArtworkCache.shared.image(for: path, pixels: pixels, server: model.server)
                }
                color = image.flatMap(ArtworkColor.background(of:))
            }
    }
}

enum ArtworkColor {
    /// The cover's liveliest colour (the average of its most saturated tenth, so a blue
    /// sky wins over beige sand), darkened enough for white text on top.
    static func background(of image: UIImage) -> Color? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        struct HSB { var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0 }
        var colors: [HSB] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            var c = HSB(), alpha: CGFloat = 0
            UIColor(red: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255, blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
                .getHue(&c.h, saturation: &c.s, brightness: &c.b, alpha: &alpha)
            // Near-black and near-white pixels say little about the cover's colour.
            if c.b > 0.15 { colors.append(c) }
        }
        guard !colors.isEmpty else { return Color(white: 0.2) }
        let vivid = colors.sorted { $0.s * $0.b > $1.s * $1.b }.prefix(max(colors.count / 10, 1))
        // Hue is circular: average it as an angle.
        let x = vivid.map { cos($0.h * 2 * .pi) }.reduce(0, +), y = vivid.map { sin($0.h * 2 * .pi) }.reduce(0, +)
        var hue = atan2(y, x) / (2 * .pi)
        if hue < 0 { hue += 1 }
        let saturation = vivid.map(\.s).reduce(0, +) / CGFloat(vivid.count)
        return Color(hue: hue, saturation: min(saturation, 0.85), brightness: saturation < 0.12 ? 0.3 : 0.5)
    }
}
