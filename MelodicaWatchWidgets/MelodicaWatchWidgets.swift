import SwiftUI
import WidgetKit

/// Watch face complications and the Smart Stack: the song playing on the Watch with its
/// cover and progress, or the last album heard, ready to play again with a tap.
@main
struct MelodicaWatchWidgets: WidgetBundle {
    var body: some Widget {
        MelodicaComplication()
    }
}

struct MelodicaComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchWidgetSnapshot.widgetKind, provider: Provider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(for: .widget) { BackgroundTint(entry: entry) }
        }
        .configurationDisplayName("Melodica")
        .description("What's playing on your Watch, or the last album you heard.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WatchWidgetSnapshot?
    var relevance: TimelineEntryRelevance?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: WatchWidgetSnapshot(
            title: "Song", artist: "Artist", albumTitle: "Album", albumID: nil, isPlaying: true,
            position: 60, duration: 200, writtenAt: .now, artworkFile: nil
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview && WatchWidgetSnapshot.read() == nil ? placeholder(in: context) : current())
    }

    /// The app reloads the timeline whenever the song, or play/pause, changes. While a song
    /// plays, a second entry takes over when it would end, in case nothing else follows.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = current()
        var entries = [now]
        if let snapshot = now.snapshot, let end = snapshot.playingInterval?.upperBound, end > .now {
            var stopped = snapshot
            stopped.isPlaying = false
            stopped.position = snapshot.duration ?? 0
            entries.append(Entry(date: end, snapshot: stopped, relevance: TimelineEntryRelevance(score: 10)))
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func current() -> Entry {
        let snapshot = WatchWidgetSnapshot.read()
        // Up the Smart Stack while music plays.
        return Entry(date: .now, snapshot: snapshot,
                     relevance: TimelineEntryRelevance(score: snapshot?.isPlaying == true ? 100 : 10))
    }
}

// MARK: - Views

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    private var snapshot: WatchWidgetSnapshot? { entry.snapshot }

    var body: some View {
        content
            .widgetURL(link)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular: rectangular
        case .accessoryCircular: circular
        case .accessoryCorner: corner
        default: inline
        }
    }

    /// Playing: Now Playing. Otherwise the last album, to start it again.
    private var link: URL? {
        guard let snapshot else { return nil }
        if snapshot.isPlaying { return WatchWidgetSnapshot.nowPlayingURL }
        return snapshot.albumID.flatMap(WatchWidgetSnapshot.albumURL) ?? WatchWidgetSnapshot.nowPlayingURL
    }

    // MARK: Rectangular

    @ViewBuilder
    private var rectangular: some View {
        if let snapshot {
            HStack(spacing: 8) {
                Cover(image: snapshot.artwork, cornerRadius: 6)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 1) {
                    if snapshot.isPlaying {
                        Text(snapshot.title)
                            .font(.headline)
                            .widgetAccentable()
                        HStack(spacing: 3) {
                            if snapshot.onPhone == true {
                                Image(systemName: "iphone")
                            }
                            if let artist = snapshot.artist {
                                Text(artist)
                            }
                        }
                        .foregroundStyle(.secondary)
                        ProgressBar(snapshot: snapshot)
                            .padding(.top, 2)
                    } else {
                        Label("Last Played", systemImage: "clock.arrow.circlepath")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .labelStyle(.titleOnly)
                        Text(snapshot.albumTitle ?? snapshot.title)
                            .font(.headline)
                            .widgetAccentable()
                        if let artist = snapshot.artist {
                            Text(artist)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: 8) {
                Cover(image: nil, cornerRadius: 6)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Melodica")
                        .font(.headline)
                        .widgetAccentable()
                    Text("Your music, on your wrist")
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Circular

    @ViewBuilder
    private var circular: some View {
        if let snapshot, let interval = snapshot.playingInterval {
            // The ring fills as the song plays, around the cover.
            ProgressView(timerInterval: interval, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                Cover(image: snapshot.artwork, cornerRadius: 40, glyphSize: 14)
                    .clipShape(.circle)
                    .padding(3)
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
        } else {
            ZStack {
                AccessoryWidgetBackground()
                if let image = snapshot?.artwork {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(.accentedDesaturated)
                        .scaledToFill()
                        .clipShape(.circle)
                        .padding(2)
                } else {
                    Image(systemName: "music.note")
                        .font(.title2.weight(.semibold))
                        .widgetAccentable()
                }
            }
        }
    }

    // MARK: Corner

    @ViewBuilder
    private var corner: some View {
        let glyph = ZStack {
            AccessoryWidgetBackground()
            Image(systemName: snapshot?.isPlaying == true ? "waveform" : "music.note")
                .font(.title3.weight(.semibold))
                .widgetAccentable()
        }
        if let snapshot, let interval = snapshot.playingInterval {
            glyph.widgetLabel {
                ProgressView(timerInterval: interval, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            }
        } else {
            glyph.widgetLabel {
                Text(snapshot.map { $0.albumTitle ?? $0.title } ?? "Melodica")
            }
        }
    }

    // MARK: Inline

    private var inline: some View {
        Label {
            if let snapshot {
                if snapshot.isPlaying, let artist = snapshot.artist {
                    Text("\(snapshot.title) · \(artist)")
                } else {
                    Text(snapshot.isPlaying ? snapshot.title : (snapshot.albumTitle ?? snapshot.title))
                }
            } else {
                Text("Melodica")
            }
        } icon: {
            Image(systemName: snapshot?.isPlaying == true ? "waveform" : "music.note")
        }
    }
}

/// The cover, or a note on a tinted square without one. Desaturated on tinted faces.
private struct Cover: View {
    let image: UIImage?
    var cornerRadius: CGFloat
    var glyphSize: CGFloat = 18

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(.tint.opacity(0.35))
                    Image(systemName: "music.note")
                        .font(.system(size: glyphSize, weight: .semibold))
                        .widgetAccentable()
                }
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
    }
}

/// A thin bar that moves by itself while the song plays.
private struct ProgressBar: View {
    let snapshot: WatchWidgetSnapshot

    var body: some View {
        Group {
            if let interval = snapshot.playingInterval {
                ProgressView(timerInterval: interval, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: snapshot.fraction)
            }
        }
        .progressViewStyle(.linear)
        .tint(.white)
        .widgetAccentable()
    }
}

/// In the Smart Stack, the cover's colour behind the widget (watch faces don't show it).
private struct BackgroundTint: View {
    let entry: Entry

    var body: some View {
        if let image = entry.snapshot?.artwork, let color = ArtworkColor.background(of: image) {
            Rectangle().fill(color.gradient)
        } else {
            Rectangle().fill(.fill.tertiary)
        }
    }
}
