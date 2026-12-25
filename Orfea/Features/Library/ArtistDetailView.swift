import SwiftUI
import PlexKit
import Translation

/// An artist, Apple Music style: a full-bleed photo fading into the page colour, the name
/// over it, then popular songs, the latest release, the albums, singles and live records, and the biography.
struct ArtistDetailView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.isWide) private var isWide
    @Environment(\.isDesktop) private var isDesktop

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
        /// Every release, newest first: albums, singles and live records.
        let albums: [PlexMetadata]
        let popular: [PlexMetadata]
        var details: PlexMetadata?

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
                    ForEach(ReleaseKind.allCases, id: \.self) { kind in
                        let releases = page.albums.filter { $0.releaseKind == kind }
                        if !releases.isEmpty {
                            ArtistAlbumsSection(artist: artist, kind: kind, albums: releases, margin: margin)
                        }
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
        #if os(iOS)
        // The photo runs up under the bar (in the Mac's window the portrait stays below it).
        .ignoresSafeArea(edges: isDesktop ? [] : .top)
        #endif
        .scrollEdgeEffectHidden(!showsTitle, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .sheet(isPresented: $showsAbout) {
            AboutArtistSheet(artistKey: artist.ratingKey, name: artist.title, summary: summary ?? "", details: page?.details, palette: palette ?? .neutral)
                .softTopEdge()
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
        .artworkTinted(palette)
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
            // The server may look the biography up on the internet: the page doesn't wait for it.
            async let details = try? library.server.item(artist.ratingKey)
            page = try await load()
            page?.details = await details
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func load() async throws -> Page {
        let server = library.server
        async let popular = (try? server.popularTracks(of: artist.ratingKey, limit: 10)) ?? []
        let albums = try await server.albums(ofArtist: artist.ratingKey)
            .sorted { ($0.originallyAvailableAt ?? String($0.year ?? 0)) > ($1.originallyAvailableAt ?? String($1.year ?? 0)) }
        return Page(albums: albums, popular: await popular)
    }

    // MARK: Hero

    @ViewBuilder
    private var hero: some View {
        if isDesktop { macHero } else { phoneHero }
    }

    /// As in Music on the Mac when there's no banner: the portrait in a circle, sharp at
    /// any size of photo, the name and the buttons beside it; the photo's colour behind
    /// (the page's wash) rather than the photo blown up.
    private var macHero: some View {
        Group {
            if isWide {
                HStack(alignment: .center, spacing: 28) {
                    portrait(side: 190)
                    heroText(alignment: .leading)
                    Spacer(minLength: 0)
                }
            } else {
                // A narrow page (an iPad upright, beside the sidebar and the column): the
                // portrait over the name and the buttons, all centred.
                VStack(spacing: 16) {
                    portrait(side: 160)
                    heroText(alignment: .center)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, margin)
        .padding(.top, 12)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.frame(in: .scrollView(axis: .vertical)).maxY < 100
        } action: { scrolledPast in
            withAnimation(.easeInOut(duration: 0.2)) { showsTitle = scrolledPast }
        }
    }

    private func portrait(side: CGFloat) -> some View {
        ArtworkView(path: heroPath, size: 400, isCircle: true, showsBorder: false)
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
    }

    private func heroText(alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .center ? .center : .leading
        return VStack(alignment: alignment, spacing: 14) {
            Text(artist.title)
                .font(.system(size: isWide ? Self.wideTitleSize : 36, weight: .bold))
                .multilineTextAlignment(textAlignment)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            if let summary = page?.summary {
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(2)
                    .frame(maxWidth: 560, alignment: alignment == .center ? .center : .leading)
            }
            HStack(spacing: 12) {
                PlayCapsuleButton(palette: palette) { playAll(shuffled: false) }
                RoundGlassButton(title: "Shuffle", systemImage: "shuffle") {
                    playAll(shuffled: true)
                }
                aboutButton(diameter: RoundGlassButton.defaultDiameter)
            }
        }
    }

    private var phoneHero: some View {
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
                        gradient: .fade(to: pageColor, in: (isWide ? 0.35 : 0.5)...0.98),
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

    /// How to translate it; nil when there's nothing to translate.
    @State private var possible: TranslationSession.Configuration?
    /// The paragraphs translated so far, by original.
    @State private var translations: [String: String] = [:]
    @State private var isTranslating = false
    @State private var showsTranslation = false
    @State private var translationConfig: TranslationSession.Configuration?

    private var cacheKey: String { "bio-\(artistKey)" }
    private var paragraphs: [String] {
        summary.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Paragraphs turn into the translation as each one is ready.
    private var shownText: String {
        guard showsTranslation, !translations.isEmpty else { return summary }
        return paragraphs.map { translations[$0] ?? $0 }.joined(separator: "\n\n")
    }

    private func translate() {
        guard let possible, paragraphs.contains(where: { translations[$0] == nil }) else { return }
        isTranslating = true
        translationConfig = possible.restarting(translationConfig)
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
                    if showsTranslation, isTranslating {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                    Text(shownText)
                        .textSelection(.enabled)
                        .opacity(showsTranslation && isTranslating && translations.isEmpty ? 0.4 : 1)
                        .contentTransition(.opacity)
                }
                .padding()
            }
            .navigationTitle(name)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if possible != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) { showsTranslation.toggle() }
                            if showsTranslation { translate() }
                        } label: {
                            Label(showsTranslation ? "Show Original" : "Translate", systemImage: "translate")
                        }
                    }
                }
                #if os(iOS)
                // Not the tinted button of a confirmation: it only closes.
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
                #else
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                }
                #endif
            }
        }
        .task {
            translations = await library.keptTranslations(of: cacheKey)
            possible = await TranslationSupport.configuration(for: summary)
        }
        .translationTask(translationConfig) { session in
            do {
                try await library.translate(paragraphs, of: cacheKey, with: session) { text, translation in
                    withAnimation(.easeInOut(duration: 0.3)) { translations[text] = translation }
                }
            } catch {
                guard !Task.isCancelled else { return }
                if TranslationSupport.refused(translationConfig) {
                    possible = await TranslationSupport.configuration(for: summary)
                    translate()
                    return
                }
            }
            withAnimation(.easeInOut(duration: 0.3)) { isTranslating = false }
        }
        .environment(\.colorScheme, palette.isLight ? .light : .dark)
        .tint(palette.isLight ? Color.black : Color.white)
        .presentationBackground(palette.backgroundColor)
        .presentationDetents([.medium, .large])
    }
}
