import SwiftUI
import PlexKit
import WatchKit

/// Melodica's own Now Playing: the cover's colour behind, the song, its progress, the
/// controls, and the system volume on the Digital Crown.
struct WatchNowPlayingView: View {
    @Environment(PlayerController.self) private var player
    @State private var showsQueue = false
    @State private var showsTargets = false

    var body: some View {
        Group {
            if let track = player.current {
                VStack(spacing: 0) {
                    header(track)
                    progress(track)
                        .padding(.top, 6)
                    Spacer(minLength: 4)
                    controls
                    Spacer(minLength: 4)
                    footer
                }
                .padding(.horizontal, 4)
                .artworkBackground(track.artworkPath)
            } else {
                ContentUnavailableView("Not Playing", systemImage: "music.note")
            }
        }
        .sheet(isPresented: $showsQueue) {
            WatchQueueView()
        }
        .sheet(isPresented: $showsTargets) {
            PlaybackTargetPicker()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsTargets = true } label: {
                    Image(systemName: player.isOnPhone ? "iphone" : "applewatch")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(Text("Play On"))
                .accessibilityValue(player.isOnPhone ? Text("iPhone") : Text("Apple Watch"))
            }
        }
        .overlay(alignment: .bottom) {
            if let failure = player.failure {
                Text(failure)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(8)
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: 12))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.default, value: player.failure)
        .onAppear { player.refresh() }
    }

    private func header(_ track: PlexMetadata) -> some View {
        HStack(spacing: 8) {
            WatchArtwork(path: track.artworkPath, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.headline)
                    .lineLimit(1)
                if let artist = track.artistName {
                    Text(artist)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func progress(_ track: PlexMetadata) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let total = track.durationSeconds ?? 0
            let elapsed = min(player.position(), total)
            VStack(spacing: 3) {
                ProgressBar(fraction: total > 0 ? elapsed / total : 0)
                HStack {
                    Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond))
                    Spacer()
                    Text("-") + Text(Duration.seconds(max(total - elapsed, 0)), format: .time(pattern: .minuteSecond))
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Previous"))
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Next"))
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack {
            Button { showsQueue = true } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel(Text("Up Next"))
            Spacer()
            // The Crown turns the iPhone's volume while it plays.
            SystemVolumeControl(onPhone: player.isOnPhone)
                .id(player.isOnPhone)
                .frame(width: 32, height: 32)
            Spacer()
            Button { player.shuffleUpNext() } label: {
                Image(systemName: "shuffle")
            }
            .accessibilityLabel(Text("Shuffle"))
        }
        .buttonStyle(.plain)
        .font(.body)
        .padding(.horizontal, 10)
        .padding(.bottom, 2)
    }
}

/// A thin bar, like the Music app's.
private struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
        }
        .frame(height: 4)
        .animation(.linear(duration: 1), value: fraction)
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

/// iPhone or Apple Watch: where the music plays.
struct PlaybackTargetPicker: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                row(.iPhone, title: "iPhone", systemImage: "iphone",
                    detail: player.isPhoneReachable ? nil : String(localized: "Not in reach"))
                    .disabled(!player.isPhoneReachable)
                row(.watch, title: "Apple Watch", systemImage: "applewatch", detail: nil)
            } footer: {
                Text("Downloaded music always plays on the Watch.")
            }
        }
        .navigationTitle("Play On")
    }

    private func row(_ target: PlaybackTarget, title: LocalizedStringKey, systemImage: String, detail: String?) -> some View {
        Button {
            player.target = target
            dismiss()
        } label: {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                        if let detail {
                            Text(detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: systemImage)
                }
                Spacer()
                if player.target == target {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityLabel(Text("Selected"))
                }
            }
        }
    }
}

/// The queue: what played, what's on, what's next. A tap jumps there.
struct WatchQueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                    Button {
                        player.jump(to: index)
                        dismiss()
                    } label: {
                        HStack(spacing: 8) {
                            WatchArtwork(path: track.artworkPath, size: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(track.title)
                                    .lineLimit(1)
                                    .foregroundStyle(index == player.index ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                                if let artist = track.artistName {
                                    Text(artist)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .opacity(index < (player.index ?? 0) ? 0.5 : 1)
                    }
                    .id(index)
                }
            }
            .navigationTitle("Up Next")
            .onAppear { proxy.scrollTo(player.index ?? 0, anchor: .top) }
        }
    }
}

/// The system volume (the one the Digital Crown turns in the Music app).
struct SystemVolumeControl: WKInterfaceObjectRepresentable {
    var onPhone = false

    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        let control = WKInterfaceVolumeControl(origin: onPhone ? .companion : .local)
        control.setTintColor(.white)
        // The Crown turns the volume as soon as the screen is up.
        DispatchQueue.main.async { control.focus() }
        return control
    }

    func updateWKInterfaceObject(_ control: WKInterfaceVolumeControl, context: Context) {}
}

// MARK: - Artwork colour

extension View {
    /// The navigation background tinted with the cover's colour, like the Music app.
    func artworkBackground(_ path: String?) -> some View {
        modifier(ArtworkBackground(path: path))
    }
}

private struct ArtworkBackground: ViewModifier {
    @Environment(WatchModel.self) private var model
    let path: String?
    @State private var color: Color?

    func body(content: Content) -> some View {
        content
            .containerBackground((color ?? .gray.opacity(0.4)).gradient, for: .navigation)
            .animation(.easeInOut(duration: 0.4), value: color)
            .task(id: path) {
                guard let path else {
                    color = nil
                    return
                }
                let pixels = ArtworkCache.pixels(for: 40)
                var image = ArtworkCache.shared.cached(path, pixels: pixels)
                if image == nil {
                    image = await ArtworkCache.shared.image(for: path, pixels: pixels, server: model.server)
                }
                color = image.flatMap(ArtworkColor.background(of:))
            }
    }
}
