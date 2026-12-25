import SwiftUI
import PlexKit

/// Lives in the tab bar accessory on iPhone/iPad (like Apple Music) and in a glass bar on Mac.
struct MiniPlayerView: View {
    @Environment(PlayerModel.self) private var player
    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    #endif

    let expand: () -> Void

    private var isCompact: Bool {
        #if os(iOS)
        placement == .inline
        #else
        false
        #endif
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let track = player.current {
                    ArtworkView(path: track.artworkPath, size: 40, cornerRadius: 6, showsBorder: false)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.fill.tertiary)
                        .overlay { Image(systemName: "music.note").foregroundStyle(.tertiary) }
                }
            }
            .frame(width: isCompact ? 28 : 36, height: isCompact ? 28 : 36)

            VStack(alignment: .leading, spacing: 0) {
                Text(player.current?.title ?? String(localized: "Not Playing"))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .accessibilityIdentifier("miniPlayer.title")
                if !isCompact, let artist = player.current?.artistName {
                    Text(artist)
                        .font(.caption)
                        .foregroundStyle(Color.miniPlayerSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Button {
                player.togglePlayPause()
            } label: {
                PlayPauseGlyph(size: 20)
                    .frame(width: 32, height: 32)
            }
            .disabled(player.current == nil)
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))

            if !isCompact {
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .foregroundStyle(player.hasNext ? Color.primary : .miniPlayerDisabled)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(UndimmedButtonStyle())
                .disabled(!player.hasNext)
                .accessibilityLabel(Text("Next"))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        // The bar's height is the system's: larger text would be cut off.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(.rect)
        .onTapGesture {
            if player.current != nil { expand() }
        }
    }
}

/// Opaque greys. While the big player closes, the system shows a copy of this bar that
/// doesn't draw translucent colors as the glass does, so `.secondary` and the dimming of a
/// disabled button would change at the end, when the real bar takes over. The dark ones are
/// bright enough for the glass over an album's colours too.
private extension Color {
    #if os(iOS)
    static let miniPlayerSecondary = grey(light: 0.42, dark: 0.8)
    static let miniPlayerDisabled = grey(light: 0.62, dark: 0.62)

    private static func grey(light: CGFloat, dark: CGFloat) -> Color {
        Color(uiColor: UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? dark : light, alpha: 1) })
    }
    #else
    static let miniPlayerSecondary = Color.secondary
    static let miniPlayerDisabled = Color.secondary.opacity(0.5)
    #endif
}

/// `.plain` without its own dimming when disabled: the label has its color for that.
private struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .contentShape(.rect)
    }
}
