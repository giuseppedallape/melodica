#if os(macOS)
import SwiftUI
import PlexKit

/// The menu bar's player (Settings ▸ General): the song playing, its progress and the
/// controls in a small window under a note in the menu bar, from any app. The library
/// window and the MiniPlayer are one click away.
struct MacMenuBarPlayer: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if case .ready(let library) = app.phase {
                MacMenuBarPlayerContent().environment(library)
            } else {
                MacMenuBarPlayerContent()
            }
        }
        .frame(width: 300)
    }
}

private struct MacMenuBarPlayerContent: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.openWindow) private var openWindow

    @State private var dragFraction: Double?

    var body: some View {
        VStack(spacing: 12) {
            if let track = player.current {
                HStack(spacing: 12) {
                    ArtworkView(path: track.artworkPath, size: 120, cornerRadius: 6)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.headline)
                        Text(track.artistName ?? "")
                            .foregroundStyle(.secondary)
                        if let album = track.parentTitle {
                            Text(album)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                progress
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("Not Playing")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 8)
            }

            controls

            Divider()

            HStack {
                Button("Open Melodica") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("MiniPlayer") {
                    openWindow(id: MacScenes.miniPlayer)
                }
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .padding(14)
    }

    private var controls: some View {
        HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .help(Text("Shuffle"))
            .accessibilityLabel(Text("Shuffle"))
            .accessibilityValue(player.isShuffled ? Text("On") : Text("Off"))
            Spacer()
            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
            }
            .disabled(player.current == nil)
            .accessibilityLabel(Text("Previous"))
            Spacer()
            Button { player.togglePlayPause() } label: {
                PlayPauseGlyph(size: 26)
            }
            .disabled(player.current == nil)
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            Spacer()
            Button { player.next() } label: {
                Image(systemName: "forward.fill")
            }
            .disabled(!player.hasNext)
            .accessibilityLabel(Text("Next"))
            Spacer()
            Button { player.cycleRepeatMode() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            }
            .help(Text("Repeat"))
            .accessibilityLabel(Text("Repeat"))
        }
        .font(.system(size: 17, weight: .semibold))
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    /// Click or drag to seek, the times under it.
    private var progress: some View {
        let duration = player.duration
        let fraction = dragFraction ?? (duration > 0 ? min(max(player.elapsed / duration, 0), 1) : 0)
        return VStack(spacing: 3) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.12))
                    Capsule().fill(.primary.opacity(0.55))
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
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Position"))
        .accessibilityValue(Text(player.elapsed.minutesSeconds))
        .accessibilityAdjustableAction { direction in
            let step: TimeInterval = direction == .increment ? 10 : -10
            player.seek(to: min(max(player.elapsed + step, 0), duration))
        }
    }
}
#endif
