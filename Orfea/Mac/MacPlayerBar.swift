#if os(macOS) || os(iOS)
import SwiftUI
import PlexKit

/// The player, floating in glass over the bottom of the page, as in Apple Music: the
/// transport, the song with its progress, its menu, lyrics, Up Next and the volume.
/// Over the whole window's split view, at the page's place: inside, a page pushed on
/// would cover it.
struct MacPlayerBar: View {
    @Environment(MacWindowModel.self) private var window
    @Environment(AppSettings.self) private var settings

    /// Room every page leaves under its content, so its end can scroll clear of the bar.
    static let room: CGFloat = BarMetrics.height + 26
    static let maxWidth: CGFloat = BarMetrics.maxWidth

    var body: some View {
        GeometryReader { proxy in
            let page = window.pageFrame ?? proxy.frame(in: .global)
            bar(isCompact: page.width < BarMetrics.compactBelow)
                .frame(width: page.width)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .offset(x: page.minX - proxy.frame(in: .global).minX)
        }
        .ignoresSafeArea()
    }

    private func bar(isCompact: Bool) -> some View {
        HStack(spacing: 10) {
            MacTransportControls(isCompact: isCompact)
            MacPlayerDisplay(isCompact: isCompact)
            HStack(spacing: 4) {
                if settings.showsEqualizerInBar { BarEqualizerButton() }
                panelToggle(.lyrics, symbol: "quote.bubble", label: "Lyrics")
                panelToggle(.queue, symbol: "list.bullet", label: "Up Next")
                #if os(macOS)
                // The iPad has its own volume buttons, and Control Center.
                MacVolumeButton()
                #endif
            }
        }
        .padding(.leading, BarMetrics.edge)
        .padding(.trailing, BarMetrics.edge - 2)
        .frame(maxWidth: Self.maxWidth)
        .frame(height: BarMetrics.height)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Player"))
    }

    /// In the accent colour while the panel is open on its content.
    private func panelToggle(_ content: MacSidePanel.Content, symbol: String, label: LocalizedStringKey) -> some View {
        let isOn = window.isShowing(content)
        return Button { window.toggleSidePanel(content) } label: {
            Image(systemName: symbol)
                .symbolVariant(isOn ? .fill : .none)
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .barButtonArea()
        }
        .buttonStyle(.plain)
        .help(Text(label))
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The bar's sizes: the Mac's for a pointer, larger on the iPad for a finger.
enum BarMetrics {
    #if os(macOS)
    static let height: CGFloat = 54
    static let maxWidth: CGFloat = 760
    static let edge: CGFloat = 14
    static let button: CGFloat = 32
    static let symbol: CGFloat = 15
    static let transport: CGFloat = 17
    static let toggle: CGFloat = 14
    static let playPause: CGFloat = 22
    static let cover: CGFloat = 36
    static let title: CGFloat = 12.5
    static let subtitle: CGFloat = 11.5
    /// Narrower than this, the bar drops shuffle, repeat and the quality badge.
    static let compactBelow: CGFloat = 620
    #else
    static let height: CGFloat = 66
    static let maxWidth: CGFloat = 880
    static let edge: CGFloat = 16
    static let button: CGFloat = 44
    static let symbol: CGFloat = 19
    static let transport: CGFloat = 21
    static let toggle: CGFloat = 17
    static let playPause: CGFloat = 27
    static let cover: CGFloat = 46
    static let title: CGFloat = 15
    static let subtitle: CGFloat = 13.5
    static let compactBelow: CGFloat = 780
    #endif
}

private extension View {
    /// A symbol's size and clickable area in the bar.
    func barButtonArea() -> some View {
        font(.system(size: BarMetrics.symbol, weight: .medium))
            .frame(width: BarMetrics.button, height: BarMetrics.button)
            .contentShape(.rect)
    }
}

/// The equalizer over the bar, in the accent colour while it's on. Hidden from Settings.
private struct BarEqualizerButton: View {
    @Environment(AppSettings.self) private var settings
    @State private var isShown = false

    /// Above the bar: the Mac names the button's edge, the iPad the arrow's.
    #if os(macOS)
    private static let arrow: Edge = .top
    #else
    private static let arrow: Edge = .bottom
    #endif

    var body: some View {
        let isOn = settings.equalizer.isOn
        Button { isShown.toggle() } label: {
            Image(systemName: "slider.vertical.3")
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .barButtonArea()
        }
        .buttonStyle(.plain)
        .help(Text("Equalizer"))
        .accessibilityLabel(Text("Equalizer"))
        .accessibilityValue(isOn ? Text("On") : Text("Off"))
        .popover(isPresented: $isShown, arrowEdge: Self.arrow) {
            EqualizerPopover()
                #if os(iOS)
                // Readable over a colourful page.
                .presentationBackground(.thickMaterial)
                #endif
        }
    }
}

/// What every page of a stack needs from the window around it.
private struct MacPageChrome: ViewModifier {
    @Environment(MacWindowModel.self) private var window: MacWindowModel?

    func body(content: Content) -> some View {
        // Only in the Mac's window (the iPad's too): the iPhone's tabs have their own player.
        if window != nil { chrome(content) } else { content }
    }

    private func chrome(_ content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(window?.showsNowPlaying == true)
            // Always something in the toolbar: empty, it would shrink, and the sidebar with
            // the window's buttons would jump whenever Back comes and goes.
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                }
                .sharedBackgroundVisibility(.hidden)
                #if os(iOS)
                // The sidebar, when the window is too narrow to keep it beside the page.
                if window?.isSidebarDocked == false {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Show Sidebar", systemImage: "sidebar.leading") {
                            window?.showsSidebar = true
                        }
                    }
                }
                #endif
            }
            .safeAreaPadding(.bottom, MacPlayerBar.room)
            #if os(macOS)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { window?.pageFrame = $0 }
            #endif
    }
}

extension View {
    func macPageChrome() -> some View { modifier(MacPageChrome()) }
}

/// The volume behind its speaker, with where the sound goes.
private struct MacVolumeButton: View {
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Image(systemName: MacVolumeControl.symbol(for: player.volume))
                .contentTransition(.symbolEffect(.replace))
                .barButtonArea()
        }
        .buttonStyle(.plain)
        .help(Text("Volume"))
        .accessibilityLabel(Text("Volume"))
        .accessibilityValue(Text(player.volume, format: .percent.precision(.fractionLength(0))))
        .popover(isPresented: $isShown, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 8) {
                if let device = settings.outputDevices.current {
                    HStack(spacing: 6) {
                        Image(systemName: device.symbol)
                            .accessibilityHidden(true)
                        Text(verbatim: device.name)
                            .lineLimit(1)
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 210, alignment: .leading)
                }
                HStack(spacing: 10) {
                    MacVolumeControl(sliderWidth: 150)
                    RoutePicker()
                        .frame(width: 26, height: 26)
                        .help(Text("AirPlay"))
                }
            }
            .padding(12)
        }
    }
}

/// Shuffle, previous, play/pause, next, repeat.
struct MacTransportControls: View {
    @Environment(PlayerModel.self) private var player
    /// Little room: no shuffle and repeat (they stay in the Controls menu).
    var isCompact = false

    var body: some View {
        HStack(spacing: 2) {
            if !isCompact {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: BarMetrics.button - 4, height: BarMetrics.button)
                        .contentShape(.rect)
                }
                .help(Text("Shuffle"))
                .accessibilityLabel(Text("Shuffle"))
                .accessibilityValue(player.isShuffled ? Text("On") : Text("Off"))
            }

            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: BarMetrics.transport, weight: .semibold))
                    .frame(width: BarMetrics.button + 2, height: BarMetrics.button)
                    .contentShape(.rect)
            }
            .disabled(player.current == nil)
            .help(Text("Previous"))
            .accessibilityLabel(Text("Previous"))

            Button { player.togglePlayPause() } label: {
                PlayPauseGlyph(size: BarMetrics.playPause)
                    .frame(width: BarMetrics.button + 4, height: BarMetrics.button)
                    .contentShape(.rect)
            }
            .disabled(player.current == nil)
            .help(player.isPlaying ? Text("Pause") : Text("Play"))
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: BarMetrics.transport, weight: .semibold))
                    .frame(width: BarMetrics.button + 2, height: BarMetrics.button)
                    .contentShape(.rect)
            }
            .disabled(!player.hasNext)
            .help(Text("Next"))
            .accessibilityLabel(Text("Next"))

            if !isCompact {
                Button { player.cycleRepeatMode() } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                        .frame(width: BarMetrics.button - 4, height: BarMetrics.button)
                        .contentShape(.rect)
                }
                .help(Text("Repeat"))
                .accessibilityLabel(Text("Repeat"))
            }
        }
        .font(.system(size: BarMetrics.toggle, weight: .semibold))
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
    }
}

/// The song: the cover (click for Now Playing), title over artist and album, the progress
/// under them (times on hover), then the quality badge and the song's menu.
struct MacPlayerDisplay: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library: Library?
    @Environment(MacWindowModel.self) private var window: MacWindowModel?
    @Environment(PageRouter.self) private var router: PageRouter?
    var isCompact = false

    @State private var quality: AudioQuality?
    @State private var showsSignalPath = false
    @State private var isHovered = false
    @State private var dragFraction: Double?

    private static let coverSide: CGFloat = BarMetrics.cover

    private var fraction: Double {
        dragFraction ?? (player.duration > 0 ? min(max(player.elapsed / player.duration, 0), 1) : 0)
    }

    var body: some View {
        HStack(spacing: 9) {
            cover
            VStack(alignment: .leading, spacing: 0) {
                if let track = player.current {
                    titles(track)
                } else {
                    Text("Not Playing")
                        .font(.system(size: BarMetrics.title, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                progress
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            accessories
        }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
        .accessibilityElement(children: .contain)
        .task(id: player.current?.ratingKey) {
            guard let track = player.current else { quality = nil; return }
            quality = if let library { await library.audioQuality(of: track) } else { track.audioQuality }
        }
    }

    private var cover: some View {
        Button { window?.showsNowPlaying.toggle() } label: {
            Group {
                if let track = player.current {
                    ArtworkView(path: track.artworkPath, size: 80, cornerRadius: 6)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.fill.tertiary)
                        .overlay { Image(systemName: "music.note").foregroundStyle(.tertiary) }
                }
            }
            .frame(width: Self.coverSide, height: Self.coverSide)
            .overlay {
                if isHovered && player.current != nil {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.4), in: .rect(cornerRadius: 6, style: .continuous))
                        .transition(.opacity)
                }
            }
        }
        .buttonStyle(.plain)
        #if os(iOS)
        .modifier(PlayerZoomSource())
        #endif
        .disabled(player.current == nil)
        .help(Text("Show Now Playing"))
        .accessibilityLabel(Text("Show Now Playing"))
    }

    /// Above the bar: the Mac names the button's edge, the iPad the arrow's.
    #if os(macOS)
    private static let signalPathArrow: Edge = .top
    #else
    private static let signalPathArrow: Edge = .bottom
    #endif

    #if os(iOS)
    /// Where Now Playing zooms from, on the iPad.
    private struct PlayerZoomSource: ViewModifier {
        @Environment(\.playerZoom) private var zoom

        func body(content: Content) -> some View {
            if let zoom {
                content.matchedTransitionSource(id: "nowPlaying", in: zoom)
            } else {
                content
            }
        }
    }
    #endif

    /// On hover the times stand at the end of each line, in its own row: they can't run
    /// into the text.
    private func titles(_ track: PlexMetadata) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(track.title)
                .font(.system(size: BarMetrics.title, weight: .semibold))
            HStack(spacing: 8) {
                Text([track.artistName, track.parentTitle].compactMap(\.self).joined(separator: " — "))
                    .font(.system(size: BarMetrics.subtitle))
                Spacer(minLength: 0)
                if isHovered || dragFraction != nil {
                    Text((fraction * player.duration).minutesSeconds + " / " + player.duration.minutesSeconds)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .fixedSize()
                        .transition(.opacity)
                }
            }
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .contentShape(.rect)
        .contextMenu { trackMenu(track) }
    }

    /// The quality badge (opens the signal path) and the song's menu.
    @ViewBuilder
    private var accessories: some View {
        if let track = player.current {
            HStack(spacing: 2) {
                if !isCompact, let quality, quality.isLossless {
                    Button { showsSignalPath = true } label: {
                        Image(systemName: "waveform")
                            .font(.system(size: BarMetrics.symbol - 2, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: BarMetrics.button - 4, height: BarMetrics.button)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(player.currentTailoredRate != nil ? Text("Optimized") : player.currentDeliveredQuality?.bitrate.map { Text("\($0) kbps") } ?? Text(quality.isHiRes ? "Hi-Res Lossless" : "Lossless"))
                    .accessibilityLabel(Text("Shows the signal path"))
                    .popover(isPresented: $showsSignalPath, arrowEdge: Self.signalPathArrow) {
                        SignalPathView(quality: quality)
                            .softTopEdge()
                            #if os(iOS)
                            // A list has no size of its own: the popover would open empty.
                            .frame(width: 380, height: 480)
                            .presentationCompactAdaptation(.popover)
                            // Readable over a colourful page.
                            .presentationBackground(.thickMaterial)
                            #endif
                    }
                }
                #if os(macOS)
                // On the iPad the song's menu is in Now Playing, a tap away.
                Menu { trackMenu(track) } label: {
                    Image(systemName: "ellipsis").barButtonArea()
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(Text("More"))
                #endif
            }
        }
    }

    @ViewBuilder
    private func trackMenu(_ track: PlexMetadata) -> some View {
        if let library, let albumKey = track.parentRatingKey {
            Button("Go to Album", systemImage: "square.stack") {
                Task {
                    if let album = try? await library.server.item(albumKey) {
                        window?.showsNowPlaying = false
                        router?.open(.item(album))
                    }
                }
            }
        }
        if let library, let artistKey = track.grandparentRatingKey {
            Button("Go to Artist", systemImage: "music.microphone") {
                Task {
                    if let artist = try? await library.server.item(artistKey) {
                        window?.showsNowPlaying = false
                        router?.open(.artist(ArtistPage(artist: artist, fallbackArtwork: track.artworkPath)))
                    }
                }
            }
        }
        Divider()
        PlaybackMenu(item: track)
    }

    private var isThick: Bool { isHovered || dragFraction != nil }

    /// A hairline that thickens on hover or while dragged. Click or drag to seek.
    private var progress: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.14))
                Capsule().fill(.primary.opacity(isHovered ? 0.75 : 0.5))
                    .frame(width: proxy.size.width * fraction)
            }
            .frame(height: isThick ? 4 : 2)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { dragFraction = min(max($0.location.x / proxy.size.width, 0), 1) }
                    .onEnded { _ in
                        if let dragFraction, player.duration > 0 { player.seek(to: dragFraction * player.duration) }
                        dragFraction = nil
                    }
            )
        }
        // Under a finger, a taller strip to grab.
        .frame(height: BarMetrics.height > 60 ? 18 : 10)
        .disabled(player.current == nil || player.duration <= 0)
        .accessibilityElement()
        .accessibilityLabel(Text("Position"))
        .accessibilityValue(Text(player.elapsed.minutesSeconds))
    }
}

/// The app's volume: a speaker that mutes on click, and a slim slider.
struct MacVolumeControl: View {
    @Environment(PlayerModel.self) private var player
    @State private var volumeBeforeMute: Double?
    var sliderWidth: CGFloat = 84

    var body: some View {
        @Bindable var player = player
        HStack(spacing: 6) {
            Button {
                if player.volume > 0 {
                    volumeBeforeMute = player.volume
                    player.volume = 0
                } else {
                    player.volume = volumeBeforeMute ?? 0.6
                }
            } label: {
                Image(systemName: Self.symbol(for: player.volume))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(player.volume > 0 ? Text("Mute") : Text("Unmute"))
            .accessibilityLabel(player.volume > 0 ? Text("Mute") : Text("Unmute"))

            Slider(value: $player.volume, in: 0...1)
                .controlSize(.mini)
                .frame(width: sliderWidth)
                .accessibilityLabel(Text("Volume"))
        }
        .padding(.horizontal, 6)
    }

    static func symbol(for volume: Double) -> String {
        switch volume {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}
#else
import SwiftUI

extension View {
    /// The player floats over the pages only on the Mac.
    func macPageChrome() -> some View { self }
}
#endif
