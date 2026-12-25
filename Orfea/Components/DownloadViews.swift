import SwiftUI
import PlexKit

/// Thin circular progress, like Apple Music's download ring.
struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle()
                .stroke(.secondary.opacity(0.3), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(progress, 0.03))
                .stroke(.tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: progress)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Downloading"))
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}

/// Small trailing mark on a track row: downloaded, or a progress ring while downloading.
struct DownloadIndicator: View {
    @Environment(DownloadManager.self) private var downloads
    let track: PlexMetadata

    var body: some View {
        switch downloads.state(of: track) {
        case .downloaded:
            Image(systemName: "arrow.down.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("Downloaded"))
        case .downloading(let progress):
            ProgressRing(progress: progress, lineWidth: 2)
                .frame(width: 13, height: 13)
        case nil:
            EmptyView()
        }
    }
}

/// The progress ring around a stop square: a tap stops the download.
struct StopDownloadButton: View {
    let progress: Double
    var size: CGFloat = 24
    /// The area to tap, if larger than the ring.
    var area: CGFloat?
    let stop: () -> Void

    var body: some View {
        Button(action: stop) {
            ProgressRing(progress: progress)
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.08)
                        .fill(.tint)
                        .frame(width: size * 0.32, height: size * 0.32)
                }
                .frame(width: size, height: size)
                .frame(width: area, height: area)
                .contentShape(.circle)
        }
        .accessibilityLabel(Text("Stop Download"))
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        .help(Text("Stop Download"))
    }
}

/// Download button for an album or playlist: download, progress (with stop), or downloaded
/// (with remove).
/// In a toolbar by default; with a `diameter` it's a round glass button for a page header.
struct DownloadToolbarButton: View {
    @Environment(DownloadManager.self) private var downloads
    let tracks: [PlexMetadata]
    var diameter: CGFloat?

    @State private var confirmsRemoval = false

    var body: some View {
        Group {
            switch downloads.state(of: tracks) {
            case nil:
                Button { downloads.download(tracks) } label: {
                    icon("Download", systemImage: "arrow.down")
                }
            case .downloading(let progress):
                StopDownloadButton(progress: progress, size: diameter.map { $0 * 0.54 } ?? 22, area: diameter) {
                    downloads.stop(tracks)
                }
            case .downloaded:
                Button { confirmsRemoval = true } label: {
                    icon("Remove Download", systemImage: "arrow.down.circle.fill")
                }
                .tint(diameter == nil ? .accentColor : nil)
            }
        }
        .modifier(RoundGlass(isRound: diameter != nil))
        .sensoryFeedback(.success, trigger: downloads.state(of: tracks) == .downloaded) { _, done in done }
        .confirmationDialog("Remove Download", isPresented: $confirmsRemoval, titleVisibility: .hidden) {
            Button("Remove Download", role: .destructive) { downloads.remove(tracks) }
        } message: {
            Text("The music stays on your server and can be downloaded again.")
        }
    }

    @ViewBuilder
    private func icon(_ title: LocalizedStringKey, systemImage: String) -> some View {
        if let diameter {
            Image(systemName: systemImage)
                .font(diameter < 40 ? .body.weight(.semibold) : .title3.weight(.semibold))
                .frame(width: diameter, height: diameter)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .contentShape(.circle)
                .accessibilityLabel(Text(title))
        } else {
            Label(title, systemImage: systemImage)
        }
    }
}

private struct RoundGlass: ViewModifier {
    let isRound: Bool

    func body(content: Content) -> some View {
        if isRound {
            content
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
        }
    }
}
