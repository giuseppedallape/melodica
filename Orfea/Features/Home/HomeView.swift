import SwiftUI
import PlexKit

/// Home: the components chosen in Settings, in their order, each in its own style.
struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(AppModel.self) private var app
    @Environment(NetworkMonitor.self) private var network: NetworkMonitor?

    @Environment(\.scenePhase) private var scenePhase
    @State private var showsSettings = false

    private var components: [HomeComponent] {
        settings.look.homeComponents.filter { !$0.isHidden }
    }

    var body: some View {
        let components = components
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                PageTitle("Home")
                    .padding(.bottom, -14)
                // In the page: as an overlay of the scroll view it isn't drawn.
                if library.home.hasFailed(components) {
                    ContentUnavailableView {
                        Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                    } description: {
                        if let error = library.home.lastError { Text(error) }
                    } actions: {
                        Button("Retry") { Task { await library.home.load(components) } }
                            .buttonStyle(.bordered)
                    }
                    .padding(.top, 120)
                }
                ForEach(components) { component in
                    HomeComponentView(component: component)
                }
            }
            .padding(.vertical)
            .animation(.smooth, value: components)
        }
        .overlay {
            if library.home.isWaiting(for: components) { ProgressView() }
        }
        .tabTitle("Home")
        #if os(iOS)
        // The Mac has them in the app menu (⌘,).
        .toolbar {
            ToolbarItem {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack { SettingsView() }
                .softTopEdge()
        }
        #endif
        // New or changed components load as they appear in the list.
        // Keyed by the library too: a new connection brings a new feed, and a load cut
        // short (the window rebuilt while signing in) is tried again.
        .task(id: HomeLoad(library: ObjectIdentifier(library), queries: components.map(\.query))) {
            await library.home.load(components)
        }
        // Stars change elsewhere (the player): refresh them whenever Home comes back.
        .onAppear {
            Task { await library.home.load(components) }
            let favorites = components.filter { $0.kind == .favorites }
            guard !favorites.isEmpty else { return }
            Task { await library.home.load(favorites, force: true) }
        }
        // Back after a while, maybe on another day: only what's out of date loads.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await app.checkConnection() }
            Task { await library.home.load(components) }
        }
        // No answer: maybe the server is at another address now. Back online: what's missing.
        .onChange(of: library.home.troubles) { Task { await app.checkConnection() } }
        .onChange(of: network?.changes) { Task { await library.home.load(components) } }
        .refreshable { await library.home.load(components, force: true) }
    }
}

private struct HomeLoad: Equatable {
    let library: ObjectIdentifier
    let queries: [HomeQuery]
}
