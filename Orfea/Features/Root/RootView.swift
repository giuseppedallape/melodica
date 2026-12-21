import SwiftUI
import PlexKit

/// Switches between onboarding, connection states and the main app.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            switch app.phase {
            case .launching:
                ProgressView()
            case .signedOut, .awaitingApproval:
                SignInView()
            case .choosingServer(let servers):
                NavigationStack { ServerPickerView(servers: servers) }
            case .connecting(let name):
                VStack(spacing: 12) {
                    ProgressView()
                    if let name {
                        Text("Connecting to \(name)…")
                    } else {
                        Text("Connecting…")
                    }
                }
                .foregroundStyle(.secondary)
            case .ready(let library):
                #if os(macOS)
                MacRootView()
                    .environment(library)
                    .id(library.server.id)
                #else
                ShellView()
                    .environment(library)
                    .id(library.server.id)
                #endif
            case .offline:
                OfflineRootView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Something Went Wrong", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await app.retry() } }
                        .buttonStyle(.glassProminent)
                    Button("Sign Out", role: .destructive) { app.signOut() }
                }
            }
        }
        .animation(.default, value: phaseID)
    }

    private var phaseID: Int {
        switch app.phase {
        case .launching: 0
        case .signedOut: 1
        case .awaitingApproval: 2
        case .choosingServer: 3
        case .connecting: 4
        case .ready: 5
        case .failed: 6
        case .offline: 7
        }
    }
}

#if os(iOS)
/// The iPad with room to spare gets the Mac's window: sidebar, the player floating over the
/// page, lyrics and Up Next beside it. Squeezed by multitasking, and on the iPhone, tabs.
private struct ShellView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat?

    /// The sidebar and a page of 610 points at least: an iPad in landscape, a large one
    /// upright. Narrower, the sidebar would squeeze the page: the tabs instead.
    private static let desktopWidth: CGFloat = 900

    var body: some View {
        Group {
            if let width {
                if UIDevice.current.userInterfaceIdiom == .pad, sizeClass == .regular, width >= Self.desktopWidth {
                    MacRootView()
                        .environment(\.isDesktop, true)
                } else {
                    MainTabView()
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
#endif
