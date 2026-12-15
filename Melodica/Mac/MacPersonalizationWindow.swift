#if os(macOS)
import SwiftUI
import PlexKit

/// Melodica ▸ Personalize… : the iPhone's Personalization in a window of its own, as
/// System Settings: the pages in a sidebar, the one chosen beside it. Its own window, so
/// the pages can have their toolbar (Home's +) and push their options.
struct MacPersonalizationWindow: View {
    enum Page: String, Hashable, CaseIterable, Identifiable {
        case player, lyrics, accent, home, library
        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .player: "Themes and Style"
            case .lyrics: "Lyrics"
            case .accent: "Accent Color"
            case .home: "Home"
            case .library: "Library"
            }
        }

        var systemImage: String {
            switch self {
            case .player: "play.rectangle.fill"
            case .lyrics: "quote.bubble.fill"
            case .accent: "paintpalette.fill"
            case .home: "rectangle.grid.1x2.fill"
            case .library: "square.stack.fill"
            }
        }

        var color: Color {
            switch self {
            case .player: .pink
            case .lyrics: .purple
            case .accent: .orange
            case .home: .red
            case .library: .indigo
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
        }
    }
}

enum MacPersonalization {
    static let windowID = "personalization"
}
#endif
