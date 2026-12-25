import SwiftUI
import PlexKit

/// What a component asks the server for. Two components with the same query (or Home
/// and its preview in Settings) share one request and one result.
nonisolated struct HomeQuery: Hashable, Codable, Sendable {
    let kind: HomeKind
    let count: Int
    let period: HomePeriod
    let content: HomeContent
    let genre: String?
    let decade: Int?
}

extension HomeComponent {
    /// Only what changes the items: style, size and title don't.
    nonisolated var query: HomeQuery {
        HomeQuery(
            kind: kind,
            count: kind == .featured || kind == .albumOfTheDay ? 1 : count,
            period: kind == .mostPlayed ? period : .month,
            content: kind == .mostPlayed ? content : .albums,
            genre: kind == .genre ? genre : nil,
            decade: kind == .decade ? decade : nil
        )
    }
}

/// What a component found, ready to lay out.
nonisolated struct HomeShelf: Codable, Sendable {
    var items: [PlexMetadata] = []
    /// The genre or decade it settled on ("Rock", "1980"), for the title.
    var resolved: String?
    /// Plays in the period, by rating key (Most Played).
    var plays: [String: Int] = [:]
    /// Most Played counted over all time, as no plays were kept for the period yet.
    var isAllTime = false
    /// When each item was played around this date (On This Day), by rating key.
    var dates: [String: Date] = [:]
    /// The dates are months ago, not years: shown with their month.
    var datesAreMonths = false
    /// What each featured card is, alongside `items` (localization keys).
    var captions: [String] = []
}

/// Loads and keeps what Home's components show.
@Observable
final class HomeFeed {
    private(set) var shelves: [HomeQuery: HomeShelf] = [:]
    /// Couldn't be loaded, even after trying again, and there's nothing older to show.
    private(set) var failed: Set<HomeQuery> = []
    private(set) var lastError: String?
    /// Grows when a request gets no answer: a sign the server's address may have changed.
    private(set) var troubles = 0

    @ObservationIgnored private let server: any MusicServer
    @ObservationIgnored private var genreValues: [PlexFilterValue]?
    @ObservationIgnored private var decadeValues: [PlexFilterValue]?
    /// Loaded in this session (the rest came from disk and is refreshed when shown).
    @ObservationIgnored private var fresh: Set<HomeQuery> = []
    /// One load per query, shared by whoever asks. It belongs to the feed, not to the view
    /// that asked: a window rebuilt halfway doesn't cut it short.
    @ObservationIgnored private var running: [HomeQuery: Task<Void, Never>] = [:]
    /// Arrived with a piece missing: shown, but asked again at the next chance.
    @ObservationIgnored private var incomplete: Set<HomeQuery> = []
    @ObservationIgnored private var lastFlush = Date.distantPast
    @ObservationIgnored private var savedAt: [HomeQuery: Date] = [:]
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(server: any MusicServer) {
        self.server = server
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        file = caches.appending(path: "Home-\(server.id)-\(server.libraryID).json")
        restore()
    }

    // MARK: Disk

    private nonisolated struct Saved: Codable, Sendable {
        let query: HomeQuery
        let shelf: HomeShelf
        let date: Date
    }

    /// Last session's shelves, so Home opens full while the new ones load. Shuffled
    /// ones saved today stay as they are: a shelf shouldn't reshuffle on every launch.
    private func restore() {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode([Saved].self, from: data) else { return }
        for entry in saved {
            shelves[entry.query] = entry.shelf
            savedAt[entry.query] = entry.date
            if entry.query.kind.isShuffled, Calendar.current.isDateInToday(entry.date) {
                fresh.insert(entry.query)
            }
        }
    }

    /// Written a moment after the last shelf arrives, off the main thread.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [file] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let saved = shelves.compactMap { query, shelf in
                shelf.items.isEmpty ? nil : Saved(query: query, shelf: shelf, date: savedAt[query] ?? .now)
            }
            Task.detached(priority: .utility) {
                if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file, options: .atomic) }
            }
        }
    }

    func shelf(for component: HomeComponent) -> HomeShelf? {
        shelves[component.query]
    }

    /// True until something has arrived for any of them, or all have failed.
    func isWaiting(for components: [HomeComponent]) -> Bool {
        isEmpty(components) && components.contains { shelves[$0.query] == nil && !failed.contains($0.query) }
    }

    /// Nothing to show, because the server didn't answer.
    func hasFailed(_ components: [HomeComponent]) -> Bool {
        isEmpty(components) && !isWaiting(for: components) && components.contains { failed.contains($0.query) }
    }

    private func isEmpty(_ components: [HomeComponent]) -> Bool {
        !components.contains { shelves[$0.query]?.items.isEmpty == false }
    }

    /// Another feed takes over (the same library at a new address), and the saved file with it.
    func stop() {
        running.values.forEach { $0.cancel() }
        saveTask?.cancel()
    }

    /// Loads what isn't loaded yet (or everything, with `force`), all at once.
    func load(_ components: [HomeComponent], force: Bool = false) async {
        let queries = Set(components.map(\.query))
        await withTaskGroup(of: Void.self) { group in
            for query in queries {
                group.addTask { await self.load(query, force: force) }
            }
        }
    }

    /// Loaded in this session and today: the app can stay open for days, and the album
    /// of the day must not. What listening changes is asked again after a few minutes.
    private func isFresh(_ query: HomeQuery) -> Bool {
        guard fresh.contains(query), let date = savedAt[query], Calendar.current.isDateInToday(date) else { return false }
        return switch query.kind {
        case .recentlyPlayed, .recentlyAdded, .featured, .mostPlayed: Date.now.timeIntervalSince(date) < 600
        default: true
        }
    }

    private func load(_ query: HomeQuery, force: Bool) async {
        if let task = running[query] { return await task.value }
        guard force || !isFresh(query) else { return }
        let task = Task {
            await perform(query)
            running[query] = nil
        }
        running[query] = task
        await task.value
    }

    /// Tries again when there's no answer, giving the server longer each time. What's shown
    /// stays until something newer arrives: a failure never empties a shelf.
    private func perform(_ query: HomeQuery) async {
        failed.remove(query)
        let limits: [Double] = [8, 15, 30]
        for (attempt, limit) in limits.enumerated() {
            do {
                incomplete.remove(query)
                let shelf = try await fetch(query, within: limit)
                guard !Task.isCancelled else { return }
                if !incomplete.contains(query) { fresh.insert(query) }
                savedAt[query] = .now
                withAnimation(.smooth) { shelves[query] = shelf }
                scheduleSave()
                return
            } catch {
                guard !Task.isCancelled else { return }
                lastError = message(for: error)
                guard Self.isWorthRetrying(error), attempt < limits.count - 1 else { break }
                if attempt == 0 { troubles += 1 }
                await dropStuckConnections()
                try? await Task.sleep(for: .seconds(attempt + 1))
                guard !Task.isCancelled else { return }
            }
        }
        if shelves[query]?.items.isEmpty != false { failed.insert(query) }
    }

    /// Words a person can use: our own timeout has none of its own.
    private func message(for error: any Error) -> String? {
        guard error is URLError else { return error.localizedDescription }
        if server is PlexMusicServer { return PlexError.noReachableConnection.localizedDescription }
        return (error as NSError).userInfo[NSLocalizedDescriptionKey] as? String
    }

    private static func isWorthRetrying(_ error: any Error) -> Bool {
        if case PlexError.http(let status) = error { return status >= 500 }
        return error is URLError
    }

    /// After a sleep or a change of network the system can keep sending requests down a
    /// connection that's dead: the next ones open a new one.
    private func dropStuckConnections() async {
        guard Date.now.timeIntervalSince(lastFlush) > 5 else { return }
        lastFlush = .now
        await URLSession.shared.flush()
    }

    private func fetch(_ query: HomeQuery, within seconds: Double) async throws -> HomeShelf {
        try await withThrowingTaskGroup(of: HomeShelf.self) { group in
            group.addTask { try await self.fetch(query) }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let shelf = try await group.next() else { throw CancellationError() }
            return shelf
        }
    }

    // MARK: Choices for Settings

    func genres() async -> [String] {
        await values(\.genreValues, .genre).map(\.title)
    }

    func decades() async -> [Int] {
        await values(\.decadeValues, .decade).compactMap { Int($0.key) }.sorted(by: >)
    }

    private func values(_ cache: ReferenceWritableKeyPath<HomeFeed, [PlexFilterValue]?>, _ field: AlbumFilter) async -> [PlexFilterValue] {
        if let cached = self[keyPath: cache] { return cached }
        guard let values = try? await server.filterValues(field) else { return [] }
        self[keyPath: cache] = values
        return values
    }

    // MARK: Queries

    private func fetch(_ query: HomeQuery) async throws -> HomeShelf {
        let count = query.count
        switch query.kind {
        case .featured:
            return try await featured(query)
        case .recentlyPlayed:
            return HomeShelf(items: try await server.albums(.recentlyPlayed, limit: count))
        case .recentlyAdded:
            return HomeShelf(items: try await server.albums(.recentlyAdded, limit: count))
        case .rediscover:
            return HomeShelf(items: try await rediscover(count))
        case .neverPlayed:
            return HomeShelf(items: try await server.albums(.neverPlayed, limit: count))
        case .favorites:
            return HomeShelf(items: try await server.favoriteTracks(limit: count))
        case .topArtists:
            return HomeShelf(items: try await server.topArtists(limit: count))
        case .playlists:
            return HomeShelf(items: Array(try await server.playlists().prefix(count)))
        case .albumOfTheDay:
            return HomeShelf(items: try await albumOfTheDay())
        case .mostPlayed:
            return try await mostPlayed(query)
        case .onThisDay:
            return try await onThisDay(count)
        case .genre:
            return try await filtered(.genre, cache: \.genreValues, pick: query.genre, salt: 7, count: count) { $0.title }
        case .decade:
            return try await filtered(.decade, cache: \.decadeValues, pick: query.decade.map(String.init), salt: 13, count: count) { $0.key }
        }
    }

    /// One card each: what you were listening to, what's new, what to rediscover.
    private func featured(_ query: HomeQuery) async throws -> HomeShelf {
        async let played = server.albums(.recentlyPlayed, limit: 1)
        async let added = server.albums(.recentlyAdded, limit: 1)
        async let old = rediscover(1)
        var shelf = HomeShelf()
        // Keys of Localizable.xcstrings, shown through LocalizedStringKey.
        var failure: (any Error)?
        func add(_ caption: String, _ album: PlexMetadata?) {
            guard let album, !shelf.items.contains(album) else { return }
            shelf.items.append(album)
            shelf.captions.append(caption)
        }
        do { add("Continue Listening", try await played.first) } catch { failure = error }
        do { add("New in Your Library", try await added.first) } catch { failure = error }
        do { add("Rediscover", try await old.first) } catch { failure = error }
        try Task.checkCancellation()
        if let failure {
            // A card that didn't arrive isn't a card that's gone: the ones on screen stay.
            // With none yet, those that did arrive are better than nothing.
            guard shelves[query]?.items.isEmpty != false, !shelf.items.isEmpty else { throw failure }
            incomplete.insert(query)
        }
        return shelf
    }

    /// Played once and not for the longest time; a young library gets a random pick.
    private func rediscover(_ count: Int) async throws -> [PlexMetadata] {
        let old = try await server.albums(.rediscover, limit: count)
        if !old.isEmpty { return old }
        return try await server.albums(.random, limit: count)
    }

    /// The same album all day, a different one tomorrow.
    private func albumOfTheDay() async throws -> [PlexMetadata] {
        let total = try await server.albumCount()
        guard total > 0 else { return [] }
        let index = Self.daily(salt: 3) % total
        return try await server.albums(start: index, limit: 1)
    }

    /// From the listening history for a period; for ever, from the play counts.
    private func mostPlayed(_ query: HomeQuery) async throws -> HomeShelf {
        let kind: PlexMetadataKind = switch query.content {
        case .artists: .artist
        case .songs: .track
        default: .album
        }
        let since = query.period.days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: .now) }
        var plays: [PlexPlay] = []
        if let since { plays = try await self.plays(since: since, until: nil, limit: 5000) }
        // All time, or a period with nothing kept yet (a history just started on this
        // device): the server's own play counts.
        guard !plays.isEmpty else {
            let items = try await server.mostPlayed(kind, limit: query.count)
            return HomeShelf(items: items, plays: Dictionary(items.map { ($0.ratingKey, $0.viewCount ?? 0) }, uniquingKeysWith: max),
                             isAllTime: query.period.days != nil)
        }
        var counts: [String: Int] = [:]
        for play in plays where play.type == nil || play.type == "track" {
            let key = switch kind {
            case .artist: play.artistKey
            case .track: play.ratingKey
            default: play.albumKey
            }
            if let key { counts[key, default: 0] += 1 }
        }
        // Most plays first; ties go to the latest played (history is newest first).
        let latest = Dictionary(plays.enumerated().compactMap { index, play in
            (kind == .artist ? play.artistKey : kind == .track ? play.ratingKey : play.albumKey).map { ($0, index) }
        }, uniquingKeysWith: min)
        let top = counts.keys
            .sorted { (counts[$0]!, -(latest[$0] ?? .max)) > (counts[$1]!, -(latest[$1] ?? .max)) }
            .prefix(query.count)
        let found = try await server.items(Array(top))
        let byKey = Dictionary(found.map { ($0.ratingKey, $0) }, uniquingKeysWith: { first, _ in first })
        return HomeShelf(items: top.compactMap { byKey[$0] }, plays: counts)
    }

    /// The listening history: the server's (Plex), or the one kept on this device.
    nonisolated private func plays(since: Date, until: Date?, limit: Int) async throws -> [PlexPlay] {
        if server.capabilities.contains(.playHistory) {
            return try await server.plays(since: since, until: until, limit: limit)
        }
        return await LocalPlayHistory.shared.plays(server: server.id, since: since, until: until, limit: limit)
    }

    /// Albums played around today's date in years past, the latest year first. A
    /// history younger than a year looks back month by month instead.
    private func onThisDay(_ count: Int) async throws -> HomeShelf {
        let years = try await playsAround(back: 1...10, unit: .year)
        let found = years.isEmpty ? try await playsAround(back: 1...11, unit: .month) : years
        var keys: [String] = []
        var when: [String: Date] = [:]
        for (date, plays) in found {
            for play in plays {
                guard let key = play.albumKey, when[key] == nil else { continue }
                when[key] = date
                keys.append(key)
            }
        }
        let wanted = Array(keys.prefix(count))
        let items = try await server.items(wanted)
        let byKey = Dictionary(items.map { ($0.ratingKey, $0) }, uniquingKeysWith: { first, _ in first })
        return HomeShelf(items: wanted.compactMap { byKey[$0] }, dates: when, datesAreMonths: years.isEmpty)
    }

    /// Plays within three days of today's date, `back` years (or months) ago, the most
    /// recent first; only the ones with plays.
    private func playsAround(back: ClosedRange<Int>, unit: Calendar.Component) async throws -> [(Date, [PlexPlay])] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        return try await withThrowingTaskGroup(of: (Date, [PlexPlay]).self) { group in
            for step in back {
                guard let day = calendar.date(byAdding: unit, value: -step, to: today),
                      let start = calendar.date(byAdding: .day, value: -3, to: day),
                      let end = calendar.date(byAdding: .day, value: 4, to: day)
                else { continue }
                group.addTask {
                    (day, try await self.plays(since: start, until: end, limit: 300))
                }
            }
            var all: [(Date, [PlexPlay])] = []
            for try await result in group where !result.1.isEmpty { all.append(result) }
            return all.sorted { $0.0 > $1.0 }
        }
    }

    /// Albums with one value of a filter (a genre, a decade): the chosen one, or one a day.
    private func filtered(
        _ field: AlbumFilter,
        cache: ReferenceWritableKeyPath<HomeFeed, [PlexFilterValue]?>,
        pick: String?,
        salt: Int,
        count: Int,
        name: (PlexFilterValue) -> String
    ) async throws -> HomeShelf {
        var values = self[keyPath: cache] ?? []
        if values.isEmpty {
            values = try await server.filterValues(field)
            self[keyPath: cache] = values
        }
        guard !values.isEmpty else { return HomeShelf() }
        let value = pick.flatMap { pick in values.first { name($0) == pick } }
            ?? values[Self.daily(salt: salt) % values.count]
        let items = try await server.albums(.filtered(field, value), limit: count)
        return HomeShelf(items: items, resolved: name(value))
    }

    /// A number that stays the same all day and changes tomorrow (not `Hasher`, which
    /// changes with every launch).
    private static func daily(salt: Int) -> Int {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        var x = UInt64(truncatingIfNeeded: day &* 31 &+ salt)
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return Int(truncatingIfNeeded: (x ^ (x >> 31)) >> 1)
    }
}
