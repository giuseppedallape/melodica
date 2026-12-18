#if os(macOS)
import SwiftUI
import PlexKit

/// The player in the window's toolbar, as in Music on the Mac: transport on the
/// leading side, the "LCD" with the song in the middle, volume and the panels trailing.
/// Set on every page of a stack: the toolbar belongs to the page shown.
private struct MacPlayerToolbar: ViewModifier {
    @Environment(MacWindowModel.self) private var window: MacWindowModel?

    func body(content: Content) -> some View {
        content
        .navigationBarBackButtonHidden(window?.showsNowPlaying == true)
        .toolbar {
            // Now Playing has the controls itself; hiding the whole toolbar instead
            // would take the window's buttons away with it.
            if window?.showsNowPlaying != true {
            ToolbarItemGroup(placement: .navigation) {
                MacTransportControls()
            }
            ToolbarItem(placement: .principal) {
                MacPlayerDisplay()
                    // Its own room when the window narrows (the inspector open), never
                    // touching the transport or the volume.
                    .padding(.horizontal, 8)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                MacVolumeControl()
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItemGroup(placement: .primaryAction) {
                RoutePicker()
                    .frame(width: 26, height: 26)
                    .help(Text("AirPlay"))
                if let window {
                    panelToggle(.lyrics, symbol: "quote.bubble", label: "Lyrics", window: window)
                    panelToggle(.queue, symbol: "list.bullet", label: "Up Next", window: window)
                }
            }
            }
        }
    }

    /// Shows as pressed while the panel is open on its content, like Music's buttons.
    private func panelToggle(_ content: MacSidePanel.Content, symbol: String, label: LocalizedStringKey, window: MacWindowModel) -> some View {
        Toggle(isOn: Binding(
            get: { window.isShowing(content) },
            set: { _ in window.toggleSidePanel(content) }
        )) {
            Label(label, systemImage: symbol)
        }
        .toggleStyle(.button)
        .help(Text(label))
    }
}

extension View {
    func macPlayerToolbar() -> some View { modifier(MacPlayerToolbar()) }
}

/// Shuffle, previous, play/pause, next, repeat.
struct MacTransportControls: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 2) {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 28, height: 28)
            }
            .help(Text("Shuffle"))
            .accessibilityLabel(Text("Shuffle"))
            .accessibilityValue(player.isShuffled ? Text("On") : Text("Off"))

            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
                    .frame(width: 30, height: 28)
            }
            .disabled(player.current == nil)
            .help(Text("Previous"))
            .accessibilityLabel(Text("Previous"))

            Button { player.togglePlayPause() } label: {
                PlayPauseGlyph(size: 19)
                    .frame(width: 30, height: 28)
            }
            .disabled(player.current == nil)
            .help(player.isPlaying ? Text("Pause") : Text("Play"))
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .frame(width: 30, height: 28)
            }
            .disabled(!player.hasNext)
            .help(Text("Next"))
            .accessibilityLabel(Text("Next"))

            Button { player.cycleRepeatMode() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    .frame(width: 28, height: 28)
            }
            .help(Text("Repeat"))
            .accessibilityLabel(Text("Repeat"))
        }
        .font(.system(size: 14, weight: .semibold))
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        // Each control keeps its own label (the toolbar otherwise gives them all the first one).
        .accessibilityElement(children: .contain)
    }
}

/// The "LCD": the cover (click for Now Playing), the song centred over the artist and
/// album, and the progress along the bottom edge, with the times on hover.
struct MacPlayerDisplay: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library: Library?
    @Environment(MacWindowModel.self) private var window: MacWindowModel?
    @Environment(\.openPage) private var openPage

    @State private var quality: AudioQuality?
    @State private var showsSignalPath = false
    @State private var isHovered = false
    @State private var dragFraction: Double?

    private static let height: CGFloat = 40
    private static let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            cover
            ZStack {
                if let track = player.current {
                    titles(track)
                } else {
                    Image(systemName: "music.note")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel(Text("Not Playing"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .trailing) { trailingAccessory }
        }
        .frame(minWidth: 260, idealWidth: 440, maxWidth: 520)
        .frame(height: Self.height)
        .overlay(alignment: .bottom) { progress }
        .background(.background.opacity(0.55), in: Self.shape)
        .clipShape(Self.shape)
        .overlay { Self.shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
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
                    ArtworkView(path: track.artworkPath, size: 80, cornerRadius: 0, showsBorder: false)
                } else {
                    Rectangle().fill(.fill.tertiary)
                }
            }
            .frame(width: Self.height, height: Self.height)
            .overlay {
                if isHovered && player.current != nil {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.35))
                        .transition(.opacity)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(player.current == nil)
        .help(Text("Show Now Playing"))
        .accessibilityLabel(Text("Show Now Playing"))
    }

    /// On hover the times flank the second line, in the same row: they can't run into it.
    private func titles(_ track: PlexMetadata) -> some View {
        let duration = player.duration
        let fraction = dragFraction ?? (duration > 0 ? min(max(player.elapsed / duration, 0), 1) : 0)
        return VStack(spacing: 1) {
            Text(track.title)
                .font(.system(size: 12.5, weight: .semibold))
                .padding(.horizontal, 50)
            HStack(spacing: 8) {
                if isHovered {
                    Text((fraction * duration).minutesSeconds)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                Text([track.artistName, track.parentTitle].compactMap(\.self).joined(separator: " — "))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                if isHovered {
                    Text("-" + ((1 - fraction) * duration).minutesSeconds)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .padding(.leading, isHovered ? 8 : 50)
            // Room for the quality badge and the "…" at the right end.
            .padding(.trailing, 50)
        }
        .lineLimit(1)
        .padding(.bottom, 3)
        .contextMenu { trackMenu(track) }
    }

    /// The quality badge (opens the signal path) or, while hovering, the song's menu.
    @ViewBuilder
    private var trailingAccessory: some View {
        if let track = player.current {
            HStack(spacing: 4) {
                if let quality, quality.isLossless {
                    Button { showsSignalPath = true } label: {
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(Text(quality.isHiRes ? "Hi-Res Lossless" : "Lossless"))
                    .accessibilityLabel(Text("Shows the signal path"))
                    .popover(isPresented: $showsSignalPath, arrowEdge: .bottom) {
                        SignalPathView(quality: quality)
                            .frame(width: 380, height: 520)
                    }
                }
                if isHovered {
                    Menu { trackMenu(track) } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(.rect)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(Text("More"))
                    .transition(.opacity)
                }
            }
            .padding(.trailing, 6)
            .padding(.bottom, 3)
        }
    }

    @ViewBuilder
    private func trackMenu(_ track: PlexMetadata) -> some View {
        if let library, let albumKey = track.parentRatingKey {
            Button("Go to Album", systemImage: "square.stack") {
                Task {
                    if let album = try? await library.server.item(albumKey) {
                        window?.showsNowPlaying = false
                        openPage(album)
                    }
                }
            }
        }
        if let library, let artistKey = track.grandparentRatingKey {
            Button("Go to Artist", systemImage: "music.microphone") {
                Task {
                    if let artist = try? await library.server.item(artistKey) {
                        window?.showsNowPlaying = false
                        openPage(ArtistPage(artist: artist, fallbackArtwork: track.artworkPath))
                    }
                }
            }
        }
        Divider()
        PlaybackMenu(item: track)
    }

    /// A hairline that thickens on hover, with the times at its ends. Click or drag to seek.
    private var progress: some View {
        let duration = player.duration
        let fraction = dragFraction ?? (duration > 0 ? min(max(player.elapsed / duration, 0), 1) : 0)
        return VStack(spacing: 0) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.primary.opacity(0.08))
                    Rectangle().fill(.primary.opacity(isHovered ? 0.6 : 0.4))
                        .frame(width: proxy.size.width * fraction)
                }
                .frame(height: isHovered ? 3 : 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(max($0.location.x / proxy.size.width, 0), 1) }
                        .onEnded { _ in
                            if let dragFraction, duration > 0 { player.seek(to: dragFraction * duration) }
                            dragFraction = nil
                        }
                )
            }
            .frame(height: 6)
        }
        .padding(.leading, Self.height)
        .disabled(player.current == nil || duration <= 0)
        .accessibilityElement()
        .accessibilityLabel(Text("Position"))
        .accessibilityValue(Text(player.elapsed.minutesSeconds))
    }
}

/// The app's volume: a speaker that mutes on click, and a slim slider.
struct MacVolumeControl: View {
    @Environment(PlayerModel.self) private var player
    @State private var volumeBeforeMute: Double?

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
                Image(systemName: symbol)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(player.volume > 0 ? Text("Mute") : Text("Unmute"))
            .accessibilityLabel(player.volume > 0 ? Text("Mute") : Text("Unmute"))

            Slider(value: $player.volume, in: 0...1)
                .controlSize(.mini)
                .frame(width: 84)
                .accessibilityLabel(Text("Volume"))
        }
        .padding(.horizontal, 6)
    }

    private var symbol: String {
        switch player.volume {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}

/// Lyrics or Up Next, in the window's inspector.
struct MacSidePanel: View {
    enum Content: Hashable { case lyrics, queue }
    @Binding var content: Content

    var body: some View {
        VStack(spacing: 10) {
            Picker("", selection: $content) {
                Text("Lyrics").tag(Content.lyrics)
                Text("Up Next").tag(Content.queue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            switch content {
            case .lyrics: LyricsPanel()
            case .queue: QueuePanel(isExpanded: .constant(false))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }
}
#else
import SwiftUI

extension View {
    /// The player lives in the toolbar only on the Mac.
    func macPlayerToolbar() -> some View { self }
}
#endif
