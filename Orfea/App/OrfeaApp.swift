import SwiftUI
import PlexKit

@main
struct OrfeaApp: App {
    @State private var app: AppModel
    @State private var player: PlayerModel
    @State private var settings: AppSettings
    @State private var outputs: OutputMonitor
    @State private var network: NetworkMonitor
    @State private var downloads: DownloadManager
    @State private var watchLink: WatchLink
    private let services: AppServices
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var appDelegate: MacAppDelegate
    #else
    @UIApplicationDelegateAdaptor private var appDelegate: IOSAppDelegate
    #endif

    init() {
        #if os(macOS)
        Self.keepsSidebarFlush()
        #endif
        let app = AppModel()
        let player = PlayerModel()
        let settings = AppSettings()
        player.engine.equalizer = settings.equalizer.output
        settings.equalizerChanged = { [weak player] curve in player?.engine.equalizer = curve }
        settings.streamingChanged = { [weak player] in player?.outputChanged() }
        // After the engine's told: the device in use may have another sound.
        let outputs = OutputMonitor(settings: settings)
        let network = NetworkMonitor()
        let downloads = DownloadManager(
            sessionIdentifier: DownloadManager.appSessionIdentifier,
            quality: { settings.downloadQuality },
            allowsCellular: { settings.downloadOverCellular }
        )
        _app = State(initialValue: app)
        _player = State(initialValue: player)
        _settings = State(initialValue: settings)
        _outputs = State(initialValue: outputs)
        _network = State(initialValue: network)
        _downloads = State(initialValue: downloads)
        // Widgets, Control Center and Shortcuts: ready before any window, since an
        // audio intent can launch the app in the background.
        let services = AppServices(app: app, player: player, settings: settings, downloads: downloads, network: network)
        self.services = services
        PlaybackBridge.shared.handler = { command in await services.handle(command) }
        #if os(iOS)
        SiriMedia.shared.services = services
        #endif
        // The Watch, as a remote for this player: active from launch, since a command can
        // wake the app in the background, before any window.
        let watchLink = WatchLink()
        app.watchLink = watchLink
        watchLink.remoteHandler = { command in await services.handleWatch(command) }
        watchLink.activate()
        services.observePlayerForWatch { [weak watchLink] state in watchLink?.sendRemoteState(state) }
        _watchLink = State(initialValue: watchLink)
        #if os(macOS)
        MacAppDelegate.player = player
        #endif
    }

    #if os(macOS)
    /// macOS 26 lifts every sidebar into an inset glass panel, macOS 27 sets it back flush
    /// with the window: ours is drawn as one surface with the page, so flush on both.
    /// AppKit's own switch, undocumented and read only by macOS 26; before any window.
    private static func keepsSidebarFlush() {
        if #unavailable(macOS 27) {
            UserDefaults.standard.set(false, forKey: "NSSplitViewItemSidebarDefaultsToFloatingAppearance")
        }
    }
    #endif

    var body: some Scene {
        #if os(macOS)
        // One library window, as Music: Window ▸ Orfea brings it back once closed.
        Window("Orfea", id: "main") {
            root
        }
        .commands { MacCommands(player: player, app: app, settings: settings) }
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
        // Window ▸ MiniPlayer, as Music's ⇧⌘M.
        .keyboardShortcut("m", modifiers: [.command, .shift])
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .windowLevel(.floating)
        .windowBackgroundDragBehavior(.enabled)
        .defaultWindowPlacement { _, context in
            let screen = context.defaultDisplay.visibleRect
            return WindowPlacement(CGPoint(x: screen.maxX - 320, y: screen.maxY - 320))
        }
        .restorationBehavior(.disabled)

        // Orfea ▸ Settings… (⌘,), as every Mac app, rather than a button in the window.
        Settings {
            MacSettingsView()
                .tint(settings.look.accent.color)
                .environment(app)
                .environment(player)
                .environment(settings)
                .environment(downloads)
                .environment(watchLink)
        }
        .windowResizability(.contentSize)

        // Orfea ▸ Personalize…: the iPhone's Personalization, in a window of its own.
        Window("Personalization", id: MacPersonalization.windowID) {
            MacPersonalizationWindow()
                .tint(settings.look.accent.color)
                .environment(app)
                .environment(player)
                .environment(settings)
                .environment(downloads)
                .environment(watchLink)
        }
        .defaultSize(width: 860, height: 640)
        .restorationBehavior(.disabled)
        // Opened from the Orfea menu (⌥⌘,), not listed among the windows to open.
        .commandsRemoved()

        // The player in the menu bar, from any app (Settings ▸ General).
        MenuBarExtra("Orfea", systemImage: "music.note", isInserted: $settings.showsMenuBarPlayer) {
            MacMenuBarPlayer()
                .tint(settings.look.accent.color)
                .environment(app)
                .environment(player)
                .environment(settings)
                .environment(downloads)
                .environment(watchLink)
        }
        .menuBarExtraStyle(.window)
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
            .softTopEdge()
            // Settings ▸ Personalization: Orfea's own colour unless another was picked.
            .tint(settings.look.accent.color)
            .environment(app)
            .environment(player)
            .environment(settings)
            .environment(outputs)
            .environment(network)
            .environment(downloads)
            .environment(watchLink)
            .onOpenURL { url in
                if let link = DeepLink(url) { app.pendingLink = link }
            }
            .task {
                await app.start()
            }
            .onChange(of: network.changes) { Task { await app.checkConnection() } }
    }
}
