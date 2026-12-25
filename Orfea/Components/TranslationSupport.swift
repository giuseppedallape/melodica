import Foundation
import NaturalLanguage
import SwiftUI
import Translation
import PlexKit

/// On-device translation (Apple's Translation framework, the engine of the Translate
/// app) into the iPhone's language. Nothing leaves the device.
enum TranslationSupport {
    static var target: Locale.Language { Locale.current.language }

    /// The fast models' languages weren't downloaded when asked: don't ask at every song.
    private static var fastRefused = false

    /// How to translate `text` when it isn't in the user's own language and the system
    /// can; nil means "nothing to translate".
    ///
    /// Asks for the fast models: left to itself the system picks Apple Intelligence's,
    /// more fluent but much too slow for lyrics being sung.
    static func configuration(for text: String) async -> TranslationSession.Configuration? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage, dominant != .undetermined else { return nil }
        let source = Locale.Language(identifier: dominant.rawValue)
        let target = target
        guard source.languageCode != target.languageCode else { return nil }
        guard #available(iOS 26.4, macOS 26.4, *) else {
            let status = await LanguageAvailability().status(from: source, to: target)
            return status == .unsupported ? nil : .init(source: source, target: target)
        }
        let fast = await LanguageAvailability(preferredStrategy: .lowLatency).status(from: source, to: target)
        if fast == .installed || (fast == .supported && !fastRefused) {
            return .init(source: source, target: target, preferredStrategy: .lowLatency)
        }
        let fluent = await LanguageAvailability(preferredStrategy: .highFidelity).status(from: source, to: target)
        if fluent == .installed || (fluent == .supported && fast == .unsupported) {
            return .init(source: source, target: target, preferredStrategy: .highFidelity)
        }
        return fast == .unsupported ? nil : .init(source: source, target: target, preferredStrategy: .lowLatency)
    }

    /// Called when a translation failed; true when it's worth asking for a configuration
    /// again, as another one may do.
    static func refused(_ configuration: TranslationSession.Configuration?) -> Bool {
        guard #available(iOS 26.4, macOS 26.4, *), configuration?.preferredStrategy == .lowLatency, !fastRefused else { return false }
        fastRefused = true
        return true
    }

    /// Translates the texts in order, handing over each one as soon as it's ready.
    nonisolated fileprivate static func translate(
        _ texts: [String],
        with session: TranslationSession,
        onEach: @MainActor (_ text: String, _ translation: String) -> Void
    ) async throws {
        // TranslationSession isn't marked Sendable, but it's made to be used from the
        // translationTask closure that hands it over, which is exactly what happens here.
        nonisolated(unsafe) let session = session
        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
        for try await response in session.translate(batch: requests) {
            guard let index = response.clientIdentifier.flatMap(Int.init), texts.indices.contains(index) else { continue }
            await onEach(texts[index], response.targetText)
        }
    }
}

extension TranslationSession.Configuration {
    /// This one, made to run again if it's what `old` already did.
    func restarting(_ old: Self?) -> Self {
        guard var old, old.source == source, old.target == target else { return self }
        if #available(iOS 26.4, macOS 26.4, *), old.preferredStrategy != preferredStrategy { return self }
        old.invalidate()
        return old
    }
}

extension Library {
    /// The translations already made for `key`, by original text.
    func keptTranslations(of key: String) async -> [String: String] {
        if let made = translations[key] { return made }
        let kept = await lyricsStore.readTranslations(of: key, into: TranslationSupport.target.minimalIdentifier)
        // Another reader or a translation may have got there first.
        if translations[key] == nil, !kept.isEmpty { translations[key] = kept }
        return translations[key] ?? [:]
    }

    /// Translates what's missing for `key`, each different text once and in order, and
    /// keeps it: even when stopped halfway, the next time goes on from there.
    func translate(
        _ texts: [String],
        of key: String,
        with session: TranslationSession,
        onEach: @MainActor (_ text: String, _ translation: String) -> Void = { _, _ in }
    ) async throws {
        var seen = Set(await keptTranslations(of: key).keys)
        let missing = texts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert($0).inserted }
        guard !missing.isEmpty else { return }
        let result: Result<Void, any Error>
        do {
            try await TranslationSupport.translate(missing, with: session) { text, translation in
                translations[key, default: [:]][text] = translation
                onEach(text, translation)
            }
            result = .success(())
        } catch {
            result = .failure(error)
        }
        if let made = translations[key] {
            await lyricsStore.writeTranslations(made, of: key, into: TranslationSupport.target.minimalIdentifier)
        }
        try result.get()
    }

    /// Lyrics by track: the copy kept on disk at once when there is one, otherwise the
    /// server's, kept from then on. Asked to the server once per session.
    func lyrics(for track: PlexMetadata) async -> Lyrics? {
        let key = track.ratingKey
        if let cached = lyricsCache[key] { return cached }
        if noLyrics.contains(key) { return nil }
        if let kept = await lyricsStore.read(for: track) {
            lyricsCache[key] = kept
            // A corrected version on the server replaces it, for the next time.
            Task {
                guard let fresh = try? await server.lyrics(for: track), fresh != kept else { return }
                await lyricsStore.write(fresh, for: track)
            }
            return kept
        }
        do {
            let lyrics = try await server.lyrics(for: track)
            undeliveredLyrics.remove(key)
            if let lyrics {
                lyricsCache[key] = lyrics
                await lyricsStore.write(lyrics, for: track)
            } else {
                noLyrics.insert(key)
            }
            return lyrics
        } catch {
            // Not remembered: the server may have them a moment later.
            if !Task.isCancelled { undeliveredLyrics.insert(key) }
            return nil
        }
    }
}
