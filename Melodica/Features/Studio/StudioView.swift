import SwiftUI
import UniformTypeIdentifiers
import PlexKit

/// Turns a song or an album into a picture: a wallpaper, or an image to share.
struct StudioView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library: Library?
    @Environment(PlayerModel.self) private var player

    @State private var model: StudioModel
    @State private var style: StudioStyle
    @State private var colors = StudioColors.cover
    @State private var format = StudioFormat.current
    @State private var seed = 0
    @State private var showsTitle = true
    /// Only in the preview: where the lock screen puts the time.
    @State private var showsClock = true
    @State private var outcome: Outcome?
    @State private var isSaving = false
    #if os(macOS)
    @State private var exported: PNGFile?
    #endif

    private enum Outcome: Equatable { case saved, notAllowed, wallpaperSet, failed }

    init(item: PlexMetadata) {
        _model = State(initialValue: StudioModel(item: item))
        _style = State(initialValue: item.kind == .track ? .spectrum : .disc)
    }

    private var art: StudioArt {
        StudioArt(style: style, colors: colors, content: model.content, seed: seed, showsTitle: showsTitle || style.alwaysTitled)
    }
    private var isReady: Bool { model.isLoaded && model.has(style.need) }
    private var picture: StudioPicture { StudioPicture(art: art, format: format) }

    var body: some View {
        content
            .task { await model.load(library: library) }
            // A song is heard in seconds: no need to ask. An album is asked for.
            .task(id: ListenRequest(style: style, isLoaded: model.isLoaded)) {
                if model.isLoaded, model.item.kind == .track, style.need == .print, !model.has(.print) { listen() }
            }
            .onDisappear { model.stopListening() }
            .sensoryFeedback(.success, trigger: outcome) { _, new in new == .saved || new == .wallpaperSet }
            .alert(outcomeTitle, isPresented: outcomeShown) {
                Button("OK") {}
            } message: {
                outcomeMessage
            }
    }

    private var outcomeShown: Binding<Bool> {
        Binding(get: { outcome != nil }, set: { if !$0 { outcome = nil } })
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        NavigationStack {
            layout
                .navigationTitle("Wallpaper")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        #else
        // A sheet's toolbar shows two buttons at most on the Mac: a bar of its own.
        VStack(spacing: 0) {
            layout
            Divider()
            actionBar
        }
        .frame(minWidth: 860, idealWidth: 980, minHeight: 600, idealHeight: 680)
        .fileExporter(isPresented: exporterShown,
                      document: exported, contentType: .png, defaultFilename: picture.fileName) { result in
            if case .failure = result { outcome = .failed }
        }
        #endif
    }

    #if os(macOS)
    private var exporterShown: Binding<Bool> {
        Binding(get: { exported != nil }, set: { if !$0 { exported = nil } })
    }
    #endif

    private struct ListenRequest: Equatable {
        let style: StudioStyle
        let isLoaded: Bool
    }

    private func listen() { model.listen(player: player, library: library) }

    // MARK: Layout

    @ViewBuilder
    private var layout: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            preview
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    styles
                    options
                }
                .padding(20)
            }
            .frame(width: 340)
        }
        #else
        GeometryReader { proxy in
            VStack(spacing: 0) {
                preview
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: proxy.size.height * 0.6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        styles
                        options
                            .padding(.horizontal, 20)
                    }
                    .padding(.vertical, 10)
                }
            }
        }
        #endif
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: format == .phone ? 34 : 12, style: .continuous)
        return ZStack {
            if isReady {
                art
                    .overlay(alignment: .top) { if format == .phone && showsClock { ClockOverlay(isLight: colors == .paper) } }
            } else {
                art.hidden()
                StudioWaiting(model: model, style: style, listen: listen)
            }
        }
        .aspectRatio(format.size, contentMode: .fit)
        .background(.fill.quaternary)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 1) }
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .animation(.smooth, value: format)
        .animation(.smooth, value: isReady)
    }

    // MARK: Styles

    /// Without a cover there are no dots to draw.
    private var available: [StudioStyle] {
        StudioStyle.allCases.filter { $0 != .dots || !model.isLoaded || model.content.pixels != nil }
    }

    @ViewBuilder
    private var styles: some View {
        #if os(macOS)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
            ForEach(available) { tile($0) }
        }
        #else
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(available) { tile($0).frame(width: 64) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 3)
        }
        .scrollIndicators(.hidden)
        #endif
    }

    private func tile(_ option: StudioStyle) -> some View {
        let isOn = option == style
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            withAnimation(.smooth) { style = option }
        } label: {
            VStack(spacing: 6) {
                Group {
                    if model.isLoaded, model.has(option.need) {
                        StudioArt(style: option, colors: colors, content: model.content, seed: seed, showsTitle: false)
                    } else {
                        Image(systemName: option.systemImage)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.fill.tertiary)
                    }
                }
                .frame(height: 88)
                .clipShape(shape)
                .overlay { shape.strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: isOn ? 3 : 1) }
                Text(option.title)
                    .font(.caption.weight(isOn ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(option.title))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Options

    @ViewBuilder
    private var options: some View {
        OptionRow(title: "Colors", selection: $colors)
        OptionRow(title: "Format", selection: $format)
        if style == .verse, !model.verses.isEmpty {
            Picker("Line", selection: Binding(get: { model.content.verse ?? "" }, set: { model.choose(verse: $0) })) {
                ForEach(model.verses, id: \.self) { Text($0).tag($0) }
            }
        }
        if !style.alwaysTitled {
            Toggle("Show Title", isOn: $showsTitle)
        }
        if format == .phone {
            Toggle("Clock in Preview", isOn: $showsClock)
        }
    }

    // MARK: Toolbar

    private var diceButton: some View {
        Button("Another Version", systemImage: "dice") {
            withAnimation(.smooth) {
                seed += 1
                if style == .verse { model.verse(after: model.content.verse) }
            }
        }
        .help(Text("Another Version"))
        .disabled(!isReady)
    }

    private var shareButton: some View {
        ShareLink(item: picture, preview: SharePreview(model.content.title))
            .disabled(!isReady)
    }

    #if os(iOS)
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { dismiss() }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if style.varies { diceButton }
            shareButton
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Save to Photos", systemImage: "square.and.arrow.down") { save() }
                .buttonStyle(.glassProminent)
                .disabled(!isReady || isSaving)
        }
    }
    #else
    private var actionBar: some View {
        HStack(spacing: 10) {
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            if style.varies { diceButton }
            shareButton
            Button("Save…", systemImage: "square.and.arrow.down") { save() }
                .disabled(!isReady || isSaving)
            Button("Set as Wallpaper") { setWallpaper() }
                .buttonStyle(.borderedProminent)
                .disabled(!isReady || isSaving)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
    #endif

    private func save() {
        guard let data = try? picture.png() else { outcome = .failed; return }
        #if os(macOS)
        exported = PNGFile(data: data)
        #else
        isSaving = true
        Task {
            outcome = await PhotoSaver.save(data) ? .saved : .notAllowed
            isSaving = false
        }
        #endif
    }

    #if os(macOS)
    private func setWallpaper() {
        guard let data = try? picture.png() else { outcome = .failed; return }
        outcome = Desktop.set(data) ? .wallpaperSet : .failed
    }
    #endif

    private var outcomeTitle: Text {
        switch outcome {
        case .saved: Text("Saved to Photos")
        case .wallpaperSet: Text("Wallpaper Set")
        default: Text("Couldn't Save the Picture")
        }
    }

    @ViewBuilder
    private var outcomeMessage: some View {
        switch outcome {
        case .saved: Text("To use it, open it in Photos, tap Share, then Use as Wallpaper.")
        case .notAllowed: Text("Allow Melodica to add photos in Settings ▸ Privacy & Security ▸ Photos.")
        default: EmptyView()
        }
    }
}

/// Listening, asking to, or saying why there's nothing to draw. Its own view, so that the
/// progress doesn't redraw every picture.
private struct StudioWaiting: View {
    let model: StudioModel
    let style: StudioStyle
    let listen: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            if !model.isLoaded {
                ProgressView()
            } else if let listening = model.listening {
                Image(systemName: "waveform")
                    .font(.largeTitle)
                    .symbolEffect(.variableColor.iterative)
                    .foregroundStyle(.tint)
                Text(model.item.kind == .track ? "Listening to the song…" : "Listening to the album…")
                    .font(.subheadline.weight(.semibold))
                ProgressView(value: listening)
                    .frame(maxWidth: 160)
                if model.item.kind != .track {
                    Button("Cancel") { model.stopListening() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else if style.need == .lyrics {
                Image(systemName: "text.quote").font(.largeTitle).foregroundStyle(.secondary)
                Text(model.item.kind == .track ? "No lyrics for this song." : "Choose a single song to use its lyrics.")
            } else {
                Image(systemName: model.listenFailed ? "exclamationmark.triangle" : "ear")
                    .font(.largeTitle).foregroundStyle(.secondary)
                Text(model.listenFailed
                     ? "The music couldn't be read."
                     : "To draw this, Melodica reads the music from start to end, once.")
                Button(model.listenFailed ? "Try Again" : "Listen") { listen() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.tracks.isEmpty)
            }
        }
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .padding(20)
    }
}

/// The lock screen's date and time, roughly where iOS puts them. Never saved.
private struct ClockOverlay: View {
    let isLight: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            VStack(spacing: -width * 0.02) {
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: width * 0.052, weight: .semibold))
                Text(verbatim: "9:41")
                    .font(.system(size: width * 0.25, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isLight ? Color.black.opacity(0.75) : .white.opacity(0.92))
            .frame(maxWidth: .infinity)
            .padding(.top, proxy.size.height * 0.085)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
