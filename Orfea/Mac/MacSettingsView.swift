#if os(macOS)
import SwiftUI
import PlexKit

/// Orfea ▸ Settings… (⌘,), as Mac apps have it: one tab per subject in the window's
/// toolbar, each a short grouped form. Everything the iPhone's Settings has that makes
/// sense on a Mac, with Personalization (the player, lyrics, colours, Home, the library)
/// as its own tab.
struct MacSettingsView: View {
    enum Pane: Hashable { case general, playback, devices, downloads, appearance }

    @AppStorage("settings.mac.pane") private var pane = Pane.general

    var body: some View {
        TabView(selection: $pane) {
            Tab("General", systemImage: "gearshape", value: Pane.general) {
                MacGeneralSettings()
                    .frame(width: 560, height: 470)
            }
            Tab("Playback", systemImage: "play.circle", value: Pane.playback) {
                MacPlaybackSettings()
                    .frame(width: 560, height: 640)
            }
            Tab("Devices", systemImage: "headphones", value: Pane.devices) {
                DevicesSettings()
                    .frame(width: 560, height: 510)
            }
            Tab("Downloads", systemImage: "arrow.down.circle", value: Pane.downloads) {
                MacDownloadSettings()
                    .frame(width: 560, height: 360)
            }
            Tab("Appearance", systemImage: "paintpalette", value: Pane.appearance) {
                MacAppearanceSettings()
                    .frame(width: 560, height: 360)
            }
        }
        .scenePadding(.minimum)
    }
}

extension MacSettingsView.Pane: RawRepresentable {
    init?(rawValue: String) {
        switch rawValue {
        case "general": self = .general
        case "playback": self = .playback
        case "devices": self = .devices
        case "downloads": self = .downloads
        case "appearance": self = .appearance
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .general: "general"
        case .playback: "playback"
        case .devices: "devices"
        case .downloads: "downloads"
        case .appearance: "appearance"
        }
    }
}

/// The account, the server in use and the others to switch to, signing out.
private struct MacGeneralSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings

    @State private var confirmsSignOut = false
    @State private var showsServers = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                LabeledContent("Signed In As", value: app.accountName ?? "—")
                if let library = app.library {
                    LabeledContent("Server", value: library.server.name)
                    LabeledContent("Library", value: library.server.libraryName)
                    if let kind = library.connectionKind {
                        LabeledContent("Connection") { Text(kind) }
                    }
                }
                LabeledContent("Server Type") {
                    HStack(spacing: 6) {
                        ServerKindIcon(kind: app.activeKind, size: 18)
                        Text(app.activeKind.title)
                        Button("Change…") { showsServers = true }
                            .padding(.leading, 6)
                    }
                }
            } header: {
                Text("Account")
            }

            Section {
                Toggle("Show Player in Menu Bar", isOn: $settings.showsMenuBarPlayer)
            } footer: {
                Text("The song playing and its controls, a click away from any app.")
            }

            Section {
                Button("Sign Out…", role: .destructive) { confirmsSignOut = true }
            } footer: {
                Text("Orfea \(SettingsView.version). Not affiliated with Plex Inc., Jellyfin or Navidrome.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsServers) {
            NavigationStack {
                ServerSwitcherView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsServers = false }
                        }
                    }
            }
            .frame(width: 460, height: 420)
        }
        .confirmationDialog("Sign Out", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { app.signOut() }
        } message: {
            Text("Orfea forgets your servers on this Mac. Downloaded music stays until you remove it.")
        }
    }
}

/// The accent colour at hand; everything else in the Personalization window.
private struct MacAppearanceSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section {
                LabeledContent("Accent Color") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(settings.look.accent.color ?? Color.accentColor)
                            .frame(width: 12, height: 12)
                        Text(settings.look.accent.title)
                    }
                }
                LabeledContent("Player Theme") {
                    Text(LookTheme.allCases.first { $0.player == settings.look.player }?.title ?? "Custom")
                }
                LabeledContent("Home") {
                    Text("\(settings.look.homeComponents.filter { !$0.isHidden }.count) sections")
                }
            } footer: {
                Text("Themes, the player's background, cover, seek bar and visualizer, lyrics, colours, Home, the library's lists and the sidebar.")
            }
            Section {
                Button("Personalize…") { openWindow(id: MacPersonalization.windowID) }
            }
        }
        .formStyle(.grouped)
    }
}

/// Streaming quality, volume normalization, crossfade, the equalizer.
private struct MacPlaybackSettings: View {
    @Environment(AppSettings.self) private var settings
    @State private var showsEqualizer = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker("Streaming", selection: $settings.wifiQuality) {
                    QualityOptions()
                }
                // A pop-up in a grouped form gets no name of its own.
                .accessibilityLabel(Text("Streaming"))
                Picker("On a Metered Network", selection: $settings.cellularQuality) {
                    QualityOptions()
                }
                // A pop-up in a grouped form gets no name of its own.
                .accessibilityLabel(Text("On a Metered Network"))
            } header: {
                Text("Quality")
            } footer: {
                Text("Original plays your files untouched, lossless when they are. Lower qualities are converted by your server. A metered network is a Personal Hotspot or one marked Low Data Mode.")
            }

            Section {
                Toggle("Adapt to Audio Output", isOn: $settings.adaptsToOutput)
            } footer: {
                Text("Has your server send lossless audio at the highest rate the output can use: over Bluetooth, a 24-bit/192 kHz file comes at 48 kHz, with less data and nothing lost on the way there. Works with Original quality. Downloads play as they are, and a song already playing goes on as it is.")
            }

            Section {
                Toggle("Normalize Volume", isOn: $settings.normalizesVolume)
                Picker("Crossfade", selection: $settings.crossfade) {
                    Text("Off").tag(0.0)
                    ForEach([2.0, 4, 6, 8, 10, 12], id: \.self) { seconds in
                        Text("\(Int(seconds)) s").tag(seconds)
                    }
                }
                // A pop-up in a grouped form gets no name of its own.
                .accessibilityLabel(Text("Crossfade"))
            } header: {
                Text("Playback")
            } footer: {
                Text("Normalize Volume brings every song to the same loudness, using your server's analysis; songs of the same album keep their balance. Crossfade blends songs into each other, but never two songs of the same album. Where the server has no analysis, Orfea measures the songs itself over Wi-Fi: the first time, they may play as they are.")
            }

            Section {
                Toggle("Equalizer", isOn: $settings.equalizer.isOn)
                LabeledContent("Profile") {
                    HStack(spacing: 8) {
                        EqualizerProfilePicker()
                            .labelsHidden()
                            .fixedSize()
                            .accessibilityLabel(Text("Profile"))
                        Button("Adjust…") { showsEqualizer = true }
                            .popover(isPresented: $showsEqualizer, arrowEdge: .bottom) { EqualizerPopover() }
                    }
                }
                Toggle("Button in the Player Bar", isOn: $settings.showsEqualizerInBar)
                Toggle("Button in the Full-Screen Player", isOn: $settings.showsEqualizerInPlayer)
            } header: {
                Text("Equalizer")
            } footer: {
                Text("Off, your music plays exactly as it is in the file. Every profile can be adjusted while you listen, or saved as a new one.")
            }
        }
        .formStyle(.grouped)
    }
}

/// Quality of new downloads, the space they take, removing them.
private struct MacDownloadSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(DownloadManager.self) private var downloads

    @State private var confirmsRemoveAll = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker("Quality", selection: $settings.downloadQuality) {
                    QualityOptions()
                }
                // A pop-up in a grouped form gets no name of its own.
                .accessibilityLabel(Text("Quality"))
                LabeledContent("Storage Used") {
                    if downloads.totalBytes > 0 {
                        Text(downloads.totalBytes, format: .byteCount(style: .file))
                    } else {
                        Text("None")
                    }
                }
                LabeledContent("Songs", value: downloads.completed.count, format: .number)
            } header: {
                Text("Downloads")
            } footer: {
                Text("A lossless album can take more than 1 GB. Changing the quality applies to new downloads.")
            }

            Section {
                Button("Remove All Downloads…", role: .destructive) { confirmsRemoveAll = true }
                    .disabled(downloads.completed.isEmpty && downloads.pending.isEmpty)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove All Downloads", isPresented: $confirmsRemoveAll, titleVisibility: .visible) {
            Button("Remove All Downloads", role: .destructive) { downloads.removeAll() }
        } message: {
            Text("Downloaded music will only play when you're connected to your server.")
        }
    }
}

private struct QualityOptions: View {
    var body: some View {
        ForEach(PlaybackQuality.allCases) { quality in
            Text(quality.title).tag(quality)
        }
    }
}
#endif
