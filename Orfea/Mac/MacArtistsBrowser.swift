#if os(macOS) || os(iOS)
import SwiftUI
import PlexKit

/// Where a column fits beside the page it chooses.
enum MacColumns {
    static let from: CGFloat = 720
}

/// Library ▸ Artists, as in Music on the Mac: every artist in a column, the one selected
/// beside it as its full page. The arrow keys walk the column; typing filters it.
struct MacArtistsBrowser: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings

    @SceneStorage("mac.artists.selected") private var selectedKey: String?
    @State private var filter = ""
    @State private var seed = UInt64.random(in: .min ... .max)
    #if os(iOS)
    @State private var width: CGFloat?
    #endif

    var body: some View {
        #if os(iOS)
        // Too narrow for the column beside the artist (an iPad mini upright): the
        // artists alone, each opening its page.
        Group {
            if let width, width < MacColumns.from {
                ArtistsView()
            } else {
                browser
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #else
        browser
        #endif
    }

    private var browser: some View {
        CachedList(name: "artists") {
            try await library.server.artists(limit: nil)
        } content: { all in
            let artists = shown(all)
            HStack(spacing: 0) {
                column(artists)
                    .frame(width: 250)
                    .background(alignment: .top) { MacWindowWash() }
                detail(all)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Its own width, not the page's with the column.
                    .detectsWideLayout()
            }
            .onAppear {
                if selectedKey == nil || !all.contains(where: { $0.ratingKey == selectedKey }) {
                    selectedKey = artists.first?.ratingKey
                }
            }
        }
        .navigationTitle("Artists")
    }

    private func shown(_ all: [PlexMetadata]) -> [PlexMetadata] {
        let sorted = settings.look.library.artists.apply(to: all, seed: seed, isFavorite: library.isFavorite)
        let text = filter.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return sorted }
        return sorted.filter { $0.title.localizedStandardContains(text) }
    }

    private func column(_ artists: [PlexMetadata]) -> some View {
        VStack(spacing: 0) {
            ColumnFilterField(prompt: "Filter Artists", text: $filter)

            // The list clears its selection when a page covers it: only a click
            // changes the artist, so Back finds the same one.
            List(selection: Binding(get: { selectedKey }, set: { if let new = $0 { selectedKey = new } })) {
                ForEach(artists) { artist in
                    HStack(spacing: 10) {
                        ArtworkView(path: artist.thumb, size: 64, isCircle: true, showsBorder: false)
                            .frame(width: 28, height: 28)
                        Text(artist.title)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 1)
                    .tag(artist.ratingKey)
                    .desktopSidebarRow(isSelected: selectedKey == artist.ratingKey)
                    .contextMenu { PlaybackMenu(item: artist) }
                }
            }
            .listStyle(.sidebar)
            #if os(iOS)
            // Out of a split view the style leaves a band empty above the first row.
            .contentMargins(.top, 4, for: .scrollContent)
            #endif
            .scrollContentBackground(.hidden)
            .overlay {
                if artists.isEmpty {
                    ContentUnavailableView.search(text: filter)
                }
            }
        }
    }

    @ViewBuilder
    private func detail(_ all: [PlexMetadata]) -> some View {
        if let key = selectedKey, let artist = all.first(where: { $0.ratingKey == key }) {
            // In the window's stack (the split view takes any stack of the detail as
            // its own): a page opened from here covers the browser, and Back finds it
            // as it was, the artist selected and the column where it was scrolled.
            ArtistDetailView(artist: artist)
                .id(key)
        } else {
            ContentUnavailableView("No Artist Selected", systemImage: "music.microphone")
        }
    }
}
/// The filter at the top of a browser's column (Artists, Genres).
struct ColumnFilterField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.fill.tertiary, in: .rect(cornerRadius: 8))
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}
#endif
