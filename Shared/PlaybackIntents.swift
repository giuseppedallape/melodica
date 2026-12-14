import AppIntents

/// What widgets, controls, Shortcuts and Siri can ask the player to do.
nonisolated enum PlaybackCommand: Sendable {
    case toggle
    case setPlaying(Bool)
    case next
    case previous
    case playAlbum(String, shuffled: Bool)
    case shuffleFavorites
}

/// Where playback intents land. Audio intents run in the app's process (launched in the
/// background if needed): the app sets the handler as it starts; in the widget
/// extension it's never set nor called.
@MainActor
final class PlaybackBridge {
    static let shared = PlaybackBridge()
    var handler: ((PlaybackCommand) async -> Void)?

    func run(_ command: PlaybackCommand) async {
        await handler?(command)
    }
}

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Plays or pauses what's playing in Melodica.")

    func perform() async throws -> some IntentResult {
        await PlaybackBridge.shared.run(.toggle)
        return .result()
    }
}

/// The Control Center switch: on is playing.
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"

    @Parameter(title: "Playing")
    var value: Bool

    func perform() async throws -> some IntentResult {
        await PlaybackBridge.shared.run(.setPlaying(value))
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song"
    static let description = IntentDescription("Skips to the next song in Melodica.")

    func perform() async throws -> some IntentResult {
        await PlaybackBridge.shared.run(.next)
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Song"
    static let description = IntentDescription("Goes back to the previous song in Melodica.")

    func perform() async throws -> some IntentResult {
        await PlaybackBridge.shared.run(.previous)
        return .result()
    }
}

struct PlayAlbumIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Album"
    static let isDiscoverable = false

    @Parameter(title: "Album")
    var albumKey: String

    @Parameter(title: "Shuffle", default: false)
    var shuffled: Bool

    init() {}

    init(albumKey: String, shuffled: Bool = false) {
        self.albumKey = albumKey
        self.shuffled = shuffled
    }

    func perform() async throws -> some IntentResult {
        await PlaybackBridge.shared.run(.playAlbum(albumKey, shuffled: shuffled))
        return .result()
    }
}

struct ShuffleFavoritesIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle Favorite Songs"
    static let description = IntentDescription("Plays your five-star songs in Melodica, shuffled.")

    func perform() async throws -> some IntentResult {
        await PlaybackBridge.shared.run(.shuffleFavorites)
        return .result()
    }
}
