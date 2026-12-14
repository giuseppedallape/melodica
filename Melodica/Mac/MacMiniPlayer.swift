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
        .frame(width: 300, height: 300)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .containerBackground(.clear, for: .window)
    }
}

private struct MacMiniPlayerContent: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @State private var isHovered = false

    var body: some View {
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

            if isHovered || player.current == nil {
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
                .help(Text("Open Melodica"))
                .accessibilityLabel(Text("Open Melodica"))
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

            ProgressView(value: player.duration > 0 ? min(player.elapsed / player.duration, 1) : 0)
                .progressViewStyle(.linear)
                .tint(.white)
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(colors: [.black.opacity(0.45), .clear, .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}
#endif
