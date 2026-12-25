import SwiftUI
import PlexKit
import Translation

/// The current song's timed lyrics, with an on-device translation under each line on
/// request. Loads them itself (the library caches them), so the player and the Mac's
/// side panel show the same thing.
struct LyricsPanel: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library: Library?

    /// Fill of the translate button when it's on: the player's colour.
    var accent: Color = .accentColor
    /// In the Mac's side panel: a header of its own, smaller type.
    var isCompact = false
    /// Larger type, the translate button at the top right: the iPad's wide player.
    var sizeScale: CGFloat = 1
    var toolsOnTop = false

    /// nil while loading, `.some(nil)` when the song has none.
    @State private var lyrics: Lyrics??
    /// The server has them but failed to send them: worth another try.
    @State private var isUndelivered = false
    /// How to translate the lyrics when they aren't in the user's language (nil: nothing
    /// to translate).
    @State private var possible: TranslationSession.Configuration?
    @State private var translations: [Int: String] = [:]
    @State private var translationConfig: TranslationSession.Configuration?
    /// Remembered between songs and launches.
    @AppStorage("lyrics.translate") private var translates = false

    var body: some View {
        VStack(spacing: 0) {
            if isCompact {
                MacPanelHeader(title: "Lyrics", subtitle: player.current.map { Text($0.title) }) {
                    if possible != nil {
                        Button {
                            withAnimation(.easeOut(duration: 0.3)) { translates.toggle() }
                        } label: {
                            Image(systemName: "translate").macPanelButton(isOn: translates)
                        }
                        .buttonStyle(.plain)
                        .help(Text("Translate Lyrics"))
                        .accessibilityLabel(Text("Translate Lyrics"))
                        .accessibilityAddTraits(translates ? .isSelected : [])
                    }
                }
            }
            content
        }
        .frame(maxHeight: .infinity)
        .task(id: player.current?.ratingKey) { await load() }
        .onChange(of: translates) { _, _ in requestTranslationIfNeeded() }
        .translationTask(translationConfig) { session in await translate(with: session) }
    }

    private var content: some View {
        ZStack(alignment: .bottomLeading) {
            switch lyrics {
            case .some(.some(let lyrics)):
                LyricsView(
                    lyrics: lyrics,
                    elapsed: player.elapsed,
                    translations: translates ? translations : nil,
                    isCompact: isCompact,
                    sizeScale: sizeScale
                ) { player.seek(to: $0) }
                // Lines stop short of the button beside them.
                .padding(.trailing, toolsOnTop && possible != nil ? 64 : 0)
            case .some(.none):
                VStack(spacing: 12) {
                    Text(isUndelivered ? "The server isn't sending the lyrics right now" : "No lyrics for this song")
                        .font(isCompact ? .subheadline : .title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                    if isUndelivered {
                        Button("Try Again") { Task { await load() } }
                            .buttonStyle(.plain)
                            .font(isCompact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .none:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if possible != nil, !isCompact, !toolsOnTop {
                translateButton
                    .padding(.bottom, 4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if possible != nil, !isCompact, toolsOnTop {
                translateButton
                    .padding(.top, 20)
            }
        }
    }

    /// Shows or hides the translation under each line.
    private var translateButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.3)) { translates.toggle() }
        } label: {
            Image(systemName: "translate")
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .foregroundStyle(translates ? AnyShapeStyle(accent) : AnyShapeStyle(.primary))
                .background {
                    Circle().fill(translates ? AnyShapeStyle(.primary.opacity(0.85)) : AnyShapeStyle(.primary.opacity(0.16)))
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Translate Lyrics"))
        .accessibilityAddTraits(translates ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: translates)
    }

    private func load() async {
        lyrics = nil
        possible = nil
        translations = [:]
        guard let track = player.current, let library else {
            lyrics = .some(nil)
            return
        }
        let loaded = await library.lyrics(for: track)
        guard track.ratingKey == player.current?.ratingKey else { return }
        isUndelivered = library.undeliveredLyrics.contains(track.ratingKey)
        withAnimation(.easeOut(duration: 0.25)) { lyrics = .some(loaded) }
        if let loaded {
            await showKept(for: track.ratingKey, loaded)
            let found = await TranslationSupport.configuration(for: text(of: loaded))
            guard track.ratingKey == player.current?.ratingKey else { return }
            possible = found
            requestTranslationIfNeeded()
        }
    }

    /// Starts a translation when it's wanted and possible. Also when this song's is
    /// already made: the next one's may not be.
    private func requestTranslationIfNeeded() {
        guard translates, let possible else { return }
        translationConfig = possible.restarting(translationConfig)
    }

    private func translate(with session: TranslationSession) async {
        guard let library, let track = player.current, case let .some(.some(lyrics)) = lyrics else { return }
        let key = track.ratingKey
        // From the line being sung on, then the ones already gone.
        let start = lyrics.lineIndex(at: player.elapsed) ?? 0
        let ordered = lyrics.lines[start...] + lyrics.lines[..<start]
        do {
            try await library.translate(ordered.map(\.text), of: key, with: session) { text, translation in
                guard key == player.current?.ratingKey else { return }
                // Those above wait for the end: they'd push the line being sung down.
                let now = lyrics.lineIndex(at: player.elapsed) ?? 0
                let ids = lyrics.lines[now...].filter { $0.text == text }.map(\.id)
                guard !ids.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    for id in ids { translations[id] = translation }
                }
            }
        } catch {
            guard !Task.isCancelled, key == player.current?.ratingKey, TranslationSupport.refused(translationConfig) else { return }
            possible = await TranslationSupport.configuration(for: text(of: lyrics))
            requestTranslationIfNeeded()
            return
        }
        guard !Task.isCancelled, key == player.current?.ratingKey else { return }
        await showKept(for: key, lyrics)
        await prepareNext(with: session)
    }

    /// Translates the next song ahead, so its lines are there from the first one.
    private func prepareNext(with session: TranslationSession) async {
        guard let library, let next = player.upNext.first?.track,
              let lyrics = await library.lyrics(for: next), !Task.isCancelled,
              let needed = await TranslationSupport.configuration(for: text(of: lyrics)),
              // The session only knows the current song's language.
              needed.source == translationConfig?.source, !Task.isCancelled else { return }
        try? await library.translate(lyrics.lines.map(\.text), of: next.ratingKey, with: session)
    }

    private func showKept(for key: String, _ lyrics: Lyrics) async {
        guard let kept = await library?.keptTranslations(of: key), !kept.isEmpty, key == player.current?.ratingKey else { return }
        let shown = Dictionary(uniqueKeysWithValues: lyrics.lines.compactMap { line in kept[line.text].map { (line.id, $0) } })
        guard shown != translations else { return }
        withAnimation(.easeOut(duration: 0.3)) { translations = shown }
    }

    private func text(of lyrics: Lyrics) -> String {
        lyrics.lines.map(\.text).joined(separator: "\n")
    }
}
