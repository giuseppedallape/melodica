#if os(macOS)
import SwiftUI
import PlexKit

/// The menu bar, as Music's: Controls for playback, the player's panels in View,
/// the MiniPlayer in Window, and Find for the library search.
struct MacCommands: Commands {
    let player: PlayerModel
    let app: AppModel
    let settings: AppSettings
    @FocusedValue(\.macWindow) private var window
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Personalize…") { openWindow(id: MacPersonalization.windowID) }
                .keyboardShortcut(",", modifiers: [.command, .option])
        }

        // There is no help book: an item that only says so is worse than none.
        CommandGroup(replacing: .help) {}

        // One library window, as Music: no File ▸ New Window.
        CommandGroup(replacing: .newItem) {}

        CommandGroup(after: .textEditing) {
            Button("Search Library") { window?.isSearchFocused = true }
                .keyboardShortcut("f")
                .disabled(window == nil)
        }

        CommandGroup(before: .toolbar) {
            Button(window?.showsNowPlaying == true ? "Hide Now Playing" : "Show Now Playing") {
                window?.showsNowPlaying.toggle()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(window == nil || player.current == nil)

            Button(window?.isShowing(.lyrics) == true ? "Hide Lyrics" : "Show Lyrics") {
                window?.toggleSidePanel(.lyrics)
            }
            .keyboardShortcut("l", modifiers: [.command, .option])
            .disabled(window == nil)

            Button(window?.isShowing(.queue) == true ? "Hide Up Next" : "Show Up Next") {
                window?.toggleSidePanel(.queue)
            }
            .keyboardShortcut("u", modifiers: [.command, .option])
            .disabled(window == nil)

            Divider()
        }

        // Home and the sections in the sidebar's order, ⌘1 onwards, as Music.
        CommandMenu("Go") {
            go("Home", .home, key: "1")
            let sections = settings.look.sidebar.shown
            ForEach(Array(sections.enumerated()), id: \.element) { index, item in
                if index < 8 {
                    go(item.title, .section(item), key: KeyEquivalent(Character(String(index + 2))))
                } else {
                    go(item.title, .section(item), key: nil)
                }
            }
            Divider()
            go("Playlists", .playlists, key: nil)
        }

        CommandMenu("Controls") {
            Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(player.current == nil)

            Divider()

            Button("Next") { player.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(!player.hasNext)
            Button("Previous") { player.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(player.current == nil)
            Button("Go to Current Song") { goToCurrentSong() }
                .keyboardShortcut("l")
                .disabled(player.current?.parentRatingKey == nil || window == nil)

            Divider()

            Button("Increase Volume") { player.volume = min(player.volume + 0.1, 1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button("Decrease Volume") { player.volume = max(player.volume - 0.1, 0) }
                .keyboardShortcut(.downArrow, modifiers: .command)

            Divider()

            Toggle("Shuffle", isOn: Binding(
                get: { player.isShuffled },
                set: { _ in player.toggleShuffle() }
            ))
            Picker("Repeat", selection: Binding(
                get: { player.repeatMode },
                set: { player.repeatMode = $0 }
            )) {
                Text("Off").tag(RepeatMode.off)
                Text("All").tag(RepeatMode.all)
                Text("One").tag(RepeatMode.one)
            }

            Divider()

            Menu("Equalizer") {
                Toggle("Equalizer", isOn: Binding(
                    get: { settings.equalizer.isOn },
                    set: { settings.equalizer.isOn = $0 }
                ))
                .keyboardShortcut("e", modifiers: [.command, .option])
                Divider()
                EqualizerProfileMenu(settings: settings)
                    .pickerStyle(.inline)
            }
        }

    }

    /// A sidebar section, from the keyboard, as Music's ⌘1…⌘7.
    private func go(_ title: LocalizedStringKey, _ destination: MacDestination, key: KeyEquivalent?) -> some View {
        Button(title) {
            window?.searchText = ""
            window?.showsNowPlaying = false
            window?.destination = destination
        }
        .keyboardShortcut(key.map { KeyboardShortcut($0) })
        .disabled(window == nil)
    }

    /// Opens the album of the song playing, from wherever the window was.
    private func goToCurrentSong() {
        guard let key = player.current?.parentRatingKey, case .ready(let library) = app.phase else { return }
        let window = window
        Task {
            guard let album = try? await library.server.item(key) else { return }
            window?.searchText = ""
            window?.showsNowPlaying = false
            window?.destination = .album(album)
        }
    }
}

enum MacScenes {
    static let miniPlayer = "miniPlayer"
}
#endif
