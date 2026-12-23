import PlexKit
import SwiftUI

/// The equalizer, live: its switch, the profiles, the ten bands. The same everywhere it
/// opens: from the player, the player bar, the settings.
struct EqualizerPanel: View {
    @Environment(AppSettings.self) private var settings
    @State private var naming: Naming?
    @State private var name = ""
    @State private var deleting: Equalizer.OwnProfile?

    private enum Naming { case new, rename(UUID) }

    var body: some View {
        @Bindable var settings = settings
        let equalizer = settings.equalizer
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Equalizer")
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                    // Whose sound this is.
                    if let device = settings.outputDevices.current, settings.outputDevices.mode != .same {
                        HStack(spacing: 5) {
                            Image(systemName: device.symbol)
                                .accessibilityHidden(true)
                            Text(verbatim: device.name)
                                .lineLimit(1)
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("Equalizer", isOn: $settings.equalizer.isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            #if os(macOS)
            EqualizerProfilePicker()
                .labelsHidden()
                .frame(maxWidth: .infinity)
            #else
            EqualizerProfileStrip()
            #endif

            EqualizerEditor(curve: $settings.equalizer.curve, isOn: equalizer.isOn)

            footer(equalizer)
        }
        .animation(.smooth(duration: 0.3), value: equalizer.isOn)
        .alert(namingTitle, isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }, presenting: naming) { naming in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                switch naming {
                case .new: settings.equalizer.save(as: name)
                case .rename(let id): settings.equalizer.rename(id, to: name)
                }
            }
        }
        .alert("Delete Profile", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { profile in
            Button("Delete", role: .destructive) { delete(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text(verbatim: profile.name)
        }
    }

    private func delete(_ profile: Equalizer.OwnProfile) {
        withAnimation(.smooth(duration: 0.35)) { settings.equalizer.delete(profile.id) }
    }

    private var namingTitle: LocalizedStringKey {
        if case .rename = naming { "Rename Profile" } else { "New Profile" }
    }

    /// The profile in use, and what can be done with it.
    private func footer(_ equalizer: Equalizer) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                equalizer.title(of: equalizer.profile)
                    .font(.subheadline.weight(.semibold))
                Group {
                    if equalizer.isEdited(equalizer.profile) {
                        Text("Edited")
                    } else if equalizer.ownProfile != nil {
                        Text("Your profile")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if equalizer.isEdited(equalizer.profile) {
                button("Reset", systemImage: "arrow.counterclockwise") {
                    withAnimation(.smooth(duration: 0.35)) { settings.equalizer.reset() }
                }
            }
            if let own = equalizer.ownProfile {
                button("Rename…", systemImage: "pencil") {
                    name = own.name
                    naming = .rename(own.id)
                }
                button("Delete", systemImage: "trash") {
                    deleting = own
                }
            }
            button("New Profile…", systemImage: "plus") {
                name = ""
                naming = .new
            }
        }
        .frame(minHeight: Self.buttonSide)
    }

    #if os(macOS)
    private static let buttonSide: CGFloat = 26
    #else
    private static let buttonSide: CGFloat = 38
    #endif

    private func button(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: Self.buttonSide * 0.42, weight: .semibold))
                .frame(width: Self.buttonSide, height: Self.buttonSide)
                .background(.fill.tertiary, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}

/// The profiles side by side, each with its curve. Opens on the one in use.
struct EqualizerProfileStrip: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let equalizer = settings.equalizer
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(equalizer.allProfiles, id: \.self) { profile in
                        tile(profile, in: equalizer)
                    }
                }
                .padding(.vertical, 1)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onAppear { scroll.scrollTo(equalizer.profile, anchor: .center) }
            .onChange(of: equalizer.profile) { _, profile in
                withAnimation(.smooth) { scroll.scrollTo(profile, anchor: .center) }
            }
        }
        .sensoryFeedback(.selection, trigger: equalizer.profile)
    }

    private func tile(_ profile: Equalizer.Profile, in equalizer: Equalizer) -> some View {
        let isChosen = profile == equalizer.profile
        let isLit = isChosen && equalizer.isOn
        let curve = equalizer.curve(of: profile)
        return Button {
            withAnimation(.smooth(duration: 0.35)) { settings.equalizer.choose(profile) }
        } label: {
            VStack(spacing: 5) {
                // Taller than in the editor, unless it needs all the room: just its shape.
                EqualizerLine(curve: curve, top: max(7, curve.gains.map(abs).max() ?? 0) + 0.5, overhang: 0)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 58, height: 26)
                    .opacity(isChosen ? 1 : 0.7)
                equalizer.title(of: profile)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .frame(minWidth: 72, maxWidth: 130)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .foregroundStyle(isLit ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isLit ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary))
            }
            .overlay {
                // Chosen but off: still there to see.
                if isChosen && !isLit {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.secondary, lineWidth: 1.5)
                }
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .id(profile)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The profiles as a menu, in groups: the Mac's panel, its Controls menu, its settings.
struct EqualizerProfilePicker: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        EqualizerProfileMenu(settings: settings)
    }
}

/// The same without the environment, which the menu bar doesn't have.
struct EqualizerProfileMenu: View {
    let settings: AppSettings

    var body: some View {
        let equalizer = settings.equalizer
        Picker("Profile", selection: Binding {
            equalizer.profile
        } set: { profile in
            withAnimation(.smooth(duration: 0.35)) { settings.equalizer.choose(profile) }
        }) {
            EqualizerProfileOptions(equalizer: equalizer) { $0 }
        }
    }
}

/// Every profile, in groups, for a picker of profiles or of something with a profile.
struct EqualizerProfileOptions<Tag: Hashable>: View {
    let equalizer: Equalizer
    let tag: (Equalizer.Profile) -> Tag

    var body: some View {
        if !equalizer.own.isEmpty {
            Section("Your Profiles") {
                ForEach(equalizer.own) { Text(verbatim: $0.name).tag(tag(.own($0.id))) }
            }
        }
        Section("Sound") { presets(EqualizerPreset.sound) }
        Section("Music") { presets(EqualizerPreset.music) }
        Section("Moment") { presets(EqualizerPreset.moment) }
    }

    private func presets(_ list: [EqualizerPreset]) -> some View {
        ForEach(list) { Text($0.title).tag(tag(.preset($0))) }
    }
}
