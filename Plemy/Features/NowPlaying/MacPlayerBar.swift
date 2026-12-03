#if os(macOS)
import SwiftUI
import PlexKit

/// The player in the window's toolbar, as in Music on the Mac: transport on the left,
/// then a display with the cover, the song and a thin progress bar you can drag.
struct MacPlayerBar: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library: Library?
    @State private var quality: AudioQuality?
    @State private var showsSignalPath = false

    var body: some View {
        HStack(spacing: 18) {
            transport
            display
        }
        // Each control keeps its own label (the toolbar otherwise gave them all the first one).
        .accessibilityElement(children: .contain)
        .task(id: player.current?.ratingKey) {
            guard let track = player.current else { quality = nil; return }
            quality = if let library { await library.audioQuality(of: track) } else { track.audioQuality }
        }
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
            }
            .disabled(player.current == nil)
            .accessibilityLabel(Text("Previous"))

            Button { player.togglePlayPause() } label: {
                PlayPauseGlyph(size: 22)
                    .frame(width: 26)
            }
            .disabled(player.current == nil)
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
            }
            .disabled(!player.hasNext)
            .accessibilityLabel(Text("Next"))
        }
        .font(.title3)
        .buttonStyle(.plain)
    }

    /// Cover, title and artist, the quality badge, and the progress along the bottom.
    private var display: some View {
        HStack(spacing: 10) {
            Group {
                if let track = player.current {
                    ArtworkView(path: track.artworkPath, size: 40, cornerRadius: 4)
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(.fill.tertiary)
                        .overlay { Image(systemName: "music.note").foregroundStyle(.tertiary) }
                }
            }
            .frame(width: 36, height: 36)

            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(player.current?.title ?? String(localized: "Not Playing"))
                            .font(.callout.weight(.medium))
                        if let artist = player.current?.artistName {
                            Text(artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    if let quality, player.current != nil {
                        Button { showsSignalPath = true } label: {
                            AudioQualityBadge(quality: quality)
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .help(Text("Shows the signal path"))
                        .popover(isPresented: $showsSignalPath, arrowEdge: .bottom) {
                            SignalPathView(quality: quality)
                                .frame(width: 380, height: 520)
                        }
                    }
                }
                ProgressLine(elapsed: player.elapsed, duration: player.duration) { player.seek(to: $0) }
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .frame(width: 440, height: 44)
        .background(.fill.quaternary, in: .rect(cornerRadius: 8))
    }
}

/// A thin progress bar that seeks when clicked or dragged.
private struct ProgressLine: View {
    let elapsed: TimeInterval
    let duration: TimeInterval
    let onSeek: (TimeInterval) -> Void

    @State private var dragFraction: Double?

    var body: some View {
        GeometryReader { proxy in
            let fraction = dragFraction ?? (duration > 0 ? min(max(elapsed / duration, 0), 1) : 0)
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.15))
                Capsule().fill(.primary.opacity(0.55))
                    .frame(width: proxy.size.width * fraction)
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { dragFraction = min(max($0.location.x / proxy.size.width, 0), 1) }
                    .onEnded { _ in
                        if let dragFraction, duration > 0 { onSeek(dragFraction * duration) }
                        dragFraction = nil
                    }
            )
        }
        .frame(height: 8)
        .disabled(duration <= 0)
    }
}

/// Whether the window's side panel is open, and on what.
@Observable
final class MacSidePanelState {
    var isShown = false
    var content = MacSidePanel.Content.lyrics

    /// Opens the panel on this content, or closes it if it's already showing.
    func toggle(_ content: MacSidePanel.Content) {
        if isShown && self.content == content {
            isShown = false
        } else {
            self.content = content
            isShown = true
        }
    }
}

/// The player and the panel buttons in the window's toolbar. Set on every page of a
/// navigation stack: the toolbar belongs to the page shown, so that's where it has to be.
private struct MacPlayerToolbar: ViewModifier {
    @Environment(MacSidePanelState.self) private var side: MacSidePanelState?

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .principal) {
                MacPlayerBar()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                RoutePicker()
                    .frame(width: 28, height: 28)
                    .help(Text("AirPlay"))
                sideButton(.lyrics, symbol: "quote.bubble", label: "Lyrics")
                sideButton(.queue, symbol: "list.bullet", label: "Up Next")
            }
        }
    }

    /// Shows as pressed while the panel is open on its content, like Music's buttons.
    private func sideButton(_ content: MacSidePanel.Content, symbol: String, label: LocalizedStringKey) -> some View {
        Toggle(isOn: Binding(
            get: { side?.isShown == true && side?.content == content },
            set: { _ in side?.toggle(content) }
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

/// Lyrics or Up Next, in the window's side panel.
struct MacSidePanel: View {
    enum Content: Hashable { case lyrics, queue }
    @Binding var content: Content

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $content) {
                Text("Lyrics").tag(Content.lyrics)
                Text("Up Next").tag(Content.queue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch content {
            case .lyrics: LyricsPanel()
            case .queue: QueuePanel(isExpanded: .constant(false))
            }
        }
        .padding()
    }
}
#else
import SwiftUI

extension View {
    /// The player lives in the toolbar only on the Mac.
    func macPlayerToolbar() -> some View { self }
}
#endif
