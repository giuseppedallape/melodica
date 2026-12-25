import SwiftUI
import PlexKit

/// Full-screen player, laid out like Apple Music.
///
/// It zooms out of the mini player and back into it (the system zoom transition), and
/// closes pulled down by the cover or anywhere else. Three layouts share the transport controls:
/// - **Artwork**: a cover wider than the controls column; it relaxes when paused.
/// - **Lyrics**: the cover flies into a compact header; timed lyrics follow the song,
///   with an on-device translation under each line on request.
/// - **Queue**: same header; scrolling the list hides the controls to give it the
///   whole screen.
struct NowPlayingView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library: Library?
    @Environment(\.dismiss) private var dismiss
    @Environment(PageRouter.self) private var router: PageRouter?
    @Environment(AppSettings.self) private var settings
    @Environment(NetworkMonitor.self) private var network: NetworkMonitor?

    private enum Panel: String {
        case artwork, lyrics, queue
    }

    @State private var panel: Panel = .artwork
    /// How far the iPad's player has been pulled down.
    @State private var pullDown: CGFloat = 0
    @State private var isPadPlayer = false
    /// The iPad's wide player opens as it was left: with the lyrics, the queue or neither.
    @AppStorage("player.widePanel") private var widePanel = Panel.artwork.rawValue
    /// The queue list is scrolled: controls and header step aside.
    @State private var queueExpanded = false
    @State private var nextTaps = 0
    @State private var previousTaps = 0
    @State private var quality: AudioQuality?
    @State private var showsSignalPath = false
    @State private var palette: ArtworkPalette?
    /// The song's loudness, for the waveform seek bar.
    @State private var levels: [Float]?

    @Namespace private var namespace

    /// The presenter passes the colours it already has, so the player zooms open in colour.
    init(palette: ArtworkPalette? = nil) {
        _palette = State(initialValue: palette)
    }


    var body: some View {
        // Every element sits where Apple Music puts it, as a fraction of the screen
        // height (measured on its player), so proportions hold on every iPhone.
        GeometryReader { proxy in
            let size = proxy.size
            if Self.isSideways(size) {
                sidewaysLayout(size)
            } else if size.width > size.height * 1.15, size.width >= 900 {
                wideLayout(size)
            } else if size.width >= 700 {
                uprightPadLayout(size)
            } else {
                tallLayout(size)
            }
        }
        // The iPad's cover has no zoom to pull down: the player follows the finger and
        // goes when let go low enough, as Music's does. Lyrics and the queue scroll first.
        .gesture(
            DragGesture(minimumDistance: 20)
                .onChanged { drag in
                    guard isPadPlayer, drag.translation.height > abs(drag.translation.width) else { return }
                    pullDown = max(drag.translation.height, 0)
                }
                .onEnded { drag in
                    guard isPadPlayer else { return }
                    if pullDown > 160 || drag.predictedEndTranslation.height > 400 {
                        dismiss()
                    } else {
                        withAnimation(.spring(duration: 0.35)) { pullDown = 0 }
                    }
                },
            // The iPhone's is `pullDownToClose`.
            isEnabled: isPadPlayer
        )
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 && !Self.isSideways($0.size) } action: { isPadPlayer = $0 }
        .ignoresSafeArea()
        // Over the window's own.
        .presentsDeviceNotices(panelBackground: pageColor.mix(with: .black, by: 0.45))
        .presentsStudio()
        .fontDesign(look.typeface.design)
        .background { background }
        // The whole player moves when pulled down on the iPad, showing the app beneath.
        .offset(y: pullDown)
        // Also the presentation's own background, so the zoom never shows white. Not on
        // the iPad, where the pulled-down player uncovers the app.
        .presentationBackground { if !isPadPlayer { background } }
        .pullDownToClose(isEnabled: !isPadPlayer)
        .environment(\.colorScheme, .dark)
        // Over the window: its own questions, or they'd be asked behind it.
        .playlistEditing()
        .animation(.spring(duration: 0.45, bounce: 0.12), value: queueExpanded)
        .sheet(isPresented: $showsSignalPath) {
            // Set explicitly: the sheet inherits the player's dark scheme but would get
            // the system's light background, white at first and black once pulled up.
            SignalPathView(quality: quality)
                .softTopEdge()
                .scrollContentBackground(.hidden)
                .environment(\.colorScheme, .dark)
                .presentationBackground(pageColor.mix(with: .black, by: 0.45))
                .presentationDetents([.medium, .large])
        }
        .task(id: player.current?.artworkPath) {
            let path = player.current?.artworkPath
            if let cached = PaletteCache.shared.immediate(path) {
                palette = cached
            } else if let loaded = await PaletteCache.shared.palette(for: path, library: library) {
                palette = loaded
            }
        }
        .task(id: player.current?.ratingKey) {
            guard let track = player.current else { return }
            let loaded = if let library { await library.audioQuality(of: track) } else { track.audioQuality }
            withAnimation { quality = loaded }
        }
        // Fetched now (the library caches them), so the lyrics are there when opened.
        .task(id: player.current?.ratingKey) {
            if let track = player.current { _ = await library?.lyrics(for: track) }
        }
        // The waveform, when that's the seek bar's style.
        .task(id: WaveformRequest(track: player.current?.ratingKey, next: player.nextTrack?.ratingKey,
                                  wanted: look.seekBar == .waveform, mayStream: network?.isExpensive == false)) {
            guard look.seekBar == .waveform, let track = player.current else { return }
            let cache = WaveformCache.shared, next = player.nextTrack, mayStream = network?.isExpensive == false
            levels = cache.cached(track, library: library)
            if levels == nil {
                let loaded = await cache.levels(for: track, next: next, library: library, player: player, mayStream: mayStream)
                guard !Task.isCancelled, track.ratingKey == player.current?.ratingKey else { return }
                withAnimation { levels = loaded }
            }
            // The next one while this plays, so it's there from its first second.
            if let next, !Task.isCancelled {
                _ = await cache.levels(for: next, next: track, library: library, player: player, mayStream: mayStream)
            }
        }
        .onChange(of: panel) { _, _ in queueExpanded = false }
    }

    // MARK: Layouts

    /// An iPhone held sideways: wide, and too low for the iPad's layouts.
    private static func isSideways(_ size: CGSize) -> Bool {
        size.width > size.height && size.height < 500
    }

    /// iPhone held sideways, as Music: the cover on the left, everything else beside it.
    /// Lyrics and the queue take the right side, and the title and transport move under
    /// a smaller cover. Fractions of the screen, measured on Music's player.
    private func sidewaysLayout(_ size: CGSize) -> some View {
        let showsSide = panel != .artwork
        let left = size.width * 0.325
        let leftX = size.width * 0.246
        let right = size.width * 0.474
        let rightX = size.width * 0.691
        let cover = showsSide ? size.height * 0.42 : min(size.height * 0.702, left)
        let coverY = showsSide ? size.height * 0.33 : size.height * 0.5

        return ZStack(alignment: .topLeading) {
            grabber
                .position(x: size.width / 2, y: size.height * 0.066)

            artwork(pausedScale: 0.82)
                .frame(width: cover, height: cover)
                .contentShape(.rect)
                // Back to the big cover, as the small one does upright.
                .onTapGesture {
                    guard showsSide else { return }
                    withAnimation(.spring(duration: 0.45, bounce: 0.12)) { panel = .artwork }
                }
                .accessibilityElement()
                .accessibilityLabel(panel == .lyrics ? Text("Hide Lyrics") : Text("Hide Up Next"))
                .accessibilityAddTraits(.isButton)
                .accessibilityHidden(!showsSide)
                .position(x: leftX, y: coverY)

            titleRow
                .frame(width: showsSide ? left : right)
                .position(x: showsSide ? leftX : rightX, y: size.height * (showsSide ? 0.65 : 0.25))

            controls(isLow: true)
                .frame(width: showsSide ? left : right)
                .position(x: showsSide ? leftX : rightX, y: size.height * (showsSide ? 0.83 : 0.565))

            if showsSide {
                sidePanel(lyricsScale: 0.85)
                    .frame(width: right, height: size.height * 0.67, alignment: .top)
                    .position(x: rightX, y: size.height * 0.455)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                Group {
                    scrubber
                        .frame(width: right)
                        .position(x: rightX, y: size.height * 0.405)
                    #if os(iOS)
                    VolumeSlider()
                        .keepsItsDrags()
                        .frame(width: right)
                        .position(x: rightX, y: size.height * 0.675)
                    #endif
                }
                .transition(.opacity)
            }

            bottomBar
                .frame(width: right)
                .position(x: rightX, y: size.height * 0.86)
        }
        .frame(width: size.width, height: size.height)
    }

    /// iPhone, and iPad in portrait: everything in one column at Apple Music's heights.
    private func tallLayout(_ size: CGSize) -> some View {
        let column = min(size.width * 0.834, 520)      // title and controls
        let cover = min(size.width * 0.876, size.height * 0.405, 560)

        return ZStack(alignment: .top) {
            grabber
                .position(x: size.width / 2, y: size.height * 0.066)

            switch panel {
            case .artwork:
                artwork(pausedScale: 0.76)
                    .matchedGeometryEffect(id: "artwork", in: namespace)
                    .frame(width: cover, height: cover)
                    .position(x: size.width / 2, y: size.height * 0.095 + cover / 2)

                titleRow
                .frame(width: column)
                .position(x: size.width / 2, y: size.height * 0.575)

            case .lyrics:
                lyricsLayout
                    .frame(width: min(size.width * 0.876, 560))
                    .frame(height: size.height * 0.53, alignment: .top)
                    .position(x: size.width / 2, y: size.height * 0.095 + size.height * 0.265)

            case .queue:
                queueLayout
                    .frame(width: min(size.width * 0.876, 560))
                    .frame(height: queueExpanded ? size.height * 0.86 : size.height * 0.52, alignment: .top)
                    .position(x: size.width / 2, y: size.height * 0.095 + (queueExpanded ? size.height * 0.43 : size.height * 0.26))
            }

            if !(panel == .queue && queueExpanded) {
                transport(column: column, height: size.height)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// iPad held upright: the iPhone's column, its controls kept together at the bottom
    /// (the iPhone's heights would scatter them over a tall screen), shuffle and repeat
    /// beside them, and the cover, lyrics or queue filling what's left above.
    private func uprightPadLayout(_ size: CGSize) -> some View {
        let column = min(size.width * 0.74, 560)
        let bottomRow = size.height - max(size.height * 0.055, 52)
        let volume = bottomRow - 70
        let controlsY = volume - 84
        let scrubberY = controlsY - 82
        let titleY = scrubberY - 80
        let top = size.height * 0.095
        let coverRoom = titleY - 64 - top
        let cover = min(column * 1.06, coverRoom)
        let panelHeight = scrubberY - 52 - top

        return ZStack(alignment: .topLeading) {
            grabber
                .position(x: size.width / 2, y: size.height * 0.045)

            switch panel {
            case .artwork:
                artwork(pausedScale: 0.8)
                    .matchedGeometryEffect(id: "artwork", in: namespace)
                    .frame(width: cover, height: cover)
                    .position(x: size.width / 2, y: top + coverRoom / 2)
                titleRow(circled: true)
                    .frame(width: column)
                    .position(x: size.width / 2, y: titleY)
            case .lyrics:
                VStack(alignment: .leading, spacing: 8) {
                    compactHeader(circled: true)
                    LyricsPanel(accent: pageColor, sizeScale: 1.15, toolsOnTop: true)
                }
                .frame(width: column, height: panelHeight, alignment: .top)
                .position(x: size.width / 2, y: top + panelHeight / 2)
            case .queue:
                queueLayout(circled: true)
                    .frame(width: column, height: panelHeight, alignment: .top)
                    .position(x: size.width / 2, y: top + panelHeight / 2)
            }

            scrubber
                .frame(width: column)
                .position(x: size.width / 2, y: scrubberY)
            wideControls
                .frame(width: column)
                .position(x: size.width / 2, y: controlsY)
            #if os(iOS)
            VolumeSlider()
                .keepsItsDrags()
                .frame(width: column)
                .position(x: size.width / 2, y: volume)
            #endif
            bottomBar
                .frame(width: column)
                .position(x: size.width / 2, y: bottomRow)
        }
        .frame(width: size.width, height: size.height)
    }

    /// iPad in landscape, as Music on the iPad: the player on the left, lyrics or the
    /// queue beside it, their buttons at the bottom right. With neither open the player
    /// sits in the middle. Heights are Music's, as fractions of the screen.
    private func wideLayout(_ size: CGSize) -> some View {
        let showsSide = panel != .artwork
        let column = min(size.width * (showsSide ? 0.355 : 0.38), 560)
        // As big as the room above the title allows, never wider than the controls.
        let cover = min(column, size.height * 0.433)
        let x = showsSide ? size.width * 0.236 : size.width / 2
        let coverTop = size.height * 0.104

        return ZStack(alignment: .topLeading) {
            grabber
                .position(x: size.width / 2, y: size.height * 0.06)

            Group {
                artwork(pausedScale: 0.82)
                    .frame(width: cover, height: cover)
                    .position(x: x, y: coverTop + cover / 2)

                titleRow(circled: true)
                    .frame(width: column)
                    .position(x: x, y: coverTop + cover + size.height * 0.076)

                scrubber
                    .frame(width: column)
                    .position(x: x, y: coverTop + cover + size.height * 0.162)

                wideControls
                    .frame(width: column)
                    .position(x: x, y: size.height * 0.793)

                #if os(iOS)
                VolumeSlider()
                    .keepsItsDrags()
                    .frame(width: column)
                    .position(x: x, y: size.height * 0.88)
                #endif

                HStack {
                    RoutePicker()
                        .frame(width: 44, height: 44)
                    Spacer()
                }
                .frame(width: column)
                .position(x: x, y: size.height * 0.945)
            }

            if showsSide {
                sidePanel(lyricsScale: min(max(size.height * 0.046 / 30, 1), 1.6))
                    .frame(width: size.width * 0.476, height: size.height * 0.8, alignment: .top)
                    .position(x: size.width * 0.474 + size.width * 0.238, y: size.height * 0.08 + size.height * 0.4)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            HStack(spacing: 22) {
                if settings.showsEqualizerInPlayer { equalizerButton }
                panelButton(.lyrics, systemImage: "quote.bubble", label: "Lyrics")
                panelButton(.queue, systemImage: "list.bullet", label: "Up Next")
            }
            // One more button grows to the left: the other two keep their place.
            .position(x: size.width * 0.905 - (settings.showsEqualizerInPlayer ? 33 : 0), y: size.height * 0.945)
        }
        .frame(width: size.width, height: size.height)
        .onAppear { if panel == .artwork, let saved = Panel(rawValue: widePanel) { panel = saved } }
        .onChange(of: panel) { _, new in widePanel = new.rawValue }
    }

    /// Shuffle and repeat either side of the transport, as Music has them on the iPad.
    private var wideControls: some View {
        HStack(spacing: 0) {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(player.isShuffled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Shuffle"))
            .accessibilityAddTraits(player.isShuffled ? .isSelected : [])
            controls
            Button { player.cycleRepeatMode() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Repeat"))
        }
        .buttonStyle(.plain)
    }

    /// Lyrics or the queue, beside the player in the wide layout.
    @ViewBuilder
    private func sidePanel(lyricsScale: CGFloat) -> some View {
        switch panel {
        case .lyrics: LyricsPanel(accent: pageColor, sizeScale: lyricsScale, toolsOnTop: true)
        case .queue: QueuePanel(isExpanded: .constant(false))
        case .artwork: EmptyView()
        }
    }

    // MARK: Lyrics

    private var lyricsLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            compactHeader
            lyricsBody
        }
    }

    /// The lyrics themselves, with the translate button.
    private var lyricsBody: some View {
        LyricsPanel(accent: pageColor)
    }

    private var grabber: some View {
        Capsule()
            .fill(.secondary)
            .frame(width: 40, height: 5)
            .frame(width: 120, height: 30)
            .contentShape(.rect)
            .onTapGesture { dismiss() }
            .accessibilityLabel(Text("Close"))
            .accessibilityAddTraits(.isButton)
    }

    /// Small cover, titles, star and "…": the top of the lyrics and queue layouts.
    private var compactHeader: some View { compactHeader(circled: false) }

    private func compactHeader(circled: Bool) -> some View {
        HStack(spacing: 14) {
            // Back to the big cover, as in Music.
            Button {
                withAnimation(.spring(duration: 0.45, bounce: 0.12)) { panel = .artwork }
            } label: {
                ArtworkView(path: player.current?.artworkPath, size: 120, cornerRadius: 8)
                    .matchedGeometryEffect(id: "artwork", in: namespace)
                    .frame(width: 72)
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(panel == .lyrics ? Text("Hide Lyrics") : Text("Hide Up Next"))
            trackTitles(titleFont: .headline, subtitleFont: .subheadline, alignment: .leading)
            Spacer(minLength: 4)
            favoriteButton.circled(circled)
            moreMenu.circled(circled)
        }
    }

    /// Compact header, then the queue (which can take the whole screen when scrolled).
    private var queueLayout: some View { queueLayout(circled: false) }

    private func queueLayout(circled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !queueExpanded {
                compactHeader(circled: circled)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            QueuePanel(isExpanded: $queueExpanded)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    /// Progress, transport, volume and the bottom row at Apple Music's heights.
    private func transport(column: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            scrubber
            .frame(width: column)
            .position(x: column / 2, y: height * 0.663)

            controls
                .frame(width: column)
                .position(x: column / 2, y: height * 0.753)

            #if os(iOS)
            VolumeSlider()
                .keepsItsDrags()
                .frame(width: column)
                .position(x: column / 2, y: height * 0.86)
            #endif

            bottomBar
                .frame(width: column)
                .position(x: column / 2, y: height * 0.925)
        }
        .frame(width: column, height: height)
        .frame(maxWidth: .infinity)
    }

    /// Progress bar with the quality badge, which opens the signal path.
    private var scrubber: some View {
        // Read here: the scrubber's own closure wouldn't notice the quality arriving.
        let badge = PlayingQualityBadge(quality: quality, delivered: player.currentDeliveredQuality, isOptimized: player.currentTailoredRate != nil)
        return PlaybackScrubber(elapsed: player.elapsed, duration: player.duration, style: look.seekBar, levels: levels) {
            Button { showsSignalPath = true } label: {
                badge
            }
            .buttonStyle(.plain)
            .transition(.opacity)
            .accessibilityHint(Text("Shows the signal path"))
            .accessibilityIdentifier("nowPlaying.quality")
        } onSeek: {
            player.seek(to: $0)
        }
        .keepsItsDrags()
    }

    private func trackTitles(titleFont: Font, subtitleFont: Font, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Menu { goToMenu } label: {
                Text(player.current?.title ?? "")
                    .font(titleFont)
                    .lineLimit(1)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            Menu { goToMenu } label: {
                Text(player.current?.artistName ?? "")
                    .font(subtitleFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .contentTransition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: player.currentID)
    }

    /// Tapping the title or the artist asks where to go, so a stray tap doesn't leave
    /// the player.
    @ViewBuilder
    private var goToMenu: some View {
        if player.current?.parentRatingKey != nil {
            Button("Go to Album", systemImage: "square.stack") { goToAlbum() }
        }
        if player.current?.grandparentRatingKey != nil {
            Button("Go to Artist", systemImage: "music.microphone") { goToArtist() }
        }
    }

    /// The song's album, under the player: it slides away and the album is there.
    private func goToAlbum() {
        guard let track = player.current, let key = track.parentRatingKey else { return }
        open { server in
            try await server.item(key).map(PageRouter.Page.item)
        }
    }

    /// The song's artist (the track's own when it differs from the album's).
    private func goToArtist() {
        guard let track = player.current, let key = track.grandparentRatingKey else { return }
        let cover = track.artworkPath
        open { server in
            try await server.item(key).map { .artist(ArtistPage(artist: $0, fallbackArtwork: cover)) }
        }
    }

    private func open(_ page: @escaping (any MusicServer) async throws -> PageRouter.Page?) {
        guard let library, let router else { return }
        Task {
            guard let page = try? await page(library.server) else { return }
            dismiss()
            router.open(page)
        }
    }

    /// Title and artist with the star and "…": beside them on the left, or on either
    /// side when they're centred.
    private var titleRow: some View { titleRow(circled: false) }

    /// `circled`: the star and "…" on a soft disc each, as on the iPad.
    @ViewBuilder
    private func titleRow(circled: Bool) -> some View {
        let spacing: CGFloat = circled ? 14 : 4
        switch look.titleAlignment {
        case .leading:
            HStack(spacing: spacing) {
                trackTitles(titleFont: .title2.weight(.semibold), subtitleFont: .title3, alignment: .leading)
                Spacer(minLength: 8)
                favoriteButton.circled(circled)
                moreMenu.circled(circled)
            }
        case .center:
            HStack(spacing: spacing) {
                // Its room stays without the star, or the titles would be off centre.
                Color.clear
                    .frame(width: 44, height: 44)
                    .overlay { favoriteButton.circled(circled) }
                trackTitles(titleFont: .title2.weight(.semibold), subtitleFont: .title3, alignment: .center)
                    .frame(maxWidth: .infinity)
                moreMenu.circled(circled)
                    .frame(width: 44)
            }
        }
    }

    /// The cover in the chosen style; it relaxes when paused (a record stops turning
    /// instead).
    private func artwork(pausedScale: CGFloat) -> some View {
        let playing = player.isPlaying
        let relaxes = look.artwork != .vinyl
        return PlayerArtwork(
            path: player.current?.artworkPath,
            style: look.artwork,
            isPlaying: playing,
            halo: look.visualizer == .halo,
            haloColor: (palette?.backgroundColor ?? .white).mix(with: .white, by: 0.3)
        )
        .shadow(color: .black.opacity(playing ? 0.35 : 0.2), radius: playing ? 26 : 12, y: 12)
        .scaleEffect(playing || !relaxes ? 1 : pausedScale)
        .animation(.spring(duration: 0.55, bounce: 0.3), value: playing)
    }

    private var look: Look { settings.look }

    /// Star: favourite in Plex. Can be hidden (Settings ▸ Personalization): it's in "…" too.
    @ViewBuilder
    private var favoriteButton: some View {
        if look.showsFavorite, let track = player.current {
            if let library {
                let favorite = library.isFavorite(track)
                Button {
                    library.toggleFavorite(track)
                } label: {
                    Image(systemName: favorite ? "star.fill" : "star")
                        .font(.title2)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .light), trigger: favorite)
                .accessibilityLabel(favorite ? Text("Remove from Favorites") : Text("Add to Favorites"))
            }
        }
    }

    /// The track's "…" menu.
    @ViewBuilder
    private var moreMenu: some View {
        if let track = player.current {
            Menu {
                PlaybackMenu(item: track)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title2.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
        }
    }

    // MARK: Transport

    /// Previous, play/pause, next in the chosen style.
    private var controls: some View { controls(isLow: false) }

    /// `isLow`: little height to spare (the iPhone held sideways), so the glass circles are
    /// smaller, or they'd cover the times above and the volume below.
    private func controls(isLow: Bool) -> some View {
        let style = look.controls
        return HStack(spacing: style == .glass ? 26 : 0) {
            Button {
                previousTaps += 1
                player.previous()
            } label: {
                transportSymbol("backward.fill", style: style, isLow: isLow, bounce: previousTaps)
            }
            .accessibilityLabel(Text("Previous"))

            Button { player.togglePlayPause() } label: {
                playPauseLabel(style: style, isLow: isLow)
            }
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            .sensoryFeedback(.impact(weight: .light), trigger: player.isPlaying)

            Button {
                nextTaps += 1
                player.next()
            } label: {
                transportSymbol("forward.fill", style: style, isLow: isLow, bounce: nextTaps)
            }
            .disabled(!player.hasNext)
            .accessibilityLabel(Text("Next"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func transportSymbol(_ name: String, style: ControlsStyle, isLow: Bool, bounce: Int) -> some View {
        let symbol = Image(systemName: name).symbolEffect(.bounce.down, value: bounce)
        switch style {
        case .classic:
            symbol
                .font(.system(size: 34))
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(.rect)
        case .glass:
            symbol
                .font(.system(size: isLow ? 18 : 22))
                .frame(width: isLow ? 46 : 58, height: isLow ? 46 : 58)
                .glassEffect(.regular.interactive(), in: .circle)
        case .minimal:
            symbol
                .font(.system(size: 22, weight: .light))
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(.rect)
        }
    }

    @ViewBuilder
    private func playPauseLabel(style: ControlsStyle, isLow: Bool) -> some View {
        switch style {
        case .classic:
            PlayPauseGlyph(size: 54)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(.rect)
        case .glass:
            PlayPauseGlyph(size: isLow ? 26 : 34)
                .foregroundStyle(pageColor)
                .frame(width: isLow ? 58 : 78, height: isLow ? 58 : 78)
                .background(Circle().fill(.primary))
                .contentShape(.circle)
        case .minimal:
            PlayPauseGlyph(size: 36)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(.rect)
        }
    }

    /// Lyrics, the equalizer (unless hidden in Settings), AirPlay, Up Next.
    private var bottomBar: some View {
        HStack {
            panelButton(.lyrics, systemImage: "quote.bubble", label: "Lyrics")
            Spacer()
            if settings.showsEqualizerInPlayer {
                equalizerButton
                Spacer()
            }
            RoutePicker()
                .frame(width: 44, height: 44)
            Spacer()
            panelButton(.queue, systemImage: "list.bullet", label: "Up Next")
        }
    }

    private var equalizerButton: some View {
        PlayerEqualizerButton(background: pageColor.mix(with: .black, by: 0.45))
    }

    /// Opens a panel, or goes back to the cover when it's already open.
    private func panelButton(_ target: Panel, systemImage: String, label: LocalizedStringKey) -> some View {
        let isOn = panel == target
        return Button {
            withAnimation(.spring(duration: 0.5, bounce: 0.18)) {
                panel = isOn ? .artwork : target
            }
        } label: {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(isOn ? AnyShapeStyle(pageColor) : AnyShapeStyle(.secondary))
                .background {
                    if isOn {
                        Circle().fill(.secondary)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }

    // MARK: Background & dismissal

    private var pageColor: Color { (palette ?? .neutral).playerColor }

    /// The chosen backdrop (Settings ▸ Personalization), with its visualizer.
    private var background: some View {
        PlayerBackdrop(
            style: look.background,
            palette: palette,
            artworkPath: player.current?.artworkPath,
            isPlaying: player.isPlaying,
            visualizer: look.visualizer
        )
    }
}

private extension View {
    /// A soft disc behind a button of the title row.
    @ViewBuilder
    func circled(_ on: Bool) -> some View {
        if on {
            self.font(.title3.weight(.semibold))
                .background(.primary.opacity(0.14), in: .circle)
        } else {
            self
        }
    }
}

/// Reloads the waveform when the song changes or the style is switched on.
private struct WaveformRequest: Equatable {
    let track: String?
    let next: String?
    let wanted: Bool
    let mayStream: Bool
}
