import SwiftUI
import WidgetKit
import AppIntents

@main
struct OrfeaWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        AlbumOfTheDayWidget()
        RecentlyPlayedWidget()
        TopAlbumsWidget()
        FavoritesWidget()
        PlayPauseControl()
        ShuffleFavoritesControl()
    }
}

// MARK: Control Center

/// Play and pause from Control Center, the Lock Screen or the Action button.
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.playPauseControl, provider: Provider()) { isPlaying in
            ControlWidgetToggle("Orfea", isOn: isPlaying, action: SetPlayingIntent()) { isOn in
                Label(isOn ? "Playing" : "Paused", systemImage: isOn ? "pause.fill" : "play.fill")
            }
            .tint(Color.brand)
        }
        .displayName("Play or Pause")
        .description("Plays or pauses what's playing in Orfea.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool {
            WidgetStore.read().nowPlaying?.isLive ?? false
        }
    }
}

struct ShuffleFavoritesControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ShuffleFavoritesControl") {
            ControlWidgetButton(action: ShuffleFavoritesIntent()) {
                Label("Shuffle Favorites", systemImage: "heart.circle.fill")
            }
        }
        .displayName("Shuffle Favorites")
        .description("Plays your five-star songs, shuffled.")
    }
}
