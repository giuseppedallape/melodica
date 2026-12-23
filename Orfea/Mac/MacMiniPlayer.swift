#if os(macOS)
import SwiftUI
import PlexKit

/// Window ▸ MiniPlayer: the cover in a small floating window. Hovering shows the song,
/// the controls and the progress over it, as in Music's MiniPlayer.
struct MacMiniPlayer: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if case .ready(let library) = app.phase {
                MacMiniPlayerContent().environment(library)
            } else {
                MacMiniPlayerContent()
            }
        }
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .containerBackground(.clear, for: .window)
    }
}

private struct MacMiniPlayerContent: View {
    @Environment(PlayerModel.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @State private var isHovered = false
    /// Lyrics or Up Next under the cover, as in Music's MiniPlayer; nil: the cover alone.
    @State private var panel: MacSidePanel.Content?
    @State private var dragFraction: Double?
    @State private var showsEqualizer = false

    var body: some View {
        VStack(spacing: 0) {
            cover
                .frame(width: 300, height: 300)
            if let panel {
                panelView(panel)
                    .frame(width: 300, height: 320)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.3), value: panel)
    }

    private func panelView(_ panel: MacSidePanel.Content) -> some View {
        Group {
            switch panel {
            case .lyrics: LyricsPanel(accent: .white)
            case .queue: QueuePanel(isExpanded: .constant(false))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                if let track = player.current {
                    ArtworkView(path: track.artworkPath, size: 120, cornerRadius: 0, showsBorder: false)
                        .scaleEffect(2.2)
                        .blur(radius: 40)
                }
                Color.black.opacity(0.55)
                AntiBandingGrain()
            }
            .clipped()
        }
        .environment(\.colorScheme, .dark)
    }

    private var cover: some View {
        ZStack {
            if let track = player.current {
                ArtworkView(path: track.artworkPath, size: 600, cornerRadius: 0, showsBorder: false)
                    .id(track.ratingKey)
                    .transition(.opacity)
            } else {
                Rectangle().fill(.background)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 64))
                            .foregroundStyle(.tertiary)
                    }
            }

            // The equalizer's popover hangs from its button: that stays while it's open.
            if isHovered || showsEqualizer || player.current == nil {
                controls
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: isHovered)
        .animation(.smooth, value: player.current?.ratingKey)
        .onHover { isHovered = $0 }
        // The controls only show on hover: VoiceOver gets them as actions.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.current.map { Text("\($0.title), \($0.artistName ?? "")") } ?? Text("Not Playing"))
        .accessibilityAction(named: player.isPlaying ? Text("Pause") : Text("Play")) { player.togglePlayPause() }
        .accessibilityAction(named: Text("Next")) { player.next() }
        .accessibilityAction(named: Text("Previous")) { player.previous() }
        .accessibilityAction(named: Text("Close")) { dismissWindow(id: MacScenes.miniPlayer) }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Button { dismissWindow(id: MacScenes.miniPlayer) } label: {
                    Image(systemName: "xmark")
                }
                .help(Text("Close"))
                .accessibilityLabel(Text("Close"))
                Spacer()
                Button {
                    openWindow(id: "main")
                    dismissWindow(id: MacScenes.miniPlayer)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help(Text("Open Orfea"))
                .accessibilityLabel(Text("Open Orfea"))
            }
            .font(.system(size: 12, weight: .bold))
            .buttonStyle(.plain)
            .padding(14)
            Spacer()
            if let track = player.current {
                VStack(spacing: 2) {
                    Text(track.title)
                        .font(.headline)
                    Text(track.artistName ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .padding(.horizontal, 16)
            }
            HStack(spacing: 30) {
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").font(.system(size: 20))
                }
                .accessibilityLabel(Text("Previous"))
                Button { player.togglePlayPause() } label: {
                    PlayPauseGlyph(size: 30)
                }
                .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.system(size: 20))
                }
                .disabled(!player.hasNext)
                .accessibilityLabel(Text("Next"))
            }
            .buttonStyle(.plain)
            .disabled(player.current == nil)

            progress
                .padding(.horizontal, 18)

            HStack {
                panelToggle(.lyrics, symbol: "quote.bubble", label: "Lyrics")
                Spacer()
                if settings.showsEqualizerInBar {
                    equalizerButton
                    Spacer()
                }
                panelToggle(.queue, symbol: "list.bullet", label: "Up Next")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                LinearGradient(gradient: .fade(to: .black, opacity: 0.45, in: 0...0.4, reversed: true), startPoint: .top, endPoint: .bottom)
                LinearGradient(gradient: .fade(to: .black, opacity: 0.85, in: 0.45...1), startPoint: .top, endPoint: .bottom)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    /// Shows as pressed while its panel is open.
    private func panelToggle(_ content: MacSidePanel.Content, symbol: String, label: LocalizedStringKey) -> some View {
        Button {
            panel = panel == content ? nil : content
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
                .background(.white.opacity(panel == content ? 0.3 : 0), in: .rect(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(Text(label))
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(panel == content ? .isSelected : [])
    }

    private var equalizerButton: some View {
        Button { showsEqualizer.toggle() } label: {
            Image(systemName: "slider.vertical.3")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
                .background(.white.opacity(settings.equalizer.isOn ? 0.3 : 0), in: .rect(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(Text("Equalizer"))
        .accessibilityLabel(Text("Equalizer"))
        .popover(isPresented: $showsEqualizer, arrowEdge: .bottom) { EqualizerPopover() }
    }

    /// Click or drag to seek; the times at its ends.
    private var progress: some View {
        let duration = player.duration
        let fraction = dragFraction ?? (duration > 0 ? min(max(player.elapsed / duration, 0), 1) : 0)
        return VStack(spacing: 3) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(.white)
                        .frame(width: proxy.size.width * fraction)
                }
                .frame(height: 4)
                .frame(maxHeight: .infinity)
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
            .frame(height: 10)
            HStack {
                Text((fraction * duration).minutesSeconds)
                Spacer()
                Text("-" + ((1 - fraction) * duration).minutesSeconds)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))
        }
        .disabled(player.current == nil || duration <= 0)
        .accessibilityElement()
        .accessibilityLabel(Text("Position"))
        .accessibilityValue(Text(player.elapsed.minutesSeconds))
    }
}
#endif
