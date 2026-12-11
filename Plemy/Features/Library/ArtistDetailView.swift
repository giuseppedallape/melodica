import SwiftUI
import PlexKit
import Translation

/// An artist, Apple Music style: a full-bleed photo fading into the page colour, the name
/// over it, then popular songs, the latest release, the albums and the biography.
struct ArtistDetailView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.isWide) private var isWide

    let artist: PlexMetadata

    @State private var palette: ArtworkPalette?
    @State private var showsAbout = false
    /// The name moves to the bar once the photo has scrolled away.
    @State private var showsTitle = false
    @State private var page: Page?
    @State private var loadError: String?

    /// Shown when Plex has no photo of the artist (the album we came from, say).
    private let fallbackArtwork: String?

    init(artist: PlexMetadata, fallbackArtwork: String? = nil) {
        self.artist = artist
        self.fallbackArtwork = fallbackArtwork
        _palette = State(initialValue: PaletteCache.shared.immediate(artist.thumb ?? fallbackArtwork))
    }

    private struct Page {
        let albums: [PlexMetadata]
        let popular: [PlexMetadata]
        let details: PlexMetadata?

        var summary: String? {
            guard let text = details?.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
    }

    var body: some View {
        // Photo, name and buttons come from the artist we already have: the page appears
        // whole at once, and the sections fade in below when they arrive.
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                hero
                if let page {
                    // With a single album, the Albums row already says it all.
                    let latest = page.albums.count > 1 ? page.albums.first : nil
                    if isWide {
                        // Side by side, as in Apple Music on the iPad and Mac.
                        HStack(alignment: .top, spacing: 28) {
                            if let latest {
                                latestRelease(latest)
                                    .frame(width: 320)
                            }
                            if !page.popular.isEmpty {
                                popularSongs(page.popular)
                            }
                        }
                        .padding(.horizontal, margin)
                    } else {
                        if !page.popular.isEmpty {
                            popularSongs(page.popular)
                                .padding(.horizontal, margin)
                        }
                        if let latest {
                            latestRelease(latest)
                                .padding(.horizontal, margin)
                        }
                    }
                    if !page.albums.isEmpty {
                        albums(page.albums)
                    }
                    if let summary = page.summary {
                        about(summary)
                            .frame(maxWidth: isWide ? 760 : .infinity, alignment: .leading)
                            .padding(.horizontal, margin)
                    }
                } else {
                    LoadingSection(error: loadError) { await reload() }
                }
            }
            .padding(.bottom, 32)
            .animation(.easeOut(duration: 0.3), value: page == nil)
        }
        .ignoresSafeArea(edges: .top)
        .scrollEdgeEffectHidden(!showsTitle, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .sheet(isPresented: $showsAbout) {
            AboutArtistSheet(artistKey: artist.ratingKey, name: artist.title, summary: summary ?? "", details: page?.details, palette: palette ?? .neutral)
        }
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(artist.title)
                    .font(.headline)
                    .opacity(showsTitle ? 1 : 0)
            }
        }
        #endif
        .toolbarTitleDisplayMode(.inline)
        .playbackToolbarMenu(for: artist)
        #if os(iOS)
        .artworkTinted(palette)
        #endif
        .task {
            if page == nil { await reload() }
        }
        .task(id: heroPath) {
            // Re-run when the hero changes (no photo: the first album's cover, once loaded).
            guard palette == nil else { return }
            palette = await PaletteCache.shared.palette(for: heroPath, library: library)
        }
    }

    /// From the loaded details, or the artist we were given when it carries one.
    private var summary: String? {
        page?.summary ?? artist.summary.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func reload() async {
        loadError = nil
        do {
            page = try await load()
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func load() async throws -> Page {
        let server = library.server
        let section = library.section
        async let details = try? server.metadata(artist.ratingKey)
        async let popular = (try? server.popularTracks(of: artist.ratingKey, in: section)) ?? []
        let albums = try await server.children(of: artist.ratingKey)
            .sorted { ($0.originallyAvailableAt ?? String($0.year ?? 0)) > ($1.originallyAvailableAt ?? String($1.year ?? 0)) }
        return Page(albums: albums, popular: await popular, details: await details)
    }

    // MARK: Hero

    @ViewBuilder
    private var hero: some View {
        #if os(macOS)
        macHero
        #else
        photoHero
        #endif
    }

    private var photoHero: some View {
        VStack(spacing: 18) {
            ArtworkView(path: heroPath, size: isWide ? 1200 : 440, cornerRadius: 0, showsBorder: false, aspectRatio: heroAspectRatio, cropAlignment: .top)
                .frame(maxWidth: .infinity)
                // Pull down: the photo stretches instead of leaving a gap.
                .visualEffect { content, proxy in
                    let overscroll = max(proxy.frame(in: .scrollView(axis: .vertical)).minY, 0)
                    return content.scaleEffect(1 + overscroll / max(proxy.size.height, 1), anchor: .bottom)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: isWide ? 0.4 : 0.55),
                            .init(color: pageColor.opacity(0.7), location: 0.82),
                            .init(color: pageColor, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: isWide ? .bottomLeading : .bottom) {
                    if isWide { wideHeroTitle } else { compactHeroTitle }
                }
                .onGeometryChange(for: Bool.self) { proxy in
                    proxy.frame(in: .scrollView(axis: .vertical)).maxY < 100
                } action: { scrolledPast in
                    withAnimation(.easeInOut(duration: 0.2)) { showsTitle = scrolledPast }
                }
            if !isWide {
                heroButtons
            }
        }
    }

    /// Square on the iPhone; a wide banner where there's room, so the page below shows.
    private var heroAspectRatio: CGFloat {
        guard isWide else { return 1 }
        #if os(macOS)
        return 2.4
        #else
        return 2.6
        #endif
    }

    private var margin: CGFloat { PageMargin.horizontal(isWide: isWide) }

    private var compactHeroTitle: some View {
        Text(artist.title)
            .font(.system(size: 40, weight: .bold))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .shadow(color: .black.opacity(0.25), radius: 8)
            .padding(.horizontal, 24)
    }

    /// The name at the bottom left with Play beside it, Shuffle and About on the right.
    private var wideHeroTitle: some View {
        HStack(alignment: .center, spacing: 18) {
            Text(artist.title)
                .font(.system(size: Self.wideTitleSize, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.25), radius: 8)
            playButton(diameter: Self.widePlaySize)
            Spacer(minLength: 12)
            RoundGlassButton(title: "Shuffle", systemImage: "shuffle") {
                playAll(shuffled: true)
            }
            aboutButton(diameter: RoundGlassButton.defaultDiameter)
        }
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
    }

    /// The artist's photo, else a cover of theirs.
    private var heroPath: String? {
        artist.thumb ?? fallbackArtwork ?? page?.albums.first?.artworkPath
    }

    private var pageColor: Color { (palette ?? .neutral).backgroundColor }

    private var heroButtons: some View {
        HStack(spacing: 28) {
            aboutButton(diameter: 54)
            playButton(diameter: 78)
            RoundGlassButton(title: "Shuffle", systemImage: "shuffle", diameter: 54) {
                playAll(shuffled: true)
            }
        }
    }

    #if os(macOS)
    private static let wideTitleSize: CGFloat = 44
    private static let widePlaySize: CGFloat = 46
    #else
    private static let wideTitleSize: CGFloat = 52
    private static let widePlaySize: CGFloat = 56
    #endif

    private func aboutButton(diameter: CGFloat) -> some View {
        RoundGlassButton(title: "About", systemImage: "info", diameter: diameter) {
            showsAbout = true
        }
        .disabled(summary == nil)
        .opacity(summary == nil ? 0.5 : 1)
    }

    private func playButton(diameter: CGFloat) -> some View {
        Button {
            playAll(shuffled: false)
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: diameter * 0.38, weight: .bold))
                .foregroundStyle(pageColor)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill((palette ?? .neutral).isLight ? Color.black : .white))
                .contentShape(.circle)
        }
        .buttonStyle(.pressableCard)
        .accessibilityLabel(Text("Play"))
    }

    #if os(macOS)
    // MARK: Mac hero

    /// As on an artist's profile: their backdrop as a wide banner, the photo in a circle
    /// overlapping its lower edge with the name beside it, and the buttons on the right.
    /// The page itself stays the window's colour, like the list beside it.
    private var macHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            banner
            HStack(alignment: .top, spacing: 24) {
                ArtworkView(path: artist.thumb ?? heroPath, size: 180, isCircle: true, showsBorder: false)
                    .frame(width: Self.portraitSize, height: Self.portraitSize)
                    .padding(5)
                    .background(Circle().fill(.background))
                    .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                    // Half over the banner; the text beside it always starts below.
                    .padding(.top, -Self.portraitSize / 2 - 5)
                    .accessibilityHidden(true)
                // The buttons go under the name rather than squeezing it.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        macTitle.fixedSize()
                        Spacer(minLength: 0)
                        macButtons
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        macTitle
                        macButtons
                    }
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, margin)
        }
    }

    private var macTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(artist.title)
                .font(.system(size: 36, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if let genres = genreLine {
                Text(genres)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var macButtons: some View {
        HStack(spacing: 12) {
            Button {
                playAll(shuffled: false)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .fontWeight(.semibold)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            RoundGlassButton(title: "Shuffle", systemImage: "shuffle") {
                playAll(shuffled: true)
            }
            aboutButton(diameter: RoundGlassButton.defaultDiameter)
        }
        .fixedSize()
    }

    private static let portraitSize: CGFloat = 150

    /// The artist's backdrop from Plex. Without one, their photo blurred into a wash of
    /// its colours: never a portrait stretched to a banner.
    private var banner: some View {
        Color.clear
            .frame(height: 300)
            .frame(maxWidth: .infinity)
            .overlay {
                if let art = artist.art ?? page?.details?.art {
                    ArtworkView(path: art, size: 1200, cornerRadius: 0, showsBorder: false, aspectRatio: 16 / 9)
                        .scaledToFill()
                } else {
                    ArtworkView(path: heroPath, size: 300, cornerRadius: 0, showsBorder: false)
                        .scaledToFill()
                        .blur(radius: 50, opaque: true)
                        .saturation(1.3)
                        .overlay(Color.black.opacity(0.12))
                }
            }
            .overlay {
                // A soft shade at the top for the toolbar and at the bottom for depth.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.25), location: 0),
                        .init(color: .clear, location: 0.3),
                        .init(color: .clear, location: 0.7),
                        .init(color: .black.opacity(0.18), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            // Pull down: the banner stretches instead of leaving a gap.
            .visualEffect { content, proxy in
                let overscroll = max(proxy.frame(in: .scrollView(axis: .vertical)).minY, 0)
                return content.scaleEffect(1 + overscroll / max(proxy.size.height, 1), anchor: .bottom)
            }
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.frame(in: .scrollView(axis: .vertical)).maxY < 60
            } action: { scrolledPast in
                withAnimation(.easeInOut(duration: 0.2)) { showsTitle = scrolledPast }
            }
            .accessibilityHidden(true)
    }

    /// "Progressive Rock · Art Rock"
    private var genreLine: String? {
        let genres = (page?.details?.genres ?? artist.genres)?.prefix(2).map(\.tag) ?? []
        return genres.isEmpty ? nil : genres.joined(separator: " · ")
    }
    #endif

    // MARK: Sections

    private func popularSongs(_ tracks: [PlexMetadata]) -> some View {
        let shown = Array(tracks.prefix(isWide ? 8 : 5))
        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Top Songs")
            if isWide {
                // In columns, as in Apple Music where there's room.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 28, alignment: .top)], alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, track in
                        VStack(spacing: 0) {
                            popularRow(track, at: index, in: tracks)
                            Divider().padding(.leading, 60)
                        }
                    }
                }
            } else {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, track in
                    popularRow(track, at: index, in: tracks)
                    if index < shown.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
        }
    }

    private func popularRow(_ track: PlexMetadata, at index: Int, in tracks: [PlexMetadata]) -> some View {
        HStack(spacing: 4) {
            Button {
                player.play(Array(tracks), startingAt: index)
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(path: track.artworkPath, size: 48, cornerRadius: 6)
                        .frame(width: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .lineLimit(1)
                            .foregroundStyle(player.current?.id == track.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        Text(Self.albumLine(track))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Menu {
                PlaybackMenu(item: track)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
        }
        .padding(.vertical, 4)
        .playbackContextMenu(for: track)
    }

    private func latestRelease(_ album: PlexMetadata) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Latest Release")
            PlexLink(item: album, context: "latestRelease") {
                HStack(spacing: 14) {
                    ArtworkView(path: album.artworkPath, size: 110, cornerRadius: 8)
                        .frame(width: 110)
                        .zoomSourceHere()
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                    VStack(alignment: .leading, spacing: 3) {
                        if let date = releaseDate(album) {
                            Text(date, format: .dateTime.day().month(.wide).year())
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                        }
                        Text(album.title)
                            .font(.headline)
                            .lineLimit(2)
                        if let count = album.leafCount {
                            Text("\(count) songs")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .playbackContextMenu(for: album)
        }
    }

    private func albums(_ albums: [PlexMetadata]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Albums")
                .padding(.horizontal, margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        PlexLink(item: album, context: "artistAlbums") {
                            AlbumCard(album: album, showsArtist: false)
                                .frame(width: 160)
                        }
                        .buttonStyle(.pressableCard)
                        .playbackContextMenu(for: album)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    private func about(_ summary: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("About \(artist.title)")
            Button {
                showsAbout = true
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(summary)
                        .lineLimit(5)
                        .multilineTextAlignment(.leading)
                    Text("More")
                        .fontWeight(.semibold)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
        }
    }

    /// "Album · 2018"
    private static func albumLine(_ track: PlexMetadata) -> String {
        var parts: [String] = []
        if let album = track.parentTitle { parts.append(album) }
        if let year = track.parentYear { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.title2.bold())
    }

    private func releaseDate(_ album: PlexMetadata) -> Date? {
        guard let raw = album.originallyAvailableAt else { return nil }
        return try? Date(raw, strategy: .iso8601.year().month().day())
    }

    private func playAll(shuffled: Bool) {
        Task {
            guard let tracks = try? await library.server.allTracks(of: artist.ratingKey) else { return }
            player.play(tracks, shuffled: shuffled)
        }
    }
}

/// The full biography, with genres when Plex has them, in the artist page's colours.
/// Plex writes biographies in English: a button translates them on the device.
private struct AboutArtistSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    let artistKey: String
    let name: String
    let summary: String
    let details: PlexMetadata?
    /// Set explicitly: the sheet would otherwise inherit the page's light text but get
    /// the system's light background once pulled up, and the text would vanish.
    let palette: ArtworkPalette

    @State private var sourceLanguage: Locale.Language?
    @State private var translation: String?
    @State private var showsTranslation = false
    @State private var translationConfig: TranslationSession.Configuration?

    private var cacheKey: String { "bio-\(artistKey)" }
    private var paragraphs: [String] {
        summary.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let genres = details?.genres, !genres.isEmpty {
                        Text(genres.map(\.tag).joined(separator: " · "))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if showsTranslation, translation == nil {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                    Text(showsTranslation ? (translation ?? summary) : summary)
                        .textSelection(.enabled)
                        .opacity(showsTranslation && translation == nil ? 0.4 : 1)
                        .contentTransition(.opacity)
                }
                .padding()
            }
            .navigationTitle(name)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if sourceLanguage != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) { showsTranslation.toggle() }
                            if showsTranslation, translation == nil, let sourceLanguage {
                                translationConfig = .init(source: sourceLanguage, target: TranslationSupport.target)
                            }
                        } label: {
                            Label(showsTranslation ? "Show Original" : "Translate", systemImage: "translate")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .task {
            if let cached = library.translations[cacheKey]?[0] { translation = cached }
            sourceLanguage = await TranslationSupport.sourceLanguage(of: summary)
        }
        .translationTask(translationConfig) { session in
            let pieces = Dictionary(uniqueKeysWithValues: paragraphs.enumerated().map { ($0.offset, $0.element) })
            let translated = await TranslationSupport.translate(pieces, with: session)
            guard !translated.isEmpty else { return }
            let text = pieces.keys.sorted().map { translated[$0] ?? pieces[$0] ?? "" }.joined(separator: "\n\n")
            library.translations[cacheKey] = [0: text]
            withAnimation(.easeInOut(duration: 0.3)) { translation = text }
        }
        .environment(\.colorScheme, palette.isLight ? .light : .dark)
        .tint(palette.isLight ? Color.black : Color.white)
        .presentationBackground(palette.backgroundColor)
        .presentationDetents([.medium, .large])
    }
}
