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
    /// The lyrics' language when it isn't the user's (nil: nothing to translate).
    @State private var language: Locale.Language?
    @State private var translations: [Int: String] = [:]
    @State private var translationConfig: TranslationSession.Configuration?
    /// Remembered between songs and launches.
    @AppStorage("lyrics.translate") private var translates = false

    var body: some View {
        VStack(spacing: 0) {
            if isCompact {
                MacPanelHeader(title: "Lyrics", subtitle: player.current.map { Text($0.title) }) {
                    if language != nil {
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
        .translationTask(translationConfig) { session in
            let key = player.current?.ratingKey
            guard case let .some(.some(lyrics)) = lyrics else { return }
            let pieces = Dictionary(uniqueKeysWithValues: lyrics.lines.map { ($0.id, $0.text) })
            let translated = await TranslationSupport.translate(pieces, with: session)
            guard key == player.current?.ratingKey, !translated.isEmpty else { return }
            if let key { library?.translations[key] = translated }
            withAnimation(.easeOut(duration: 0.3)) { translations = translated }
        }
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
                .padding(.trailing, toolsOnTop && language != nil ? 64 : 0)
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

            if language != nil, !isCompact, !toolsOnTop {
                translateButton
                    .padding(.bottom, 4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if language != nil, !isCompact, toolsOnTop {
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
        language = nil
        translations = [:]
        guard let track = player.current, let library else {
            lyrics = .some(nil)
            return
        }
        let loaded = await library.lyrics(for: track)
        guard track.ratingKey == player.current?.ratingKey else { return }
        isUndelivered = library.undeliveredLyrics.contains(track.ratingKey)
        withAnimation(.easeOut(duration: 0.25)) { lyrics = .some(loaded) }
        if let cached = library.translations[track.ratingKey] { translations = cached }
        if let loaded {
            let text = loaded.lines.map(\.text).joined(separator: "\n")
            language = await TranslationSupport.sourceLanguage(of: text)
            requestTranslationIfNeeded()
        }
    }

    /// Starts a translation when it's wanted, possible, and not done yet for this song.
    private func requestTranslationIfNeeded() {
        guard translates, let language, translations.isEmpty else { return }
        if translationConfig?.source == language {
            translationConfig?.invalidate()
        } else {
            translationConfig = .init(source: language, target: TranslationSupport.target)
        }
    }
}
