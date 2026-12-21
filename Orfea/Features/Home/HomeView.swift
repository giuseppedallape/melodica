import SwiftUI
import PlexKit

/// Home: the components chosen in Settings, in their order, each in its own style.
struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings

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
            if library.home.isWaiting(for: components) {
                Task { await library.home.load(components) }
            }
            let favorites = components.filter { $0.kind == .favorites }
            guard !favorites.isEmpty else { return }
            Task { await library.home.load(favorites, force: true) }
        }
        // Back after a while, maybe on another day: only what's out of date loads.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await library.home.load(components) } }
        }
        .refreshable { await library.home.load(components, force: true) }
    }
}

private struct HomeLoad: Equatable {
    let library: ObjectIdentifier
    let queries: [HomeQuery]
}
