import SwiftUI
import PlexKit

/// What to look for.
enum SearchKind: String, CaseIterable, Identifiable {
    case all, artist, album, track, playlist

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .artist: "Artists"
        case .album: "Albums"
        case .track: "Songs"
        case .playlist: "Playlists"
        }
    }
}

/// A search of the library as it's typed: a few results of each kind, or many of one.
@Observable
final class LibrarySearch {
    struct Results: Identifiable {
        let kind: SearchKind
        let items: [PlexMetadata]
        var id: SearchKind { kind }
    }

    /// What `task(id:)` runs again for.
    struct Request: Equatable {
        var text: String
        var kind: SearchKind
        /// Grows with each "Retry".
        var attempt = 0
    }

    var kind = SearchKind.all
    private(set) var results: [Results] = []
    private(set) var isSearching = false
    private(set) var hasFailed = false
    private(set) var attempt = 0
    /// What `results` answer to.
    private var answered = ""

    private static let few = 10, many = 100

    func request(_ query: String) -> Request {
        Request(text: query.trimmingCharacters(in: .whitespaces), kind: kind, attempt: attempt)
    }

    func retry() { attempt += 1 }

    /// Nothing found, as opposed to not looked for yet.
    var isEmpty: Bool { !answered.isEmpty && !isSearching && !hasFailed && results.isEmpty }

    /// More of a kind than the few shown among all the others.
    func hasMore(_ results: Results) -> Bool { kind == .all && results.items.count >= Self.few }

    func run(_ request: Request, server: any MusicServer, recents: RecentSearches) async {
        guard !request.text.isEmpty else {
            (results, answered, isSearching, hasFailed) = ([], "", false, false)
            recents.searchEnded()
            return
        }
        isSearching = true
        hasFailed = false
        // The same words, seen as another kind: what's there already stays until the rest comes.
        if request.text == answered, request.kind != .all { results = results.filter { $0.kind == request.kind } }
        do {
            if request.text != answered { try await Task.sleep(for: .milliseconds(300)) }
            let hubs = try await Self.answer(request, from: server)
            try Task.checkCancellation()
            results = SearchKind.allCases.compactMap { kind in
                guard request.kind == .all || request.kind == kind else { return nil }
                let items = hubs.filter { $0.type == kind.rawValue }.flatMap(\.metadata)
                return items.isEmpty ? nil : Results(kind: kind, items: items)
            }
            answered = request.text
            isSearching = false
        } catch {
            // Typed on: the next search has begun.
            guard !Task.isCancelled else { return }
            (results, answered, isSearching, hasFailed) = ([], "", false, true)
            return
        }
        // Looked at for a moment, not passed by while typing.
        guard !results.isEmpty, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
        recents.add(request.text)
    }

    /// The server's answer, or `timedOut`: nobody waits a minute for a search.
    private static func answer(_ request: Request, from server: any MusicServer) async throws -> [PlexHub] {
        try await withThrowingTaskGroup(of: [PlexHub].self) { group in
            let limit = request.kind == .all ? few : many
            group.addTask { try await server.search(request.text, limit: limit) }
            group.addTask {
                try await Task.sleep(for: .seconds(12))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            return try await group.next() ?? []
        }
    }
}

/// The last searches, newest first, apart for each server.
@Observable
final class RecentSearches {
    private(set) var items: [String]
    private let key: String
    /// Added by the search being typed: longer words take its place.
    private var current: String?

    private static let prefix = "search.recent."
    private static let limit = 10

    init(serverID: String) {
        key = Self.prefix + serverID
        items = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if let current {
            // Deleting letters isn't another search.
            if current.lowercased().hasPrefix(text.lowercased()) { return }
            if text.lowercased().hasPrefix(current.lowercased()) { items.removeAll { $0 == current } }
        }
        current = text
        items.removeAll { $0.localizedCaseInsensitiveCompare(text) == .orderedSame }
        items.insert(text, at: 0)
        items = Array(items.prefix(Self.limit))
        save()
    }

    func remove(_ text: String) {
        items.removeAll { $0 == text }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func searchEnded() { current = nil }

    private func save() { UserDefaults.standard.set(items, forKey: key) }

    /// Every server's, when signing out.
    static func clearAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// The kinds side by side, under the search field or the results' title.
struct SearchKindPicker: View {
    @Binding var kind: SearchKind
    var margin: CGFloat = 20

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SearchKind.allCases) { option in
                    let isSelected = option == kind
                    Button { kind = option } label: {
                        Text(option.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isSelected ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary), in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// In place of the results: on its way, nothing found, or no answer.
struct SearchStatus: View {
    let search: LibrarySearch
    let query: String

    var body: some View {
        if search.hasFailed {
            ContentUnavailableView {
                Label("Couldn't Search", systemImage: "wifi.exclamationmark")
            } description: {
                Text("Your server didn't answer. Check your connection and try again.")
            } actions: {
                Button("Retry") { search.retry() }
                    .buttonStyle(.bordered)
            }
        } else if search.isEmpty {
            ContentUnavailableView.search(text: query)
        } else if search.isSearching, search.results.isEmpty {
            ProgressView()
        }
    }
}
