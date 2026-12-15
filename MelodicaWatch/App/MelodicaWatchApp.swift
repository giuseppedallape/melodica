import SwiftUI
import PlexKit

@main
struct MelodicaWatchApp: App {
    @State private var model = WatchModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .environment(model.controller)
                .environment(model.downloads)
                .environment(model.settings)
                .task { await model.start() }
                .onOpenURL { url in model.pendingLink = WatchDeepLink(url) }
                .onChange(of: scenePhase) { _, phase in
                    // Back on screen: where is the iPhone's music now?
                    if phase == .active { model.controller.refresh() }
                }
        }
        // Relaunched in the background to finish downloads; the manager reconnects to its
        // session as soon as the model is created.
        .backgroundTask(.urlSession("dev.melodica.watch.downloads")) { }
    }
}
