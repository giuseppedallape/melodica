import SwiftUI
import PlexKit

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(DownloadManager.self) private var downloads
    @Environment(WatchLink.self) private var watchLink
    @Environment(\.dismiss) private var dismiss

    @State private var confirmsRemoveAll = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Account") {
                LabeledContent("Signed In As", value: app.accountName ?? "—")
            }

            if let library = app.library {
                Section("Server") {
                    LabeledContent("Name", value: library.server.name)
                    LabeledContent("Library", value: library.server.libraryName)
                    if let kind = library.connectionKind {
                        LabeledContent("Connection") { Text(kind) }
                    }
                    NavigationLink {
                        ServerSwitcherView()
                    } label: {
                        LabeledContent("Change Server") {
                            HStack(spacing: 6) {
                                ServerKindIcon(kind: app.activeKind, size: 20)
                                Text(app.activeKind.title)
                            }
                        }
                    }
                }
            }

            #if os(iOS)
            Section {
                NavigationLink {
                    PersonalizationView()
                } label: {
                    Label("Personalization", systemImage: "paintpalette")
                }
            } footer: {
                Text("Themes, the player's background, cover, seek bar and visualizer, lyrics, colours, Home, the library's lists and the tab bar.")
            }

            if UIDevice.current.userInterfaceIdiom == .phone {
                Section {
                    Toggle(isOn: $settings.playerRotates) {
                        Label("Landscape Player", systemImage: "rectangle.landscape.rotate")
                    }
                } footer: {
                    Text("The full-screen player turns when you hold your iPhone sideways. The rest of the app stays upright.")
                }
            }
            #endif

            Section {
                Picker(selection: $settings.wifiQuality) {
                    qualityOptions
                } label: {
                    Label("Wi-Fi", systemImage: "wifi")
                }
                Picker(selection: $settings.cellularQuality) {
                    qualityOptions
                } label: {
                    Label("Cellular", systemImage: "antenna.radiowaves.left.and.right")
                }
            } header: {
                Text("Streaming Quality")
            } footer: {
                Text("Original plays your files untouched, lossless when they are. Lower qualities are converted by your server and use less data.")
            }

            Section {
                Toggle(isOn: $settings.adaptsToOutput) {
                    Label("Adapt to Audio Output", systemImage: "arrow.triangle.branch")
                }
            } footer: {
                Text("Has your server send lossless audio at the highest rate the output can use: over Bluetooth, a 24-bit/192 kHz file comes at 48 kHz, with less data and nothing lost on the way there. Works with Original quality. Downloads play as they are, and a song already playing goes on as it is.")
            }

            Section {
                Toggle(isOn: $settings.normalizesVolume) {
                    Label("Normalize Volume", systemImage: "speaker.wave.2")
                }
                Picker(selection: $settings.crossfade) {
                    Text("Off").tag(0.0)
                    ForEach([2.0, 4, 6, 8, 10, 12], id: \.self) { seconds in
                        Text("\(Int(seconds)) s").tag(seconds)
                    }
                } label: {
                    Label("Crossfade", systemImage: "arrow.left.arrow.right")
                }
                NavigationLink {
                    EqualizerSettings()
                } label: {
                    LabeledContent {
                        if settings.equalizer.isOn {
                            settings.equalizer.title(of: settings.equalizer.profile)
                        } else {
                            Text("Off")
                        }
                    } label: {
                        Label("Equalizer", systemImage: "slider.vertical.3")
                    }
                }
                NavigationLink {
                    DevicesSettings()
                } label: {
                    LabeledContent {
                        if let device = settings.outputDevices.current { Text(verbatim: device.name) }
                    } label: {
                        Label("Devices", systemImage: "headphones")
                    }
                }
            } header: {
                Text("Playback")
            } footer: {
                Text("Normalize Volume brings every song to the same loudness, using your server's analysis; songs of the same album keep their balance. Crossfade blends songs into each other, but never two songs of the same album. Where the server has no analysis, Orfea measures the songs itself over Wi-Fi: the first time, they may play as they are.")
            }

            #if os(iOS)
            SiriSettingsSection()
            #endif

            Section {
                Picker(selection: $settings.downloadQuality) {
                    qualityOptions
                } label: {
                    Label("Quality", systemImage: "arrow.down.circle")
                }
                Toggle(isOn: $settings.downloadOverCellular) {
                    Label("Download over Cellular", systemImage: "antenna.radiowaves.left.and.right")
                }
                LabeledContent {
                    Text(downloads.totalBytes, format: .byteCount(style: .file))
                } label: {
                    Label("Storage Used", systemImage: "internaldrive")
                }
                if !downloads.completed.isEmpty || !downloads.pending.isEmpty {
                    Button("Remove All Downloads", role: .destructive) {
                        confirmsRemoveAll = true
                    }
                }
            } header: {
                Text("Downloads")
            } footer: {
                Text("A lossless album can take more than 1 GB. Changing the quality applies to new downloads.")
            }

            if watchLink.isAvailable {
                Section {
                    LabeledContent("Songs on Watch", value: "\(watchLink.downloaded.count)")
                    if !watchLink.pending.isEmpty {
                        LabeledContent("Downloading", value: "\(watchLink.pending.count)")
                    }
                    LabeledContent("Storage on Watch") {
                        Text(watchLink.bytes, format: .byteCount(style: .file))
                    }
                } header: {
                    Text("Apple Watch")
                } footer: {
                    Text("Download quality is set in Orfea on the Watch (320 kbps by default).")
                }
            }

            Section {
                Button("Sign Out", role: .destructive) {
                    dismiss()
                    app.signOut()
                }
            }

            Section {
                LabeledContent("Version", value: Self.version)
            } footer: {
                Text("Orfea is not affiliated with Plex Inc., Jellyfin or Navidrome.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")

        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .close) { dismiss() }
            }
        }
        #endif
        .confirmationDialog("Remove All Downloads", isPresented: $confirmsRemoveAll, titleVisibility: .visible) {
            Button("Remove All Downloads", role: .destructive) { downloads.removeAll() }
        } message: {
            Text("Downloaded music will only play when you're connected to your server.")
        }
    }

    private var qualityOptions: some View {
        ForEach(PlaybackQuality.allCases) { quality in
            Text(quality.title).tag(quality)
        }
    }

    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }
}

#if os(iOS)
import Intents

/// What Siri plays when asked: the album or the song, the studio recording, an artist's hits.
private struct SiriSettingsSection: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var status = INPreferences.siriAuthorizationStatus()

    var body: some View {
        @Bindable var settings = settings
        Section {
            switch status {
            case .notDetermined:
                Button {
                    INPreferences.requestSiriAuthorization { granted in
                        Task { @MainActor in
                            status = granted
                            if granted == .authorized, let library = app.library {
                                await SiriMedia.shared.teachNames(from: library)
                            }
                        }
                    }
                } label: {
                    Label("Use with Siri", systemImage: "waveform")
                }
            case .denied, .restricted:
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Allow Siri in Settings", systemImage: "waveform")
                }
            default:
                EmptyView()
            }
            Picker(selection: $settings.siriPreference) {
                Text("Album").tag(PlayPreference.album)
                Text("Song").tag(PlayPreference.song)
                Text("Ask Me").tag(PlayPreference.ask)
            } label: {
                Label("Album or Song", systemImage: "square.stack")
            }
            Picker(selection: $settings.siriArtistPlay) {
                Text("Top Songs").tag(SiriArtistPlay.popular)
                Text("Shuffle All").tag(SiriArtistPlay.shuffle)
            } label: {
                Label("Artists", systemImage: "music.microphone")
            }
            Toggle(isOn: $settings.siriAvoidsAlternateVersions) {
                Label("Studio Versions First", systemImage: "music.note")
            }
        } header: {
            Text("Siri")
        } footer: {
            Text("Say “Play Off the Wall by Michael Jackson on Orfea”. Album or Song picks what plays when a name is both; say “the song” or “the album” to choose each time. Studio Versions First keeps live, demo and remix versions for when you ask for them, and the original album before a greatest hits.")
        }
        .onAppear { status = INPreferences.siriAuthorizationStatus() }
    }
}
#endif
