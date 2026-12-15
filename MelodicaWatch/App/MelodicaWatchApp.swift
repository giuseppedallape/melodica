import SwiftUI
import PlexKit

@main
struct MelodicaWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .environment(model.player)
                .environment(model.downloads)
                .environment(model.settings)
                .task { await model.start() }
                .onOpenURL { url in model.pendingLink = WatchDeepLink(url) }
        }
        // Relaunched in the background to finish downloads; the manager reconnects to its
        // session as soon as the model is created.
        .backgroundTask(.urlSession("dev.melodica.watch.downloads")) { }
    }
}
