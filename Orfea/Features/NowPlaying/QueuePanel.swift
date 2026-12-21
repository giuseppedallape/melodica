import SwiftUI
import PlexKit

/// "Up Next" inside Now Playing: shuffle/repeat capsules, then the upcoming tracks.
/// Long-press and drag to reorder, swipe to remove, tap to play. Scrolling the list
/// sets `isExpanded`, and the player hands it the whole screen.
struct QueuePanel: View {
    @Environment(PlayerModel.self) private var player
    @Binding var isExpanded: Bool
    /// In the side panel of the Mac's window (the iPad's too): its header.
    var isCompact = false
    @Environment(\.isDesktop) private var isDesktop

    var body: some View {
        let upNext = player.upNext
        VStack(alignment: .leading, spacing: isCompact ? 8 : 14) {
            // In the Mac's window, Shuffle and Repeat are always beside the transport (the
            // bar or Now Playing): here they'd only repeat them.
            #if os(iOS)
            if !isDesktop { toggles }
            #endif
            if isCompact {
                MacPanelHeader(title: "Up Next", subtitle: upNext.isEmpty ? nil : summary) {
                    if !upNext.isEmpty {
                        Button { withAnimation { player.clearUpNext() } } label: {
                            Image(systemName: "trash").macPanelButton()
                        }
                        .buttonStyle(.plain)
                        .help(Text("Clear"))
                        .accessibilityLabel(Text("Clear"))
                    }
                }
            } else {
                header(isEmpty: upNext.isEmpty)
            }

            List {
                ForEach(upNext) { entry in
                    row(entry, index: upNext.firstIndex { $0.id == entry.id } ?? 0)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: isCompact ? 2 : 6, leading: 0, bottom: isCompact ? 2 : 6, trailing: 0))
                    .listRowSeparatorTint(.primary.opacity(0.12))
                    .listRowSeparator(isCompact ? .hidden : .automatic)
                }
                .onMove { player.moveUpNext(fromOffsets: $0, toOffset: $1) }
                .onDelete { player.removeUpNext(atOffsets: $0) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            // The list's and the rows' own margins: the covers line up with the title.
            .padding(.horizontal, isCompact ? -14 : 0)
            // Bounces even when the queue fits, so a pull down can bring the controls back.
            .scrollBounceBehavior(.always, axes: .vertical)
            // Scrolling up expands the queue, scrolling back to the top brings the controls
            // back. While expanded, room at the end keeps even a short queue scrollable
            // (otherwise it would fit, jump to the top and collapse at once).
            .contentMargins(.bottom, isExpanded ? 360 : 0, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                if !isExpanded, offset > 20 {
                    isExpanded = true
                } else if isExpanded, offset <= 0 {
                    isExpanded = false
                }
            }
            .overlay {
                if upNext.isEmpty {
                    Text(player.repeatMode == .off ? "Nothing Up Next" : "The queue will repeat")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.03),
                    .init(color: .black, location: 0.95),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    /// A click plays it, as a song's row everywhere else in the app; on the Mac drag to
    /// reorder, the × on hover or the context menu to take it out.
    @ViewBuilder
    private func row(_ entry: QueueEntry, index: Int) -> some View {
        #if os(macOS)
        MacQueueRow(track: entry.track) {
            withAnimation { player.removeUpNext(atOffsets: IndexSet(integer: index)) }
        }
        .onTapGesture { player.jump(to: entry.id) }
        .contextMenu {
            Button("Play Now", systemImage: "play") { player.jump(to: entry.id) }
            Button("Move to Top", systemImage: "arrow.up.to.line") {
                withAnimation { player.moveUpNext(fromOffsets: IndexSet(integer: index), toOffset: 0) }
            }
            .disabled(index == 0)
            Divider()
            Button("Remove from Up Next", systemImage: "minus.circle", role: .destructive) {
                withAnimation { player.removeUpNext(atOffsets: IndexSet(integer: index)) }
            }
        }
        #else
        Button { player.jump(to: entry.id) } label: {
            QueueRow(track: entry.track)
        }
        .buttonStyle(.plain)
        #endif
    }

    /// Wide capsules, like Apple Music's row above the queue.
    private var toggles: some View {
        HStack(spacing: 12) {
            QueueToggle(isOn: player.isShuffled, systemImage: "shuffle") {
                withAnimation(.snappy) { player.toggleShuffle() }
            }
            .accessibilityLabel(Text("Shuffle"))
            .accessibilityValue(player.isShuffled ? Text("On") : Text("Off"))

            QueueToggle(isOn: player.repeatMode != .off, systemImage: player.repeatMode.systemImage) {
                player.cycleRepeatMode()
            }
            .accessibilityLabel(Text(player.repeatMode.label))
        }
    }

    /// How many songs and how long, rounded to the minute (hours and minutes past an hour).
    private var summary: Text {
        let upNext = player.upNext
        let seconds = (upNext.compactMap(\.track.durationSeconds).reduce(0, +) / 60).rounded() * 60
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return Text("\(upNext.count) songs, \(length)")
    }

    private func header(isEmpty: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Up Next")
                    .font(.title3.bold())
                if !isEmpty {
                    summary
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !isEmpty {
                Button("Clear") {
                    withAnimation { player.clearUpNext() }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// Capsule toggle, filled when on (Apple Music's shuffle/repeat buttons).
private struct QueueToggle: View {
    let isOn: Bool
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(isOn ? AnyShapeStyle(.black.opacity(0.75)) : AnyShapeStyle(.primary))
                .background {
                    Capsule()
                        .fill(isOn ? AnyShapeStyle(.primary.opacity(0.8)) : AnyShapeStyle(.primary.opacity(0.14)))
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .animation(.snappy, value: isOn)
    }
}

private struct QueueRow: View {
    let track: PlexMetadata

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(path: track.artworkPath, size: 44, cornerRadius: 5)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .lineLimit(1)
                if let artist = track.artistName {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}

#if os(macOS)
/// A song of Up Next on the Mac: the × to take it out shows on hover, where the iPhone
/// has the drag handle.
private struct MacQueueRow: View {
    let track: PlexMetadata
    let remove: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(path: track.artworkPath, size: 80, cornerRadius: 4)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .lineLimit(1)
                if let artist = track.artistName {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if isHovered {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(Text("Remove from Up Next"))
                .accessibilityLabel(Text("Remove from Up Next"))
                .transition(.opacity)
            } else if let duration = track.durationSeconds {
                Text(duration.minutesSeconds)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.primary.opacity(isHovered ? 0.07 : 0), in: .rect(cornerRadius: 6))
        .contentShape(.rect)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Remove from Up Next"), remove)
    }
}
#endif
