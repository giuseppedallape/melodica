import SwiftUI
import PlexKit

/// Lyrics in the player, Apple Music style.
///
/// Timed lyrics follow the song: the line being sung is bright, the others dim and
/// softly blurred, and the view glides to keep it near the top. Tap a line to jump
/// there. Scrolling by hand sharpens everything and pauses the following for a moment.
/// Plain lyrics are just text to scroll.
struct LyricsView: View {
    let lyrics: Lyrics
    let elapsed: TimeInterval
    /// Line translations, shown under each line; nil hides them.
    let translations: [Int: String]?
    /// In a narrow panel: smaller type, and no blur.
    var isCompact = false
    /// Larger type on a large screen: the iPad's wide player.
    var sizeScale: CGFloat = 1
    let onSeek: (TimeInterval) -> Void

    /// Optional: the lyrics' size comes from Settings ▸ Personalization when there.
    @Environment(AppSettings.self) private var settings: AppSettings?

    @State private var userScrolling = false
    @State private var resumeTask: Task<Void, Never>?

    /// A touch ahead, so a line lights up as it starts rather than after.
    private var current: Int? { lyrics.lineIndex(at: elapsed + 0.3) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                let current = current
                VStack(alignment: .leading, spacing: lyrics.isTimed ? (isCompact ? 16 : 26) : (isCompact ? 8 : 12)) {
                    ForEach(lyrics.lines) { line in
                        let distance = lyrics.isTimed ? abs(line.id - (current ?? -1)) : 0
                        LyricsLine(
                            line: line,
                            translation: translations?[line.id],
                            isTimed: lyrics.isTimed,
                            isCurrent: line.id == current,
                            // Past the strongest blur all lines look the same.
                            distance: min(distance, 4),
                            isScrolling: userScrolling,
                            isCompact: isCompact,
                            scale: (settings?.look.lyricsSize.scale ?? 1) * sizeScale
                        )
                        .equatable()
                        .onTapGesture {
                            if let time = line.time { onSeek(time) }
                        }
                        .id(line.id)
                    }
                    if let credits = lyrics.credits {
                        Text(credits)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, isCompact ? 22 : 28)
                .padding(.bottom, 260)
            }
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .interacting, .decelerating:
                    resumeTask?.cancel()
                    if !userScrolling { withAnimation(.easeOut(duration: 0.25)) { userScrolling = true } }
                case .idle where userScrolling:
                    resumeTask = Task {
                        try? await Task.sleep(for: .seconds(3))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.4)) { userScrolling = false }
                    }
                default:
                    break
                }
            }
            .onChange(of: current) { _, index in follow(index, proxy: proxy) }
            // Translations above the current line move it.
            .onChange(of: translations) { _, _ in follow(current, proxy: proxy) }
            .onChange(of: userScrolling) { _, scrolling in
                if !scrolling { follow(current, proxy: proxy) }
            }
            .onAppear { follow(current, proxy: proxy, animated: false) }
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.08),
                    .init(color: .black, location: 0.82),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private func follow(_ index: Int?, proxy: ScrollViewProxy, animated: Bool = true) {
        guard lyrics.isTimed, !userScrolling else { return }
        let target = index ?? lyrics.lines.first?.id
        guard let target else { return }
        withAnimation(animated ? .spring(duration: 0.8, bounce: 0.08) : nil) {
            proxy.scrollTo(target, anchor: UnitPoint(x: 0, y: 0.18))
        }
    }
}

/// One line. Compared before drawing: the song's time changes several times a second,
/// the lines only when another one is sung.
private struct LyricsLine: View, Equatable {
    let line: Lyrics.Line
    let translation: String?
    let isTimed: Bool
    let isCurrent: Bool
    let distance: Int
    let isScrolling: Bool
    let isCompact: Bool
    let scale: CGFloat

    private var size: CGFloat {
        if isCompact { return (isTimed ? 19 : 14.5) * scale }
        return (isTimed ? 30 : 22) * scale
    }

    private var translationSize: CGFloat {
        if isCompact { return (isTimed ? 13.5 : 12.5) * max(scale, 0.85) }
        return (isTimed ? 19 : 17) * max(scale, 0.85)
    }

    var body: some View {
        let sharp = !isTimed || isCurrent || isScrolling || isCompact
        VStack(alignment: .leading, spacing: isCompact ? 3 : 6) {
            if line.text.isEmpty {
                // Instrumental pause.
                Image(systemName: "ellipsis")
                    .font(.system(size: size * 0.93, weight: .heavy))
                    .symbolEffect(.variableColor.iterative, isActive: isCurrent)
                    .padding(.vertical, 4)
            } else {
                Text(line.text)
                    .font(.system(size: size, weight: isCompact && !isTimed ? .medium : .bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let translation {
                Text(translation)
                    .font(.system(size: translationSize, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .multilineTextAlignment(.leading)
        .opacity(!isTimed || isCurrent ? 1 : (isScrolling ? 0.65 : (isCompact ? 0.45 : 0.32)))
        .blur(radius: sharp ? 0 : min(Double(distance) * 0.7, 2.5))
        .scaleEffect(!isTimed || isCurrent ? 1 : 0.97, anchor: .leading)
        .animation(.easeOut(duration: 0.45), value: isCurrent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityAddTraits(line.time == nil ? [] : .isButton)
    }
}
