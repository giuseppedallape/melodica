import SwiftUI
import PlexKit

/// Settings ▸ Personalization ▸ Home: the components in their order. Hold and drag to
/// reorder, swipe to hide or remove, tap one for its style and options, + to add.
struct HomeEditor: View {
    @Environment(AppSettings.self) private var settings
    @State private var showsGallery = false
    @State private var confirmsReset = false

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                ForEach(settings.look.homeComponents) { component in
                    NavigationLink {
                        HomeComponentSettings(id: component.id, initial: component)
                    } label: {
                        HomeComponentRow(component: component)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            toggle(component)
                        } label: {
                            Label(component.isHidden ? "Show" : "Hide", systemImage: component.isHidden ? "eye" : "eye.slash")
                        }
                        .tint(component.isHidden ? .green : .gray)
                    }
                    .contextMenu {
                        Button(component.isHidden ? "Show" : "Hide", systemImage: component.isHidden ? "eye" : "eye.slash") {
                            toggle(component)
                        }
                        Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(component) }
                        Button("Remove", systemImage: "trash", role: .destructive) { remove(component) }
                    }
                }
                .onMove { from, to in
                    settings.look.homeComponents.move(fromOffsets: from, toOffset: to)
                }
                .onDelete { offsets in
                    withAnimation { settings.look.homeComponents.remove(atOffsets: offsets) }
                }
            } footer: {
                #if os(macOS)
                Text("Drag to change the order. Control-click a section to hide, duplicate or remove it. The same section can be added more than once: two genres, this month's albums and this year's artists.")
                #else
                Text("Hold and drag to change the order. Swipe right to hide one, left to remove it. The same section can be added more than once: two genres, this month's albums and this year's artists.")
                #endif
            }

            Section {
                Button("Reset Home", role: .destructive) { confirmsReset = true }
                    .disabled(settings.look.homeComponents == HomeComponent.defaults)
            }
        }
        .navigationTitle("Home")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Section", systemImage: "plus") { showsGallery = true }
            }
        }
        .sheet(isPresented: $showsGallery) {
            HomeGallery { kind in add(kind) }
                .softTopEdge()
        }
        .confirmationDialog("Reset Home", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset Home", role: .destructive) {
                withAnimation { settings.look.homeComponents = HomeComponent.defaults }
            }
        } message: {
            Text("Home goes back to the sections and styles Orfea comes with.")
        }
    }

    private func toggle(_ component: HomeComponent) {
        guard let index = settings.look.homeComponents.firstIndex(where: { $0.id == component.id }) else { return }
        withAnimation { settings.look.homeComponents[index].isHidden.toggle() }
    }

    private func duplicate(_ component: HomeComponent) {
        guard let index = settings.look.homeComponents.firstIndex(where: { $0.id == component.id }) else { return }
        var copy = component
        copy.id = UUID()
        withAnimation { settings.look.homeComponents.insert(copy, at: index + 1) }
    }

    private func remove(_ component: HomeComponent) {
        withAnimation { settings.look.homeComponents.removeAll { $0.id == component.id } }
    }

    /// New sections go to the top (under the big cards), where they're seen at once.
    private func add(_ kind: HomeKind) {
        let list = settings.look.homeComponents
        let index = list.first?.kind == .featured ? 1 : 0
        withAnimation { settings.look.homeComponents.insert(HomeComponent(kind), at: min(index, list.count)) }
    }
}

// MARK: - Row

private struct HomeComponentRow: View {
    let component: HomeComponent

    var body: some View {
        HStack(spacing: 14) {
            KindTile(kind: component.kind, side: 34)
            VStack(alignment: .leading, spacing: 2) {
                component.listTitle
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: component.style.systemImage)
                        .imageScale(.small)
                    Text(component.style.title)
                    if component.isHidden {
                        Text(verbatim: "·")
                        Text("Hidden")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .opacity(component.isHidden ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// A white symbol on the kind's colour, as Settings' icons.
private struct KindTile: View {
    let kind: HomeKind
    var side: CGFloat = 30

    var body: some View {
        Image(systemName: kind.systemImage)
            .font(.system(size: side * 0.47, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(kind.color.gradient, in: .rect(cornerRadius: side * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Gallery

/// Every kind of section, to add one.
private struct HomeGallery: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (HomeKind) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(HomeKind.allCases) { kind in
                        Button {
                            onAdd(kind)
                            dismiss()
                        } label: {
                            card(kind)
                        }
                        .buttonStyle(.pressableCard)
                    }
                }
                .padding()
            }
            .navigationTitle("Add Section")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }

    private func card(_ kind: HomeKind) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: kind.systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(kind.color.gradient, in: .rect(cornerRadius: 12, style: .continuous))
                .padding(.bottom, 4)
            Text(kind.title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(kind.blurb)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect(cornerRadius: 18))
    }
}

// MARK: - One component

/// A component's page: itself, live, at the top, then how it's shown and what it shows.
private struct HomeComponentSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Library.self) private var library: Library?
    @Environment(\.dismiss) private var dismiss

    let id: UUID
    /// What it was when opened: what's shown if it's removed while on screen.
    let initial: HomeComponent

    @State private var genres: [String] = []
    @State private var decades: [Int] = []

    private var component: Binding<HomeComponent> {
        Binding {
            settings.look.homeComponents.first { $0.id == id } ?? initial
        } set: { new in
            guard let index = settings.look.homeComponents.firstIndex(where: { $0.id == id }) else { return }
            settings.look.homeComponents[index] = new
        }
    }

    var body: some View {
        let component = component
        let value = component.wrappedValue
        Form {
            if library != nil {
                Section {
                    HomeComponentView(component: value, isPreview: true)
                        .padding(.vertical, 12)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .animation(.smooth, value: value)
                }
            }

            if value.styles.count > 1 {
                Section("Show As") {
                    StylePicker(styles: value.styles, selection: component.style)
                        .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
                }
            }

            if value.kind == .mostPlayed {
                Section {
                    Picker("Show", selection: component.content) {
                        ForEach(HomeContent.ranked) { Text($0.title).tag($0) }
                    }
                    Picker("Period", selection: component.period) {
                        ForEach(HomePeriod.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Ranking")
                } footer: {
                    if library?.server.capabilities.contains(.playHistory) == false {
                        Text("From the songs you listen to with Orfea on this device and your Apple Watch. Until there are some, the server's play counts.")
                    } else {
                        Text("From your listening history on this server.")
                    }
                }
            }

            if value.kind == .genre {
                Section {
                    Picker("Genre", selection: component.genre) {
                        Text("Of the Day").tag(String?.none)
                        if !genres.isEmpty { Divider() }
                        ForEach(genres, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                    }
                } footer: {
                    Text("“Of the Day” picks a different one every day.")
                }
            }

            if value.kind == .decade {
                Section {
                    Picker("Decade", selection: component.decade) {
                        Text("Of the Day").tag(Int?.none)
                        if !decades.isEmpty { Divider() }
                        ForEach(decades, id: \.self) { HomeComponent.decadeName($0).tag(Int?.some($0)) }
                    }
                } footer: {
                    Text("“Of the Day” picks a different one every day.")
                }
            }

            if value.hasSize || value.hasCount {
                Section("Layout") {
                    if value.hasSize {
                        Picker("Size", selection: component.size) {
                            ForEach(HomeSize.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    if value.hasCount {
                        Picker("Items", selection: component.count) {
                            ForEach(HomeComponent.counts, id: \.self) { Text($0, format: .number).tag($0) }
                        }
                    }
                }
            }

            if value.kind != .featured && value.kind != .albumOfTheDay {
                Section {
                    TextField("Title", text: component.name, prompt: value.heading(resolved: nil).title)
                } header: {
                    Text("Title")
                } footer: {
                    Text("Leave it empty for the automatic one.")
                }
            }

            Section {
                Toggle("Show on Home", isOn: Binding {
                    !component.wrappedValue.isHidden
                } set: {
                    component.wrappedValue.isHidden = !$0
                })
                Button("Remove from Home", role: .destructive) {
                    dismiss()
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        withAnimation { settings.look.homeComponents.removeAll { $0.id == id } }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(value.listTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: value.content) {
            // Songs can't be a mosaic: the first style that fits.
            if !value.styles.contains(value.style), let first = value.styles.first {
                component.wrappedValue.style = first
            }
        }
        .task(id: value.query) {
            await library?.home.load([value])
        }
        .task {
            guard let library else { return }
            if value.kind == .genre { genres = await library.home.genres() }
            if value.kind == .decade { decades = await library.home.decades() }
        }
    }
}

// MARK: - Style picker

/// The styles as little drawings of themselves.
private struct StylePicker: View {
    let styles: [HomeStyle]
    @Binding var selection: HomeStyle

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(styles) { style in
                    tile(style)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func tile(_ style: HomeStyle) -> some View {
        let isOn = style == selection
        return Button {
            withAnimation(.smooth) { selection = style }
        } label: {
            VStack(spacing: 8) {
                StyleGlyph(style: style)
                    .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.45)))
                    .frame(width: 76, height: 48)
                Text(style.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary))
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.pressableCard)
        .sensoryFeedback(.selection, trigger: isOn) { _, now in now }
        .accessibilityLabel(Text(style.title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A miniature of each style, in the current foreground style.
private struct StyleGlyph: View {
    let style: HomeStyle

    var body: some View {
        switch style {
        case .carousel:
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in tile(22) }
            }
            .frame(width: 76, alignment: .leading)
            .clipped()
        case .coverFlow:
            HStack(spacing: -4) {
                tile(18).rotation3DEffect(.degrees(50), axis: (0, 1, 0), perspective: 0.6).opacity(0.6)
                tile(28).zIndex(1)
                tile(18).rotation3DEffect(.degrees(-50), axis: (0, 1, 0), perspective: 0.6).opacity(0.6)
            }
        case .grid:
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(0..<2, id: \.self) { _ in
                    GridRow { ForEach(0..<4, id: \.self) { _ in tile(15, radius: 2.5) } }
                }
            }
        case .mosaic:
            HStack(spacing: 3) {
                tile(34)
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    GridRow { tile(15.5, radius: 2.5); tile(15.5, radius: 2.5) }
                    GridRow { tile(15.5, radius: 2.5); tile(15.5, radius: 2.5) }
                }
            }
        case .list:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 4) {
                        Circle().frame(width: 5, height: 5)
                        tile(11, radius: 2)
                        Capsule().frame(width: 40, height: 4)
                    }
                }
            }
        case .vinyl:
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    ZStack(alignment: .bottom) {
                        Circle()
                            .strokeBorder(lineWidth: 2)
                            .frame(width: 19, height: 19)
                            .offset(y: index == 1 ? -16 : -4)
                        tile(22, radius: 2)
                    }
                    .frame(height: 44, alignment: .bottom)
                }
            }
        case .hero:
            VStack(spacing: 0) {
                Rectangle().opacity(0.55)
                Rectangle().frame(height: 12)
            }
            .frame(width: 44, height: 44)
            .clipShape(.rect(cornerRadius: 6))
        case .spotlight:
            ZStack {
                Circle().strokeBorder(lineWidth: 2).frame(width: 30, height: 30).offset(x: 12)
                tile(32).offset(x: -6)
            }
        }
    }

    private func tile(_ side: CGFloat, radius: CGFloat = 4) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .frame(width: side, height: side)
    }
}
