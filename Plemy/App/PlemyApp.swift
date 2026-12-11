import SwiftUI
import PlexKit

@main
struct PlemyApp: App {
    @State private var app = AppModel()
    @State private var player = PlayerModel()
    @State private var settings: AppSettings
    @State private var network = NetworkMonitor()
    @State private var downloads: DownloadManager
    @State private var watchLink = WatchLink()

    init() {
        let settings = AppSettings()
        _settings = State(initialValue: settings)
        _downloads = State(initialValue: DownloadManager(
            sessionIdentifier: DownloadManager.appSessionIdentifier,
            quality: { settings.downloadQuality },
            allowsCellular: { settings.downloadOverCellular }
        ))
    }

    var body: some Scene {
        #if os(macOS)
        // One library window, as Music: Window ▸ Plemy brings it back once closed.
        Window("Plemy", id: "main") {
            root
        }
        .commands { MacCommands(player: player, app: app) }
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)

        Window("MiniPlayer", id: MacScenes.miniPlayer) {
            MacMiniPlayer()
                .environment(app)
                .environment(player)
                .environment(settings)
                .environment(downloads)
                .environment(watchLink)
        }
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .windowLevel(.floating)
        .windowBackgroundDragBehavior(.enabled)
        .defaultWindowPlacement { _, context in
            let screen = context.defaultDisplay.visibleRect
            return WindowPlacement(CGPoint(x: screen.maxX - 320, y: screen.maxY - 320))
        }
        .restorationBehavior(.disabled)

        // Plemy ▸ Settings… (⌘,), as every Mac app, rather than a button in the window.
        Settings {
            NavigationStack { SettingsView() }
                .frame(width: 520, height: 620)
                .environment(app)
                .environment(settings)
                .environment(downloads)
                .environment(watchLink)
        }
        #else
        WindowGroup {
            root
        }
        .commands { PlaybackCommands(player: player) }
        // Relaunched in the background to finish downloads: the manager reconnects to the
        // session when it's created, which happens before this runs.
        .backgroundTask(.urlSession(DownloadManager.appSessionIdentifier)) { }
        #endif
    }

    private var root: some View {
        RootView()
            // Settings ▸ Personalization: Plemy's own colour unless another was picked.
            .tint(settings.look.accent.color)
            .environment(app)
            .environment(player)
            .environment(settings)
            .environment(network)
            .environment(downloads)
            .environment(watchLink)
            .task {
                app.watchLink = watchLink
                watchLink.activate()
                await app.start()
            }
    }
}
