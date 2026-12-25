import SwiftUI

/// Settings ▸ Personalization ▸ Library: how tall rows are, and how Artists and Albums
/// show, in which order. The same choices as each list's options button.
struct LibrarySettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            #if os(iOS)
            if UIDevice.current.userInterfaceIdiom == .phone {
                Section {
                    OptionRow(title: "Library Page", selection: $settings.look.library.home)
                } footer: {
                    Text("What the Library tab opens on: a tile for each section, your music with the sections along the top, or a wall of covers by decade.")
                }
            }
            #endif

            Section {
                DensityPreview(density: settings.look.library.density)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                OptionRow(title: "Density", selection: $settings.look.library.density)
            } header: {
                Text("Rows")
            } footer: {
                Text("How tall songs, artists and albums are in lists: album pages, playlists, Songs.")
            }

            // On the Mac Artists is always the column with the artist beside it.
            #if os(iOS)
            collection("Artists", \.artists, sorts: LibrarySort.forArtists)
            #endif
            collection("Albums", \.albums, sorts: LibrarySort.forAlbums)
        }
        .formStyle(.grouped)
        .navigationTitle("Library")
        .animation(.smooth, value: settings.look.library)
    }

    @ViewBuilder
    private func collection(_ title: LocalizedStringKey, _ list: WritableKeyPath<LibraryLook, CollectionOptions>, sorts: [LibrarySort]) -> some View {
        @Bindable var settings = settings
        let options = $settings.look.library[dynamicMember: list]
        Section {
            OptionRow(title: "View As", selection: options.layout)
            if options.wrappedValue.layout != .list {
                OptionRow(title: "Size", selection: options.size)
            }
            Picker(selection: options.sort) {
                ForEach(sorts) { Text($0.title).tag($0) }
            } label: {
                Text("Sort By")
            }
            if let directions = options.wrappedValue.sort.directions {
                Picker(selection: options.reversed) {
                    Text(directions.0).tag(false)
                    Text(directions.1).tag(true)
                } label: {
                    Text("Order")
                }
            }
        } header: {
            Text(title)
        } footer: {
            if options.wrappedValue.isFiltered {
                Button("Show All \(Text(title))") { options.wrappedValue.clearFilters() }
                    .font(.footnote)
            } else {
                Text("Filters are in the button at the top of the list.")
            }
        }
    }
}

/// Four rows drawn in the chosen density, so the difference shows before going back.
private struct DensityPreview: View {
    let density: RowDensity

    private static let colors: [Color] = [.orange, .indigo, .teal, .pink]
    private static let widths: [CGFloat] = [170, 120, 190, 145]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { index in
                row(index)
                if index < 3 {
                    Divider().padding(.leading, density.artwork * 0.8 + 12)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(density.title))
    }

    private func row(_ index: Int) -> some View {
        let side = density.artwork * 0.8
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: density == .roomy ? 6 : 4, style: .continuous)
                .fill(Self.colors[index].gradient)
                .frame(width: side, height: side)
            VStack(alignment: .leading, spacing: density == .compact ? 3 : 5) {
                Capsule()
                    .fill(.primary.opacity(0.75))
                    .frame(width: Self.widths[index], height: density == .roomy ? 9 : 7)
                Capsule()
                    .fill(.secondary.opacity(0.5))
                    .frame(width: 90 + CGFloat(index * 14), height: 6)
                if density == .roomy {
                    Capsule()
                        .fill(.tertiary.opacity(0.5))
                        .frame(width: 60, height: 5)
                }
            }
            Spacer(minLength: 0)
            if density == .roomy {
                Capsule()
                    .fill(.secondary.opacity(0.4))
                    .frame(width: 26, height: 6)
            }
        }
        .padding(.vertical, density.rowInset * 0.8)
    }
}
