import Foundation

/// What someone asked a voice assistant to play: "play Off the Wall by Michael Jackson".
public struct PlayRequest: Sendable, Equatable {
    public enum Kind: Sendable { case any, song, album, artist, playlist }

    public var kind: Kind
    /// The song, album or playlist's name; for an artist, the artist's.
    public var name: String?
    public var artist: String?
    /// The album a song is on, when it was said.
    public var album: String?

    public init(kind: Kind = .any, name: String? = nil, artist: String? = nil, album: String? = nil) {
        self.kind = kind
        self.name = name?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        self.artist = artist?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        self.album = album?.trimmingCharacters(in: .whitespaces).nilIfEmpty
    }
}

/// When a name is both an album and a song ("Off the Wall", "Thriller"), which one plays.
public enum PlayPreference: String, Sendable, CaseIterable {
    case album, song, ask
}

/// Picks what to play for a `PlayRequest` among search results, the way a person would:
/// the exact title before a near one, the artist that was named, the studio recording
/// before a live one, the original album before a greatest hits.
public enum PlayRequestMatcher {
    public struct Options: Sendable {
        public var preference: PlayPreference
        /// Live, demo, remix, karaoke and instrumental versions only when asked for.
        public var avoidsAlternateVersions: Bool

        public init(preference: PlayPreference = .album, avoidsAlternateVersions: Bool = true) {
            self.preference = preference
            self.avoidsAlternateVersions = avoidsAlternateVersions
        }
    }

    public struct Candidate: Sendable {
        public let item: PlexMetadata
        public let score: Double
    }

    /// Best first; empty when nothing fits. With `.ask`, more than one when an album and a
    /// song share the title: then the caller asks which.
    public static func choices(
        for request: PlayRequest, among items: [PlexMetadata], options: Options = .init()
    ) -> [PlexMetadata] {
        let ranked = rank(request, items, options)
        guard let best = ranked.first else { return [] }
        if options.preference == .ask, request.kind == .any, best.item.kind == .album || best.item.kind == .track {
            let other: PlexMetadataKind = best.item.kind == .album ? .track : .album
            if let rival = ranked.first(where: { $0.item.kind == other }), rival.score >= best.score - 0.25,
               titleScore(request.name, rival.item.title) >= 2.5 {
                return [best.item, rival.item]
            }
        }
        return [best.item]
    }

    /// Every fitting item with its score, best first.
    public static func rank(_ request: PlayRequest, _ items: [PlexMetadata], _ options: Options = .init()) -> [Candidate] {
        var seen = Set<String>()
        let ranked = items.compactMap { item -> Candidate? in
            guard seen.insert("\(item.type)/\(item.ratingKey)").inserted else { return nil }
            return score(item, request, options).map { Candidate(item: item, score: $0) }
        }
        return ranked.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            // The original before a later reissue or compilation, then the most played.
            let ya = a.item.parentYear ?? a.item.year ?? .max, yb = b.item.parentYear ?? b.item.year ?? .max
            if ya != yb { return ya < yb }
            return (a.item.viewCount ?? 0) > (b.item.viewCount ?? 0)
        }
    }

    private static func score(_ item: PlexMetadata, _ request: PlayRequest, _ options: Options) -> Double? {
        guard let kind = item.kind else { return nil }
        switch (request.kind, kind) {
        case (.any, _), (.song, .track), (.album, .album), (.artist, .artist), (.playlist, .playlist): break
        default: return nil
        }

        // Only an artist was said: "play Michael Jackson".
        let name = request.name ?? (request.kind == .album ? request.album : nil)
        guard let name else {
            guard kind == .artist, let artist = request.artist else { return nil }
            let s = titleScore(artist, item.title)
            return s >= 2.5 ? s : nil
        }

        var score = titleScore(name, item.title)
        guard score > 0 else { return nil }

        if let artist = request.artist {
            switch kind {
            case .artist:
                // "Play Michael Jackson by Michael Jackson": Siri can say both.
                if titleScore(artist, item.title) < 2.5 { return nil }
            case .playlist:
                break
            default:
                let by = item.artistName ?? item.grandparentTitle ?? ""
                let artistScore = max(titleScore(artist, by), titleScore(artist, item.grandparentTitle ?? ""))
                // Another artist's song of the same name is no answer.
                if artistScore == 0 { return nil }
                score += artistScore >= 2.5 ? 2 : 1
            }
        }
        if let album = request.album, kind == .track, let on = item.parentTitle {
            score += titleScore(album, on) >= 2.5 ? 1 : 0
        }

        if request.kind == .any {
            switch kind {
            case .album: score += options.preference == .album ? 1 : 0
            case .track: score += options.preference == .song ? 1 : 0
            // A band's name is nearly always the band: "play Queen".
            case .artist: score += 1.5
            case .playlist: score += 0.5
            }
        }

        if options.avoidsAlternateVersions, !isAlternateVersion(name) {
            if isAlternateVersion(item.title) { score -= 1.5 }
            if kind == .track, let album = item.parentTitle {
                if isAlternateVersion(album) { score -= 1.5 }
                if isCompilation(album) { score -= 0.5 }
            }
        }
        return score
    }

    // MARK: Titles

    /// 3: the same title. 2.5: the same once "(Remastered)", "- 2009 Remaster" and the
    /// like are set aside. 1: the title says it among other words. 0: another title.
    static func titleScore(_ asked: String?, _ title: String) -> Double {
        guard let asked else { return 0 }
        let a = normalize(asked), t = normalize(title)
        guard !a.isEmpty, !t.isEmpty else { return 0 }
        if a == t { return 3 }
        let core = normalize(stripDecorations(title))
        if a == core || normalize(stripDecorations(asked)) == core { return 2.5 }
        if " \(t) ".contains(" \(a) ") { return 1 }
        return 0
    }

    /// Lowercased, without accents or punctuation, "&" read as "and", "the" dropped.
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "'", with: "")
        let words = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let kept = words.first == "the" && words.count > 1 ? Array(words.dropFirst()) : words
        return kept.joined(separator: " ")
    }

    /// The title without what is in brackets or after " - ": "Billie Jean (Live)" → "Billie Jean".
    static func stripDecorations(_ title: String) -> String {
        var s = title
        while let open = s.firstIndex(where: { "([{".contains($0) }) {
            let close: Character = s[open] == "(" ? ")" : s[open] == "[" ? "]" : "}"
            guard let end = s[open...].firstIndex(of: close) else { s = String(s[..<open]); break }
            s.removeSubrange(open...end)
        }
        for dash in [" - ", " – ", " — "] {
            if let range = s.range(of: dash) { s = String(s[..<range.lowerBound]) }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static let alternateWords: [String] = [
        // Not "remaster", "version", "edit" or "mono": the same recording, as people mean it.
        "live", "unplugged", "in concert", "demo", "remix", "rmx", "club mix", "extended mix",
        "dub mix", "karaoke", "instrumental", "acoustic", "rehearsal", "outtake", "outtakes",
        "alternate", "alternative take", "dal vivo", "en vivo", "en directo", "en concierto",
        "en public", "en concert", "ao vivo", "bootleg",
    ]

    /// Live recordings, demos, remixes and the like, by their title: "Billie Jean (Live)",
    /// "Live at Wembley", "Roxanne - Demo".
    public static func isAlternateVersion(_ title: String) -> Bool {
        let n = normalize(title)
        // Live albums are named so: "Live at Wembley", "Live in Pompeii", "Alive!" is not.
        let liveTitle = ["live at ", "live in ", "live from ", "live on ", "live "].contains { n.hasPrefix($0) }
            || n == "live" || n.hasSuffix(" live")
        if liveTitle { return true }
        let decorations = decorationsOf(title).map(normalize)
        return decorations.contains { part in
            alternateWords.contains { word in " \(part) ".contains(" \(word) ") }
        }
    }

    private static let compilationWords: [String] = [
        "greatest hits", "best of", "the best", "hits", "collection", "anthology", "essential",
        "essentials", "gold", "number ones", "singles", "retrospective", "definitive",
        "very best", "platinum", "classics", "il meglio", "le piu belle", "raccolta", "grandes exitos",
    ]

    /// Greatest hits and the like, by their title.
    public static func isCompilation(_ title: String) -> Bool {
        let n = " \(normalize(title)) "
        return compilationWords.contains { n.contains(" \($0) ") }
    }

    /// What is in brackets or after " - ": "Roxanne (Live) - 2003 Remaster" → ["Live", "2003 Remaster"].
    private static func decorationsOf(_ title: String) -> [String] {
        var parts: [String] = []
        var depth = 0, current = ""
        for c in title {
            if "([{".contains(c) { depth += 1; if depth == 1 { current = "" }; continue }
            if ")]}".contains(c), depth > 0 { depth -= 1; if depth == 0 { parts.append(current) }; continue }
            if depth > 0 { current.append(c) }
        }
        for dash in [" - ", " – ", " — "] {
            let split = title.components(separatedBy: dash)
            if split.count > 1 { parts += split.dropFirst() }
        }
        return parts
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
