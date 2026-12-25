import PlexKit
import SwiftUI

/// Settings ▸ Devices: what the music has been played on, each with its equalizer
/// profile, and what happens when it goes from one to another.
struct DevicesSettings: View {
    @Environment(AppSettings.self) private var settings
    #if os(macOS)
    @State private var opened: OutputDevice.ID?
    #endif

    var body: some View {
        let devices = settings.outputDevices
        Form {
            Section {
                ForEach(devices.all) { device in
                    #if os(macOS)
                    // A settings window has no pages to go to: the device opens over it.
                    DeviceRow(device: device) {
                        Button("Edit…") { opened = device.id }
                            .accessibilityLabel(Text("Edit \(device.name)"))
                    }
                    #else
                    NavigationLink {
                        DeviceDetail(id: device.id)
                    } label: {
                        DeviceRow(device: device) { EmptyView() }
                    }
                    .swipeActions {
                        if device.id != devices.current?.id {
                            Button("Forget", systemImage: "trash", role: .destructive) {
                                settings.outputDevices.forget(device.id)
                            }
                        }
                    }
                    #endif
                }
            } header: {
                #if os(macOS)
                Text("Devices")
                #endif
            } footer: {
                #if os(iOS)
                Text("Orfea remembers whatever your music plays on, each time it's connected. Headphones plugged into the jack don't say which they are, so they're one device.")
                #else
                Text("Orfea remembers whatever your music plays on, each time it's connected.")
                #endif
            }

            #if os(iOS)
            Section {
                changeMode.pickerStyle(.inline).labelsHidden()
            } header: {
                Text("When the Device Changes")
            } footer: {
                Text(devices.mode.explanation)
            }
            Section {
                defaultSound
            } header: {
                Text("Equalizer")
            } footer: {
                Text(Self.defaultExplanation)
            }
            #else
            Section {
                changeMode.namedForVoiceOver("When the Device Changes")
                defaultSound
            } header: {
                Text("Equalizer")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(devices.mode.explanation)
                    if devices.mode != .same { Text(Self.defaultExplanation) }
                }
            }
            #endif
        }
        .formStyle(.grouped)
        .animation(.smooth, value: devices.all.map(\.id))
        #if os(macOS)
        .sheet(isPresented: Binding { opened != nil } set: { if !$0 { opened = nil } }) {
            NavigationStack {
                Group {
                    if let opened { DeviceDetail(id: opened) }
                }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { opened = nil }
                        }
                    }
            }
            .frame(width: 480, height: 470)
        }
        #else
        .navigationTitle("Devices")
        .toolbarTitleDisplayMode(.inline)
        #endif
    }
}

extension DevicesSettings {
    private var changeMode: some View {
        @Bindable var settings = settings
        return Picker("When the Device Changes", selection: $settings.outputDevices.mode) {
            ForEach(OutputDevices.ChangeMode.allCases) { Text($0.title).tag($0) }
        }
    }

    private var defaultSound: some View {
        SoundPicker(title: "Default Profile", sound: Binding {
            settings.outputDevices.defaultSound
        } set: {
            settings.outputDevices.defaultSound = $0 ?? .off
        })
        .disabled(settings.outputDevices.mode == .same)
    }

    private static let defaultExplanation: LocalizedStringKey = "The default profile is for new devices, and for those without one of their own."
}

private extension View {
    /// On the Mac a pop-up in a grouped form gets no name of its own.
    func namedForVoiceOver(_ title: LocalizedStringKey) -> some View {
        #if os(macOS)
        accessibilityLabel(Text(title))
        #else
        self
        #endif
    }
}

/// The device's symbol on a disc, in the accent colour for the one playing.
struct DeviceIcon: View {
    let device: OutputDevice
    var size: CGFloat = 34
    var isCurrent = false

    var body: some View {
        Image(systemName: device.symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(isCurrent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .circle)
            .accessibilityHidden(true)
    }
}

private struct DeviceRow<Accessory: View>: View {
    @Environment(AppSettings.self) private var settings
    let device: OutputDevice
    @ViewBuilder let accessory: Accessory

    var body: some View {
        let devices = settings.outputDevices
        let isCurrent = device.id == devices.current?.id
        HStack(spacing: 12) {
            DeviceIcon(device: device, isCurrent: isCurrent)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: device.name)
                    .lineLimit(2)
                Group {
                    if isCurrent {
                        Text("In Use")
                    } else {
                        Text(device.lastUsed, format: .relative(presentation: .named))
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if devices.mode != .same {
                settings.equalizer.title(of: devices.sound(of: device))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            accessory
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Off or a profile; for a device, the default one too (`nil`).
private struct SoundPicker: View {
    @Environment(AppSettings.self) private var settings
    let title: LocalizedStringKey
    var offersDefault = false
    @Binding var sound: Equalizer.Sound?

    var body: some View {
        let equalizer = settings.equalizer
        Picker(title, selection: Binding {
            // Off is off, whatever profile it would come back with.
            sound.map { $0.isOn ? $0 : .off }
        } set: { new in
            if new == .off, let sound {
                self.sound = Equalizer.Sound(isOn: false, profile: sound.profile)
            } else {
                sound = new
            }
        }) {
            if offersDefault {
                Text("Default (\(equalizer.name(of: settings.outputDevices.defaultSound)))").tag(Equalizer.Sound?.none)
            }
            Text("Off").tag(Equalizer.Sound?.some(.off))
            EqualizerProfileOptions(equalizer: equalizer) { Equalizer.Sound?.some(.init(isOn: true, profile: $0)) }
        }
        .namedForVoiceOver(title)
    }
}

/// One device: its name and symbol, its sound, the other ways it connects.
struct DeviceDetail: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var widthClass
    let id: OutputDevice.ID

    @State private var choosesSymbol = false
    @State private var showsEqualizer = false
    @State private var confirmsForget = false

    var body: some View {
        if let device = settings.outputDevices[id] {
            form(device)
        }
    }

    private func form(_ device: OutputDevice) -> some View {
        let devices = settings.outputDevices
        let isCurrent = device.id == devices.current?.id
        return Form {
            Section {
                VStack(spacing: 14) {
                    Button { choosesSymbol = true } label: {
                        DeviceIcon(device: device, size: 84, isCurrent: isCurrent)
                            .focusShape(.circle)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 12, weight: .bold))
                                    .frame(width: 26, height: 26)
                                    .background(.regularMaterial, in: .circle)
                                    .accessibilityHidden(true)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Icon"))
                    #if os(macOS)
                    .popover(isPresented: $choosesSymbol, arrowEdge: .bottom) {
                        DeviceSymbolPicker(id: id).frame(width: 380, height: 420)
                    }
                    #endif
                    TextField("Name", text: Binding {
                        device.customName ?? device.systemName
                    } set: { name in
                        let isOwn = !name.trimmingCharacters(in: .whitespaces).isEmpty && name != device.systemName
                        settings.outputDevices.update(id) { $0.customName = isOwn ? name : nil }
                    }, prompt: Text(verbatim: device.systemName))
                    .labelsHidden()
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .submitLabel(.done)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: 340)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                SoundPicker(title: "Profile", offersDefault: true, sound: Binding {
                    device.sound
                } set: { sound in
                    withAnimation(.smooth(duration: 0.35)) { settings.outputDevices.update(id) { $0.sound = sound } }
                })
                if isCurrent {
                    Button("Adjust…") { showsEqualizer = true }
                        .popover(isPresented: $showsEqualizer) {
                            EqualizerPopover(isSheet: widthClass == .compact)
                        }
                }
            } header: {
                Text("Equalizer")
            } footer: {
                if devices.mode == .same { Text(devices.mode.explanation) }
            }
            .disabled(devices.mode == .same)

            connections(device)

            Section {
                Button("Forget This Device…", role: .destructive) { confirmsForget = true }
                    .disabled(isCurrent)
                    .confirmationDialog("Forget This Device", isPresented: $confirmsForget, titleVisibility: .visible) {
                        Button("Forget", role: .destructive) {
                            dismiss()
                            settings.outputDevices.forget(id)
                        }
                    } message: {
                        Text("Its icon and equalizer profile go with it. Connected again, it's a new device.")
                    }
            } footer: {
                if isCurrent { Text("It's in use: it can be forgotten once your music plays on something else.") }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text(verbatim: device.name))
        .toolbarTitleDisplayMode(.inline)
        #if os(iOS)
        .sheet(isPresented: $choosesSymbol) {
            NavigationStack {
                DeviceSymbolPicker(id: id)
                    .navigationTitle("Icon")
                    .toolbarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", systemImage: "checkmark") { choosesSymbol = false }
                        }
                    }
            }
            .softTopEdge()
            .presentationDetents([.medium, .large])
        }
        #endif
    }

    /// How it's connected; the same headphones over Bluetooth and on the cable look like
    /// two devices to the system, and here become one.
    @ViewBuilder
    private func connections(_ device: OutputDevice) -> some View {
        // Its own speaker is never another device's cable.
        let others = device.kind == .builtIn ? [] : settings.outputDevices.all.filter { $0.id != id && $0.kind != .builtIn }
        Section {
            ForEach(device.connections, id: \.key) { connection in
                LabeledContent {
                    if device.connections.count > 1 {
                        Button("Separate") {
                            withAnimation(.smooth) { settings.outputDevices.separate(connection.key, from: id) }
                        }
                        .buttonStyle(.borderless)
                    }
                } label: {
                    Label {
                        Text(connection.kind.title)
                        Text(verbatim: connection.name)
                    } icon: {
                        Image(systemName: OutputDevice.symbol(of: connection))
                    }
                }
            }
            if !others.isEmpty {
                Menu {
                    ForEach(device.likelyTwins(in: others)) { other in
                        Button {
                            withAnimation(.smooth) { settings.outputDevices.combine(other.id, into: id) }
                        } label: {
                            Text(verbatim: other.name)
                            Text(other.kind.title)
                            Image(systemName: other.symbol)
                        }
                    }
                } label: {
                    Label("Combine with Another Device", systemImage: "arrow.triangle.merge")
                }
            }
        } header: {
            Text("Connections")
        } footer: {
            if !others.isEmpty {
                Text("The same headphones over Bluetooth and on the cable count as two devices. Combined, they share name, icon and equalizer profile.")
            }
        }
    }
}

/// The symbols for a device, by subject; first the one Orfea would pick.
struct DeviceSymbolPicker: View {
    @Environment(AppSettings.self) private var settings
    let id: OutputDevice.ID

    #if os(macOS)
    private static let side: CGFloat = 44
    #else
    private static let side: CGFloat = 56
    #endif

    var body: some View {
        if let device = settings.outputDevices[id] {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.side), spacing: 10)], alignment: .leading, spacing: 10) {
                    Section {
                        tile(device.suggestedSymbol, value: nil, device)
                    } header: {
                        header("Automatic")
                    }
                    ForEach(DeviceSymbols.groups) { group in
                        Section {
                            ForEach(group.symbols, id: \.self) { tile($0, value: $0, device) }
                        } header: {
                            header(group.title)
                        }
                    }
                }
                .padding()
            }
            .sensoryFeedback(.selection, trigger: device.customSymbol)
        }
    }

    private func header(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func tile(_ symbol: String, value: String?, _ device: OutputDevice) -> some View {
        let isChosen = device.customSymbol == value
        return Button {
            withAnimation(.smooth(duration: 0.25)) { settings.outputDevices.update(id) { $0.customSymbol = value } }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: Self.side * 0.45))
                .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity)
                .frame(height: Self.side)
                .background(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: 14, style: .continuous))
                .contentShape(.rect)
                .focusShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private extension View {
    /// The Mac's keyboard focus follows the button's shape, not its rectangle.
    func focusShape(_ shape: some Shape) -> some View {
        #if os(macOS)
        contentShape(.focusEffect, shape)
        #else
        self
        #endif
    }
}
