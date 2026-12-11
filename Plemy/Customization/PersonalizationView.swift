import SwiftUI
import PlexKit

/// Settings ▸ Personalization: an index of what can be changed, as Settings does, each
/// on its own page. The player (themes and every piece of it, then the lyrics), then
/// the app around it (accent colour, Home's shelves, the tab bar).
struct PersonalizationView: View {
    @Environment(AppSettings.self) private var settings

    @State private var confirmsReset = false

    var body: some View {
        @Bindable var settings = settings
        let look = settings.look
        Form {
            Section {
                NavigationLink {
                    PlayerLookSettings()
                } label: {
                    SettingsRow("Themes and Style", systemImage: "play.rectangle.fill", color: .pink) {
                        Text(LookTheme.allCases.first { $0.player == look.player }?.title ?? "Custom")
                    }
                }
                NavigationLink {
                    LyricsSettings()
                } label: {
                    SettingsRow("Lyrics", systemImage: "quote.bubble.fill", color: .purple) {
                        Text(look.lyricsSize.title)
                    }
                }
            } header: {
                Text("Player")
            } footer: {
                Text("The full-screen player: background, cover, seek bar, visualizer, controls and type, and the lyrics' size.")
            }

            Section {
                NavigationLink {
                    AccentSettings()
                } label: {
                    SettingsRow("Accent Color", systemImage: "paintpalette.fill", color: .orange) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(look.accent.color ?? Color.accentColor)
                                .frame(width: 12, height: 12)
                            Text(look.accent.title)
                        }
                    }
                }
                NavigationLink {
                    HomeSectionsEditor(layout: $settings.look.home)
                } label: {
                    SettingsRow("Home Sections", systemImage: "rectangle.grid.1x2.fill", color: .red) {
                        Text("\(look.home.visible.count) of \(HomeSection.allCases.count)")
                    }
                }
                #if os(iOS)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    NavigationLink {
                        TabBarSettings()
                    } label: {
                        SettingsRow("Tab Bar", systemImage: "dock.rectangle", color: .blue) {
                            Text("\(look.tabBar.shown.count) + Search")
                        }
                    }
                }
                #endif
            } header: {
                Text("App")
            }

            Section {
                Button("Reset to Default", role: .destructive) {
                    confirmsReset = true
                }
                .disabled(look == Look())
            } footer: {
                Text("Everything here goes back to how Plemy comes.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Personalization")
        .confirmationDialog("Reset to Default", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset to Default", role: .destructive) {
                withAnimation(.smooth) { settings.look = Look() }
            }
        } message: {
            Text("The player, lyrics, accent colour, Home and the tab bar go back to how Plemy comes.")
        }
    }
}

/// A row as in Settings: a white symbol on a coloured tile, the name, the current value.
private struct SettingsRow<Value: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    @ViewBuilder let value: Value

    init(_ title: LocalizedStringKey, systemImage: String, color: Color, @ViewBuilder value: () -> Value) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
        self.value = value()
    }

    var body: some View {
        LabeledContent {
            value
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(color.gradient, in: .rect(cornerRadius: 8, style: .continuous))
            }
        }
    }
}

// MARK: Player

/// Themes and every piece of the player, under the real player, live and shrunk: it
/// stays put above the options so every change shows while choosing.
private struct PlayerLookSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerModel.self) private var player

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            LivePreview()
                .padding(.top, 8)
                .padding(.bottom, 14)
                .overlay(alignment: .bottom) {
                    if player.current == nil {
                        Text("Play a song to see your player here, live.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(8)
                            .glassEffect()
                            .padding(.bottom, 24)
                    }
                }
            Divider()
            Form {
                Section("Themes") {
                    ThemePicker(look: $settings.look)
                        .listRowInsets(EdgeInsets())
                }

                Section("Look") {
                    OptionRow(title: "Background", selection: $settings.look.background)
                    OptionRow(title: "Cover", selection: $settings.look.artwork)
                    OptionRow(title: "Typeface", selection: $settings.look.typeface)
                    OptionRow(title: "Titles", selection: $settings.look.titleAlignment)
                }

                Section {
                    OptionRow(title: "Seek Bar", selection: $settings.look.seekBar)
                    OptionRow(title: "Controls", selection: $settings.look.controls)
                } header: {
                    Text("Playback")
                } footer: {
                    Text("The waveform is drawn from your Plex server's loudness analysis; songs it hasn't analysed yet show the bar.")
                }

                Section {
                    OptionRow(title: "Visualizer", selection: $settings.look.visualizer)
                } header: {
                    Text("Visualizer")
                } footer: {
                    Text("Visualizers listen to what Plemy plays, after the volume, and only while the player is on screen.")
                }
            }
            .formStyle(.grouped)
        }
        #if os(iOS)
        .background(Color(.systemGroupedBackground))
        #endif
        .navigationTitle("Themes and Style")
        .toolbarTitleDisplayMode(.inline)
        .animation(.smooth, value: settings.look)
    }
}

// MARK: Lyrics

/// The lyrics' size, with a few lines at that size over the cover's colour.
private struct LyricsSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerModel.self) private var player

    var body: some View {
        @Bindable var settings = settings
        let scale = settings.look.lyricsSize.scale
        let palette = PaletteCache.shared.immediate(player.current?.artworkPath)
        Form {
            Section {
                VStack(alignment: .leading, spacing: 14 * scale) {
                    Text("And the night goes on")
                        .foregroundStyle(.white.opacity(0.4))
                    Text("We keep on singing")
                        .foregroundStyle(.white)
                    Text("Until the morning comes")
                        .foregroundStyle(.white.opacity(0.4))
                }
                .font(.system(size: 30 * scale, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .frame(height: 200)
                .background((palette?.backgroundColor ?? Color(white: 0.2)).gradient)
                .clipShape(.rect(cornerRadius: 20, style: .continuous))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
            }

            Section {
                OptionRow(title: "Text Size", selection: $settings.look.lyricsSize)
            } footer: {
                Text("For synced lyrics and plain ones alike.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Lyrics")
        .animation(.smooth, value: settings.look.lyricsSize)
    }
}

// MARK: Accent colour

/// The app's colour: buttons, links, the selected tab, the progress in lists.
private struct AccentSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let tint = settings.look.accent.color ?? Color.accentColor
        Form {
            Section {
                HStack(spacing: 18) {
                    Image(systemName: "play.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(tint, in: .circle)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(tint).frame(width: 120, height: 6)
                        HStack(spacing: 14) {
                            Image(systemName: "star.fill")
                            Image(systemName: "arrow.down.circle.fill")
                            Image(systemName: "shuffle")
                        }
                        .font(.title3)
                        .foregroundStyle(tint)
                    }
                    Spacer()
                }
                .padding(.vertical, 8)
                .accessibilityHidden(true)
            }

            Section {
                AccentPicker(accent: $settings.look.accent)
            } footer: {
                Text("Plemy's red, or one of the system's colours, for buttons, links and selections across the app.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Accent Color")
        .animation(.smooth, value: settings.look.accent)
    }
}

// MARK: Live preview

/// The actual player, shrunk to fit and not touchable: it plays, moves and pulses as
/// the real one, in the look being chosen.
private struct LivePreview: View {
    private let phone = CGSize(width: 393, height: 852)
    private let height: CGFloat = 300

    var body: some View {
        let scale = height / phone.height
        NowPlayingView(palette: nil)
            .frame(width: phone.width, height: phone.height)
            .clipShape(.rect(cornerRadius: 56, style: .continuous))
            .scaleEffect(scale)
            .frame(width: phone.width * scale, height: height)
            .overlay {
                RoundedRectangle(cornerRadius: 56 * scale, style: .continuous)
                    .stroke(.primary.opacity(0.15), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text("Player Preview"))
    }
}

// MARK: Themes

/// Ready-made looks as little players side by side; the one in use is outlined.
private struct ThemePicker: View {
    @Binding var look: Look
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let palette = PaletteCache.shared.immediate(player.current?.artworkPath)
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                ForEach(LookTheme.allCases) { theme in
                    let isOn = look.player == theme.player
                    Button {
                        withAnimation(.smooth) { look.player = theme.player }
                    } label: {
                        VStack(spacing: 8) {
                            ThemeThumbnail(theme: theme, palette: palette, artworkPath: player.current?.artworkPath)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: isOn ? 3 : 1)
                                }
                            Text(theme.title)
                                .font(.footnote.weight(isOn ? .semibold : .regular))
                                .foregroundStyle(isOn ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.pressableCard)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
    }
}

/// A tiny still player in the theme's style.
private struct ThemeThumbnail: View {
    let theme: LookTheme
    let palette: ArtworkPalette?
    let artworkPath: String?

    var body: some View {
        let look = theme.player
        ZStack {
            PlayerBackdrop(style: look.background, palette: palette, artworkPath: artworkPath, isPlaying: false, animated: false)
            VStack(spacing: 8) {
                PlayerArtwork(path: artworkPath, style: look.artwork, isPlaying: false, animated: false)
                    .frame(width: 62, height: 62)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                VStack(alignment: look.titleAlignment == .center ? .center : .leading, spacing: 3) {
                    Capsule().fill(.white.opacity(0.9)).frame(width: 46, height: 5)
                    Capsule().fill(.white.opacity(0.5)).frame(width: 30, height: 4)
                }
                .frame(maxWidth: .infinity, alignment: look.titleAlignment == .center ? .center : .leading)
                miniSeekBar(look.seekBar)
                Image(systemName: "play.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(look.controls == .glass ? .black : .white)
                    .frame(width: 22, height: 22)
                    .background {
                        if look.controls == .glass { Circle().fill(.white) }
                    }
            }
            .padding(.horizontal, 14)
        }
        .frame(width: 96, height: 156)
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func miniSeekBar(_ style: SeekBarStyle) -> some View {
        switch style {
        case .bar:
            Capsule().fill(.white.opacity(0.35))
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 24) }
                .frame(height: 3)
        case .line:
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.35)).frame(height: 1)
                Circle().fill(.white).frame(width: 5).offset(x: 22)
            }
        case .waveform:
            HStack(spacing: 1.5) {
                ForEach(0..<16, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(index < 6 ? 1 : 0.35))
                        .frame(width: 2, height: 3 + 7 * abs(sin(Double(index) * 0.9)))
                }
            }
            .frame(height: 10)
        }
    }
}

// MARK: Rows

/// A setting as a row of tiles, a symbol and a name each; the chosen one is filled.
private struct OptionRow<Option: LookOption>: View {
    let title: LocalizedStringKey
    @Binding var selection: Option

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(Array(Option.allCases), id: \.self) { option in
                        tile(option)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(title))
    }

    private func tile(_ option: Option) -> some View {
        let isOn = option == selection
        return Button {
            withAnimation(.smooth) { selection = option }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: option.systemImage)
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .frame(height: 26)
                Text(option.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .frame(minWidth: 74)
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary))
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.pressableCard)
        .sensoryFeedback(.selection, trigger: isOn) { _, now in now }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Plemy's colour or one of the system's, as swatches.
private struct AccentPicker: View {
    @Binding var accent: AccentChoice

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
            ForEach(AccentChoice.allCases) { choice in
                let isOn = choice == accent
                Button {
                    withAnimation(.smooth) { accent = choice }
                } label: {
                    Circle()
                        .fill(choice.color ?? Color.accentColor)
                        .frame(width: 34, height: 34)
                        .overlay {
                            if isOn {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(3)
                        .overlay {
                            Circle().strokeBorder(isOn ? (choice.color ?? Color.accentColor) : .clear, lineWidth: 2)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(choice.title))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

#if os(iOS)
/// The tab bar as it will look: the chosen tabs in their colour and style, then Search.
private struct TabBarPreview: View {
    let look: Look
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let tint = tint
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(Array(look.tabBar.shown.enumerated()), id: \.element) { index, tab in
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .symbolVariant(look.tabSymbols == .filled ? .fill : .none)
                            .font(.system(size: look.tabLabels == .shown ? 18 : 21))
                            .frame(height: 24)
                        if look.tabLabels == .shown {
                            Text(tab.title)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(index == 0 ? AnyShapeStyle(tint) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if index == 0 { Capsule().fill(.fill.tertiary) }
                    }
                }
            }
            .padding(4)
            .glassEffect()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19))
                .frame(width: 54, height: 54)
                .glassEffect()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .animation(.smooth, value: look)
        .accessibilityHidden(true)
    }

    private var tint: Color {
        let accent = look.accent.color ?? .accentColor
        switch look.tabTint {
        case .accent: return accent
        case .neutral: return .primary
        case .artwork: return PaletteCache.shared.immediate(player.current?.artworkPath)?.vividColor ?? accent
        }
    }
}

/// Settings ▸ Personalization ▸ Tab Bar: the bar as it will look on top, then its
/// tabs (drag to reorder, remove, add, as Control Center's editor) and its style.
private struct TabBarSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let layout = settings.look.tabBar
        let shown = layout.shown
        let isFull = shown.count >= TabBarLayout.maxTabs
        VStack(spacing: 0) {
            TabBarPreview(look: settings.look)
            Divider()
            List {
                Section {
                    ForEach(shown) { tab in
                        tabRow(tab)
                            .deleteDisabled(shown.count == 1)
                    }
                    .onMove { from, to in
                        var tabs = shown
                        tabs.move(fromOffsets: from, toOffset: to)
                        settings.look.tabBar.tabs = tabs
                    }
                    .onDelete { offsets in
                        var tabs = shown
                        tabs.remove(atOffsets: offsets)
                        withAnimation { settings.look.tabBar.tabs = tabs }
                    }
                    Label("Search", systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                } header: {
                    Text("In the Tab Bar")
                } footer: {
                    Text("Up to four tabs; Search always stays at the end.")
                }

                if !layout.others.isEmpty {
                    Section("More Tabs") {
                        ForEach(layout.others) { tab in
                            HStack(spacing: 14) {
                                Button {
                                    withAnimation { settings.look.tabBar.tabs = shown + [tab] }
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, isFull ? Color.secondary : .green)
                                }
                                .buttonStyle(.borderless)
                                .disabled(isFull)
                                .accessibilityLabel(Text("Add"))
                                tabRow(tab)
                            }
                            .moveDisabled(true)
                            .deleteDisabled(true)
                        }
                    }
                }

                Section {
                    OptionRow(title: "Color", selection: $settings.look.tabTint)
                    OptionRow(title: "Icons", selection: $settings.look.tabSymbols)
                    OptionRow(title: "Names", selection: $settings.look.tabLabels)
                    OptionRow(title: "Shrink", selection: $settings.look.tabCollapse)
                } header: {
                    Text("Style")
                } footer: {
                    Text("Cover takes its colour from the song playing. Shrink makes the bar smaller while you scroll down.")
                }
            }
            .environment(\.editMode, .constant(.active))
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Tab Bar")
        .toolbarTitleDisplayMode(.inline)
        .animation(.smooth, value: settings.look)
    }

    private func tabRow(_ tab: BarTab) -> some View {
        Label {
            Text(tab.title)
        } icon: {
            Image(systemName: tab.systemImage)
                .foregroundStyle(.tint)
        }
    }
}
#endif

/// Home's shelves: drag to reorder, tap the eye to hide or show.
private struct HomeSectionsEditor: View {
    @Binding var layout: HomeLayout

    var body: some View {
        List {
            Section {
                ForEach(layout.all) { section in
                    let isShown = !layout.hidden.contains(section)
                    HStack(spacing: 14) {
                        Image(systemName: section.systemImage)
                            .foregroundStyle(.tint)
                            .frame(width: 26)
                        Text(section.title)
                            .foregroundStyle(isShown ? .primary : .secondary)
                        Spacer()
                        Button {
                            withAnimation {
                                if isShown { layout.hidden.insert(section) } else { layout.hidden.remove(section) }
                            }
                        } label: {
                            Image(systemName: isShown ? "eye" : "eye.slash")
                                .foregroundStyle(isShown ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(isShown ? Text("Hide") : Text("Show"))
                    }
                }
                .onMove { from, to in
                    var order = layout.all
                    order.move(fromOffsets: from, toOffset: to)
                    layout.order = order
                }
            } footer: {
                Text("Drag to change the order. Hidden sections stay here to bring back.")
            }
        }
        .navigationTitle("Home Sections")
        #if os(iOS)
        .environment(\.editMode, .constant(.active))
        #endif
    }
}
