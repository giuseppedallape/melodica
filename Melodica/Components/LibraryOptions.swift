import SwiftUI
import PlexKit

/// The list's "View Options", as the Music app's: how it's shown, in which order, what
/// it keeps. Every choice is saved and comes back next time.
struct LibraryOptionsMenu: View {
    @Environment(AppSettings.self) private var settings

    let list: WritableKeyPath<LibraryLook, CollectionOptions>
    let sorts: [LibrarySort]
    var layouts: [CollectionLayout] = CollectionLayout.allCases
    var decades: [Int] = []
    var genres: [String] = []

    var body: some View {
        @Bindable var settings = settings
        let options = $settings.look.library[dynamicMember: list]
        let current = options.wrappedValue
        Menu {
            if layouts.count > 1 {
                Section("View As") {
                    Picker(selection: options.layout.animation(.smooth)) {
                        ForEach(layouts) { layout in
                            Label(layout.title, systemImage: layout.systemImage).tag(layout)
                        }
                    } label: {
                        Text("View As")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            Section {
                if current.layout == .list {
                    Picker(selection: $settings.look.library.density.animation(.smooth)) {
                        ForEach(RowDensity.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                    } label: {
                        Label("Density", systemImage: "arrow.up.and.down.text.horizontal")
                    }
                    .pickerStyle(.menu)
                } else {
                    Picker(selection: options.size.animation(.smooth)) {
                        ForEach(GridSize.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                    } label: {
                        Label("Size", systemImage: "square.resize")
                    }
                    .pickerStyle(.menu)
                }
            }
            Section("Sort By") {
                Picker(selection: options.sort.animation(.smooth)) {
                    ForEach(sorts) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                } label: {
                    Text("Sort By")
                }
                .pickerStyle(.inline)
                // The section says it already: on the Mac the label would be a second header.
                .labelsHidden()
            }
            if let directions = current.sort.directions {
                Section {
                    Picker(selection: options.reversed.animation(.smooth)) {
                        Text(directions.0).tag(false)
                        Text(directions.1).tag(true)
                    } label: {
                        Text("Order")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            Section("Show") {
                Picker(selection: options.filter.animation(.smooth)) {
                    ForEach(LibraryFilter.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                } label: {
                    Text("Show")
                }
                .pickerStyle(.inline)
                .labelsHidden()
                if !decades.isEmpty {
                    Picker(selection: options.decade.animation(.smooth)) {
                        Text("Any Decade").tag(Int?.none)
                        ForEach(decades, id: \.self) { HomeComponent.decadeName($0).tag(Int?.some($0)) }
                    } label: {
                        Label("Decade", systemImage: "calendar")
                    }
                    .pickerStyle(.menu)
                }
                if !genres.isEmpty {
                    Picker(selection: options.genre.animation(.smooth)) {
                        Text("Any Genre").tag(String?.none)
                        ForEach(genres, id: \.self) { Text($0).tag(String?.some($0)) }
                    } label: {
                        Label("Genre", systemImage: "guitars")
                    }
                    .pickerStyle(.menu)
                }
            }
        } label: {
            Label("View Options", systemImage: "line.3.horizontal.decrease")
                .symbolVariant(current.isFiltered ? .circle.fill : .none)
        }
        #if os(iOS)
        // Open while trying things: several choices in one go.
        .menuActionDismissBehavior(.disabled)
        #endif
    }
}

/// What's hiding part of the list, as chips to take away one by one.
struct ActiveFilters: View {
    @Environment(AppSettings.self) private var settings

    let list: WritableKeyPath<LibraryLook, CollectionOptions>
    let shown: Int
    let total: Int

    var body: some View {
        let options = settings.look.library[keyPath: list]
        if options.isFiltered {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if options.filter != .all {
                        chip(Text(options.filter.title), systemImage: options.filter.systemImage) { $0.filter = .all }
                    }
                    if let decade = options.decade {
                        chip(HomeComponent.decadeName(decade), systemImage: "calendar") { $0.decade = nil }
                    }
                    if let genre = options.genre {
                        chip(Text(genre), systemImage: "guitars") { $0.genre = nil }
                    }
                    Text("\(shown) of \(total)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
                .padding(.horizontal, ShelfMetrics.margin)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func chip(_ title: Text, systemImage: String, clear: @escaping (inout CollectionOptions) -> Void) -> some View {
        Button {
            withAnimation(.smooth) { clear(&settings.look.library[keyPath: list]) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                title
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.accentColor.opacity(0.25)).interactive(), in: .capsule)
        .accessibilityHint(Text("Removes this filter"))
    }
}

/// Filtered to nothing: say so, with the way back.
struct NothingMatches: View {
    @Environment(AppSettings.self) private var settings
    let list: WritableKeyPath<LibraryLook, CollectionOptions>

    var body: some View {
        ContentUnavailableView {
            Label("Nothing Here", systemImage: "line.3.horizontal.decrease.circle")
        } description: {
            Text("Nothing matches these filters.")
        } actions: {
            Button("Show All") {
                withAnimation(.smooth) { settings.look.library[keyPath: list].clearFilters() }
            }
            .buttonStyle(.glassProminent)
        }
    }
}

extension View {
    /// The options menu where a list's page keeps its buttons: the navigation bar on the
    /// iPhone and iPad; the Mac's toolbar is the player's, so it sits by the title there.
    func libraryOptions<Menu: View>(@ViewBuilder _ menu: () -> Menu) -> some View {
        #if os(iOS)
        toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu() }
        }
        #else
        self
        #endif
    }
}

/// The Mac's page title with the options beside it.
struct LibraryPageTitle<Menu: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let menu: Menu

    var body: some View {
        #if os(macOS)
        HStack(alignment: .firstTextBaseline) {
            PageTitle(title)
                .fixedSize()
            Spacer()
            menu
                .menuStyle(.button)
                .buttonStyle(.glass)
                .labelStyle(.iconOnly)
                .fixedSize()
                .padding(.trailing, ShelfMetrics.margin)
        }
        #else
        PageTitle(title)
        #endif
    }
}

// MARK: Lists kept on disk

/// The whole of a list (artists, albums, songs) as last loaded, so it opens at once
/// while a fresh copy loads.
enum ListCache {
    nonisolated static func file(_ name: String, server: any MusicServer) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "List-\(server.id)-\(name).json")
    }

    @concurrent
    nonisolated static func read(_ file: URL) async -> [PlexMetadata]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode([PlexMetadata].self, from: data)
    }

    nonisolated static func write(_ items: [PlexMetadata], to file: URL) {
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(items) { try? data.write(to: file, options: .atomic) }
        }
    }
}

/// `AsyncContent` for a whole list: last time's copy at once, the fresh one when it
/// arrives (without a spinner in between).
struct CachedList<Content: View>: View {
    @Environment(Library.self) private var library

    let name: String
    let load: () async throws -> [PlexMetadata]
    @ViewBuilder let content: ([PlexMetadata]) -> Content

    @State private var items: [PlexMetadata]?
    @State private var error: String?

    var body: some View {
        Group {
            if let items {
                content(items)
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { Task { await refresh() } }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            guard items == nil else { return }
            let file = ListCache.file(name, server: library.server)
            if let saved = await ListCache.read(file), items == nil { items = saved }
            await refresh()
        }
    }

    private func refresh() async {
        error = nil
        do {
            let fresh = try await load()
            items = fresh
            ListCache.write(fresh, to: ListCache.file(name, server: library.server))
        } catch {
            guard !Task.isCancelled, items == nil else { return }
            self.error = error.localizedDescription
        }
    }
}
