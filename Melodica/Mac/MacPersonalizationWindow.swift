#if os(macOS)
import SwiftUI
import PlexKit

/// Melodica ▸ Personalize… : the iPhone's Personalization in a window of its own, as
/// System Settings: the pages in a sidebar, the one chosen beside it. Its own window, so
/// the pages can have their toolbar (Home's +) and push their options.
struct MacPersonalizationWindow: View {
    enum Page: String, Hashable, CaseIterable, Identifiable {
        case player, lyrics, accent, home, library, sidebar
        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .player: "Themes and Style"
            case .lyrics: "Lyrics"
            case .accent: "Accent Color"
            case .home: "Home"
            case .library: "Library"
            case .sidebar: "Sidebar"
            }
        }

        var systemImage: String {
            switch self {
            case .player: "play.rectangle.fill"
            case .lyrics: "quote.bubble.fill"
            case .accent: "paintpalette.fill"
            case .home: "rectangle.grid.1x2.fill"
            case .library: "square.stack.fill"
            case .sidebar: "sidebar.left"
            }
        }

        var color: Color {
            switch self {
            case .player: .pink
            case .lyrics: .purple
            case .accent: .orange
            case .home: .red
            case .library: .indigo
            case .sidebar: .blue
            }
        }
    }

    @Environment(AppSettings.self) private var settings
    @SceneStorage("mac.personalization.page") private var page: Page = .player
    @State private var confirmsReset = false

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Page?>(get: { page }, set: { if let new = $0 { page = new } })) {
                Section("Player") {
                    row(.player)
                    row(.lyrics)
                }
                Section("App") {
                    row(.accent)
                    row(.home)
                    row(.library)
                    row(.sidebar)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
            .safeAreaInset(edge: .bottom) {
                Button("Reset to Default…") { confirmsReset = true }
                    .disabled(settings.look == Look())
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            NavigationStack {
                detail
            }
            .id(page)
        }
        .frame(minWidth: 760, minHeight: 560)
        .confirmationDialog("Reset to Default", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset to Default", role: .destructive) {
                withAnimation(.smooth) { settings.look = Look() }
            }
        } message: {
            Text("The player, lyrics, accent colour, Home and the library's lists go back to how Melodica comes.")
        }
    }

    private func row(_ page: Page) -> some View {
        Label {
            Text(page.title)
        } icon: {
            Image(systemName: page.systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(page.color.gradient, in: .rect(cornerRadius: 5))
        }
        .tag(page)
    }

    @ViewBuilder
    private var detail: some View {
        switch page {
        case .player: PlayerLookSettings()
        case .lyrics: LyricsSettings()
        case .accent: AccentSettings()
        case .home: HomeEditor()
        case .library: LibrarySettings()
        case .sidebar: MacSidebarSettings()
        }
    }
}

/// Personalize ▸ Sidebar: the icons' style, the rows' size, and which sections show,
/// in what order.
private struct MacSidebarSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let look = settings.look.sidebar
        Form {
            Section("Look") {
                OptionRow(title: "Icons", selection: $settings.look.sidebar.icons)
                OptionRow(title: "Size", selection: $settings.look.sidebar.rowSize)
                Toggle("Playlist Covers", isOn: $settings.look.sidebar.showsPlaylistArtwork)
                Toggle("Pinned Items", isOn: $settings.look.sidebar.showsPins)
            }
            Section {
                List {
                    ForEach(look.all) { item in
                        HStack {
                            Toggle(isOn: Binding(
                                get: { look.isShown(item) },
                                set: { settings.look.sidebar.setShown(item, $0) }
                            )) {
                                SidebarRow(title: item.title, systemImage: item.systemImage, color: item.color, icons: look.icons)
                            }
                            .toggleStyle(.checkbox)
                            Spacer()
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { settings.look.sidebar.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(height: CGFloat(look.all.count) * 30 + 12)
                .scrollDisabled(true)
                .scrollContentBackground(.hidden)
            } header: {
                Text("Library Sections")
            } footer: {
                Text("Drag to reorder. ⌘2, ⌘3… in the Go menu follow this order. You can also hover over Library in the sidebar and click Edit.")
            }
            Section {
                Button("Restore Default Sidebar") {
                    withAnimation(.smooth) { settings.look.sidebar = SidebarLook() }
                }
                .disabled(look == SidebarLook())
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sidebar")
        .animation(.smooth, value: look)
    }
}

enum MacPersonalization {
    static let windowID = "personalization"
}
#endif
