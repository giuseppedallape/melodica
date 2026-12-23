import SwiftUI

/// Settings ▸ Equalizer: the panel itself, and where its button shows. (The Mac has the
/// same in its Playback settings.)
struct EqualizerSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                EqualizerPanel()
                    .padding(.vertical, 6)
            } footer: {
                Text("Off, your music plays exactly as it is in the file. Every profile can be adjusted while you listen, or saved as a new one.")
            }

            Section {
                Toggle(isOn: $settings.showsEqualizerInPlayer) {
                    Label("Button in the Full-Screen Player", systemImage: "play.rectangle")
                }
                #if os(iOS)
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Toggle(isOn: $settings.showsEqualizerInBar) {
                        Label("Button in the Player Bar", systemImage: "dock.rectangle")
                    }
                }
                #endif
            } header: {
                Text("Quick Button")
            } footer: {
                Text("Opens the equalizer over the player, to adjust the sound of the song you're hearing.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Equalizer")
        .toolbarTitleDisplayMode(.inline)
    }
}
