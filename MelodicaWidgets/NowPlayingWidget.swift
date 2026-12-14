import SwiftUI
import WidgetKit
import AppIntents

/// What's playing, with live progress and the transport, from the Home Screen to the
/// Lock Screen.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.nowPlaying, provider: SnapshotProvider()) { entry in
            NowPlayingView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("What's playing, with play, pause and skip.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

private struct NowPlayingView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let track = entry.snapshot.nowPlaying {
            content(track)
                .widgetURL(DeepLink.nowPlaying.url)
        } else {
            NothingPlaying(family: family)
        }
    }

    @ViewBuilder
    private func content(_ track: WidgetTrack) -> some View {
        switch family {
        case .systemSmall: SmallNowPlaying(track: track)
        case .systemMedium: MediumNowPlaying(track: track)
        case .systemLarge: LargeNowPlaying(track: track)
        case .accessoryRectangular: RectangularNowPlaying(track: track)
        case .accessoryCircular: CircularNowPlaying(track: track)
        default: InlineNowPlaying(track: track)
        }
    }
}

extension WidgetTrack {
    /// Playing, and not past its end: if the app was closed mid-song, the snapshot
    /// would otherwise say it plays forever.
    var isLive: Bool { isPlaying && endDate > .now }
}

// MARK: Home Screen

private struct SmallNowPlaying: View {
    let track: WidgetTrack

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                CoverImage(albumKey: track.albumKey, colors: track.colors, pixels: 200)
                    .frame(width: 62, height: 62)
                    .clipShape(.rect(cornerRadius: 9))
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                Spacer(minLength: 0)
                PlayPauseButton(isPlaying: track.isLive, size: 34)
            }
            Spacer(minLength: 6)
            PlayingEyebrow(isPlaying: track.isLive)
                .foregroundStyle(.secondary)
            Text(track.title)
                .font(.headline)
                .lineLimit(2)
                .widgetAccentable()
            if let artist = track.artist {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .trackBackground(track.colors)
    }
}

private struct MediumNowPlaying: View {
    let track: WidgetTrack

    var body: some View {
        HStack(spacing: 15) {
            CoverImage(albumKey: track.albumKey, colors: track.colors, pixels: 400)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 3)

            VStack(alignment: .leading, spacing: 2) {
                PlayingEyebrow(isPlaying: track.isLive)
                    .foregroundStyle(.secondary)
                Text(track.title)
                    .font(.headline)
                    .lineLimit(2)
                    .widgetAccentable()
                if let artist = track.artist {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                TrackProgress(track: track, showsTimes: false)
                Transport(isPlaying: track.isLive, size: 30)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(15)
        .trackBackground(track.colors)
    }
}

private struct LargeNowPlaying: View {
    let track: WidgetTrack

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A sleeve with its record sliding out.
            GeometryReader { proxy in
                let side = min(proxy.size.height, proxy.size.width * 0.62)
                ZStack(alignment: .leading) {
                    VinylDisc(albumKey: track.albumKey, colors: track.colors)
                        .frame(width: side * 0.94, height: side * 0.94)
                        .offset(x: side * 0.52)
                    CoverImage(albumKey: track.albumKey, colors: track.colors, pixels: 600)
                        .frame(width: side, height: side)
                        .clipShape(.rect(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.35), radius: 12, y: 5)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 2) {
                PlayingEyebrow(isPlaying: track.isLive)
                    .foregroundStyle(.secondary)
                Text(track.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .widgetAccentable()
                Text([track.artist, track.album].compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.top, 14)

            TrackProgress(track: track, showsTimes: true)
                .padding(.top, 12)
            Transport(isPlaying: track.isLive, size: 40)
                .padding(.top, 8)
        }
        .padding(18)
        .trackBackground(track.colors)
    }
}

/// Nothing yet: an invitation to start something good.
private struct NothingPlaying: View {
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryCircular:
            Button(intent: ShuffleFavoritesIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "music.note")
                        .font(.title2.weight(.semibold))
                }
            }
            .buttonStyle(.plain)
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular, .accessoryInline:
            Label("Not Playing", systemImage: "music.note")
                .containerBackground(.clear, for: .widget)
        default:
            VStack(alignment: family == .systemSmall ? .leading : .center, spacing: 6) {
                Image(systemName: "music.note")
                    .font(.system(size: family == .systemSmall ? 26 : 34, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text("Not Playing")
                    .font(.headline)
                Text("Your favourite songs are one tap away.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(family == .systemSmall ? .leading : .center)
                Button(intent: ShuffleFavoritesIntent()) {
                    Label("Shuffle Favorites", systemImage: "shuffle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: family == .systemSmall ? .infinity : nil)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.brand)
                .buttonBorderShape(.capsule)
                .padding(.top, 4)
            }
            .padding(15)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: family == .systemSmall ? .leading : .center)
            .containerBackground(for: .widget) { Color("WidgetBackground") }
        }
    }
}

// MARK: Lock Screen

private struct RectangularNowPlaying: View {
    let track: WidgetTrack

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label {
                Text(track.title).font(.headline)
            } icon: {
                Image(systemName: track.isLive ? "waveform" : "pause.fill")
            }
            .lineLimit(1)
            .widgetAccentable()
            if let artist = track.artist {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            TrackProgress(track: track, showsTimes: false)
                .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }
}

/// Progress around the button, which plays and pauses.
private struct CircularNowPlaying: View {
    let track: WidgetTrack

    var body: some View {
        Button(intent: TogglePlaybackIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                Group {
                    if track.isLive {
                        ProgressView(timerInterval: track.startDate...track.endDate, countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                    } else {
                        ProgressView(value: track.progress)
                    }
                }
                .progressViewStyle(.circular)
                .widgetAccentable()
                Image(systemName: track.isLive ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(track.isLive ? Text("Pause") : Text("Play"))
        .containerBackground(.clear, for: .widget)
    }
}

private struct InlineNowPlaying: View {
    let track: WidgetTrack

    var body: some View {
        Label {
            Text([track.title, track.artist].compactMap(\.self).joined(separator: " — "))
        } icon: {
            Image(systemName: track.isLive ? "waveform" : "pause.fill")
        }
        .containerBackground(.clear, for: .widget)
    }
}

// MARK: Pieces

private struct PlayingEyebrow: View {
    let isPlaying: Bool

    var body: some View {
        if isPlaying {
            Label { Eyebrow(text: "Now Playing") } icon: {
                Image(systemName: "waveform").symbolEffect(.variableColor.iterative, options: .repeating)
            }
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
        } else {
            Eyebrow(text: "Paused")
        }
    }
}

/// A live bar while playing (WidgetKit animates it, no reloads), still when paused.
private struct TrackProgress: View {
    let track: WidgetTrack
    let showsTimes: Bool

    var body: some View {
        VStack(spacing: 3) {
            Group {
                if track.isLive {
                    ProgressView(timerInterval: track.startDate...track.endDate, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                } else {
                    ProgressView(value: track.progress)
                }
            }
            .progressViewStyle(.linear)
            .tint(.primary)
            .widgetAccentable()

            if showsTimes {
                HStack {
                    if track.isLive {
                        Text(track.startDate, style: .timer)
                    } else {
                        Text(Duration.seconds(track.elapsed).formatted(.time(pattern: .minuteSecond)))
                    }
                    Spacer()
                    Text(Duration.seconds(track.duration).formatted(.time(pattern: .minuteSecond)))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct Transport: View {
    let isPlaying: Bool
    let size: CGFloat

    var body: some View {
        HStack {
            Button(intent: PreviousTrackIntent()) {
                Image(systemName: "backward.fill")
                    .font(.system(size: size * 0.55))
                    .frame(maxWidth: .infinity, minHeight: size)
            }
            .accessibilityLabel("Previous")
            PlayPauseButton(isPlaying: isPlaying, size: size, framed: false)
                .frame(maxWidth: .infinity)
            Button(intent: NextTrackIntent()) {
                Image(systemName: "forward.fill")
                    .font(.system(size: size * 0.55))
                    .frame(maxWidth: .infinity, minHeight: size)
            }
            .accessibilityLabel("Next")
        }
        .buttonStyle(.plain)
    }
}

private struct PlayPauseButton: View {
    let isPlaying: Bool
    let size: CGFloat
    /// In a disc, as a standalone control; bare in a row of controls.
    var framed = true

    var body: some View {
        Button(intent: TogglePlaybackIntent()) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: framed ? size * 0.42 : size * 0.72))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background {
                    if framed { Circle().fill(.primary.opacity(0.16)) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
    }
}

extension View {
    /// The song's cover colours, with text to match.
    func trackBackground(_ colors: WidgetColors?) -> some View {
        modifier(TrackBackground(colors: colors))
    }
}

private struct TrackBackground: ViewModifier {
    let colors: WidgetColors?
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content
            .foregroundStyle(renderingMode == .fullColor ? (colors?.foreground ?? .white) : .primary)
            .environment(\.colorScheme, renderingMode == .fullColor && !(colors?.isLight ?? false) ? .dark : .light)
            .containerBackground(for: .widget) {
                colors?.gradient ?? WidgetColors.fallbackGradient
            }
    }
}
