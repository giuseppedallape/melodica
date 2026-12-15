import SwiftUI
import WidgetKit

/// Watch face complications: a tap opens Melodica. The rectangular one shows what's
/// playing on the Watch, which the app writes to the shared App Group.
@main
struct MelodicaWatchWidgets: WidgetBundle {
    var body: some Widget {
        MelodicaComplication()
    }
}

struct MelodicaComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "dev.melodica.watch.complication", provider: Provider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Melodica")
        .description("Open Melodica, and see what's playing.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let title: String?
    let artist: String?
}

/// What the Watch app saved (see WatchPlayer); nothing when it's not playing.
enum SharedNowPlaying {
    static let defaults = UserDefaults(suiteName: "group.dev.melodica.Melodica")
    static let title = "watch.nowPlaying.title"
    static let artist = "watch.nowPlaying.artist"
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, title: "Song", artist: "Artist")
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // The app reloads the timeline when the song changes.
        completion(Timeline(entries: [current()], policy: .never))
    }

    private func current() -> Entry {
        let defaults = SharedNowPlaying.defaults
        return Entry(date: .now, title: defaults?.string(forKey: SharedNowPlaying.title),
                     artist: defaults?.string(forKey: SharedNowPlaying.artist))
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        switch family {
        case .accessoryCorner:
            Image(systemName: "music.note")
                .font(.title2.weight(.semibold))
                .widgetLabel {
                    Text(entry.title ?? "Melodica")
                }
                .widgetAccentable()
        case .accessoryInline:
            Label {
                Text(entry.title ?? "Melodica")
            } icon: {
                Image(systemName: "music.note")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Label("Melodica", systemImage: "music.note")
                    .font(.headline)
                    .widgetAccentable()
                if let title = entry.title {
                    Text(title).lineLimit(1)
                    if let artist = entry.artist {
                        Text(artist)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("Your music, on your wrist")
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "music.note")
                    .font(.title2.weight(.semibold))
                    .widgetAccentable()
            }
        }
    }
}
