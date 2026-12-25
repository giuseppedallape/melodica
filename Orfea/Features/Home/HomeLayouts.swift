import SwiftUI
import PlexKit

// MARK: - Component

/// One Home component: its header, then its items in the chosen style. Shows nothing
/// while it has nothing (unless it's a preview, which says so).
struct HomeComponentView: View {
    @Environment(Library.self) private var library
    let component: HomeComponent
    var isPreview = false

    var body: some View {
        if let shelf = library.home.shelf(for: component), !shelf.items.isEmpty {
            content(shelf)
        } else if isPreview {
            placeholder(isLoading: library.home.isWaiting(for: [component]))
        }
    }

    @ViewBuilder
    private func content(_ shelf: HomeShelf) -> some View {
        let context = component.id.uuidString
        let items = shelf.items
        switch component.style {
        case .hero:
            VStack(alignment: .leading, spacing: 10) {
                if component.kind != .featured { header(shelf) }
                FeaturedCarousel(
                    items: items.indices.map { index in
                        FeaturedCarousel.Item(
                            caption: index < shelf.captions.count ? LocalizedStringKey(shelf.captions[index]) : component.kind.title,
                            album: items[index]
                        )
                    },
                    context: context
                )
            }
        case .spotlight:
            if let album = items.first { SpotlightCard(album: album) }
        default:
            VStack(alignment: .leading, spacing: 12) {
                header(shelf)
                switch component.style {
                case .coverFlow: CoverFlowLayout(items: items, context: context, size: component.size, note: note(shelf))
                case .grid: GridLayout(items: items, context: context, size: component.size, note: note(shelf))
                case .mosaic: MosaicLayout(items: items, context: context)
                case .list: ChartLayout(items: items, context: context, note: note(shelf))
                case .vinyl: VinylLayout(items: items, context: context, size: component.size)
                default: CarouselLayout(items: items, context: context, size: component.size, note: note(shelf))
                }
            }
        }
    }

    private func header(_ shelf: HomeShelf) -> some View {
        let heading = component.heading(resolved: shelf.resolved, allTime: shelf.isAllTime)
        return HomeHeader(eyebrow: heading.eyebrow, title: heading.title, songs: component.itemKind == .songs ? shelf.items : nil)
    }

    /// Plays in the period, or the year it was played.
    private func note(_ shelf: HomeShelf) -> (PlexMetadata) -> Text? {
        if !shelf.plays.isEmpty {
            return { item in shelf.plays[item.ratingKey].map { Text("\($0) plays") } }
        }
        if !shelf.dates.isEmpty {
            let format: Date.FormatStyle = shelf.datesAreMonths ? .dateTime.month(.abbreviated).year() : .dateTime.year()
            return { item in shelf.dates[item.ratingKey].map { Text($0, format: format) } }
        }
        return { _ in nil }
    }

    private func placeholder(isLoading: Bool) -> some View {
        VStack(spacing: 8) {
            if isLoading {
                ProgressView()
            } else {
                Image(systemName: component.kind.systemImage)
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("Nothing to show yet")
                    .font(.headline)
                Text("It fills up as you listen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }
}

// MARK: - Header

extension HomeComponent {
    /// The small line above the title and the title: "Genre of the Day" / "Rock".
    func heading(resolved: String?, allTime: Bool = false) -> (eyebrow: LocalizedStringKey?, title: Text) {
        let automatic: (LocalizedStringKey?, Text) = switch kind {
        case .mostPlayed: ("Most Played", Text(allTime ? rankedTitle(.allTime) : rankedTitle))
        case .onThisDay: ("On This Day", Text(Date.now.formatted(.dateTime.day().month(.wide))))
        case .genre:
            (genre == nil ? "Genre of the Day" : "Genre", resolved.map { Text(verbatim: $0) } ?? Text("Genre"))
        case .decade:
            (decade == nil ? "Decade of the Day" : "Decade",
             (decade ?? resolved.flatMap { Int($0) }).map(Self.decadeName) ?? Text("Decade"))
        default: (nil, Text(kind.title))
        }
        return (automatic.0, name.isEmpty ? automatic.1 : Text(verbatim: name))
    }

    /// For lists of components, where nothing has loaded: "Genre of the Day".
    var listTitle: Text {
        if !name.isEmpty { return Text(verbatim: name) }
        return switch kind {
        case .mostPlayed: Text(rankedTitle)
        case .genre: genre.map { Text(verbatim: $0) } ?? Text("Genre of the Day")
        case .decade: decade.map(Self.decadeName) ?? Text("Decade of the Day")
        default: Text(kind.title)
        }
    }

    private var rankedTitle: LocalizedStringKey { rankedTitle(period) }

    private func rankedTitle(_ period: HomePeriod) -> LocalizedStringKey {
        switch (content, period) {
        case (.artists, .week): "This Week's Artists"
        case (.artists, .month): "This Month's Artists"
        case (.artists, .year): "This Year's Artists"
        case (.artists, .allTime): "All-Time Artists"
        case (.songs, .week): "This Week's Songs"
        case (.songs, .month): "This Month's Songs"
        case (.songs, .year): "This Year's Songs"
        case (.songs, .allTime): "All-Time Songs"
        case (_, .week): "This Week's Albums"
        case (_, .month): "This Month's Albums"
        case (_, .year): "This Year's Albums"
        case (_, .allTime): "All-Time Albums"
        }
    }

    /// "The ’80s", "The 2000s".
    static func decadeName(_ year: Int) -> Text {
        let short = year < 2000 ? "’" + String(format: "%02d", year % 100) : String(year)
        return Text("The \(short)s")
    }
}

struct HomeHeader: View {
    @Environment(PlayerModel.self) private var player
    let eyebrow: LocalizedStringKey?
    let title: Text
    /// For songs: a shuffle button.
    var songs: [PlexMetadata]?

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                if let eyebrow {
                    Text(eyebrow)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                }
                title
                    .font(.title2.bold())
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            if let songs, !songs.isEmpty {
                Button {
                    player.play(songs, shuffled: true)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .labelStyle(.iconOnly)
                        .font(.headline)
                }
                .tint(.accentColor)
            }
        }
        .padding(.horizontal, ShelfMetrics.margin)
    }
}

// MARK: - Items

/// Songs play the list from there; anything else opens its page.
private struct HomeItemButton<Label: View>: View {
    @Environment(PlayerModel.self) private var player
    let items: [PlexMetadata]
    let index: Int
    let context: String
    @ViewBuilder let label: () -> Label

    var body: some View {
        let item = items[index]
        Group {
            if item.kind == .track {
                Button {
                    player.play(items, startingAt: index)
                } label: {
                    label()
                }
            } else {
                PlexLink(item: item, context: context, label: label)
            }
        }
        .buttonStyle(.pressableCard)
        .playbackContextMenu(for: item)
    }
}

extension PlexMetadata {
    var isArtist: Bool { kind == .artist }

    /// The line under the title on a card.
    var cardSubtitle: String? {
        switch kind {
        case .artist: nil
        case .playlist: leafCount.map { String(localized: "\($0) songs") }
        default: artistName
        }
    }
}

/// A cover (round for artists) with its title and subtitle, and a note badge.
private struct HomeCard: View {
    let item: PlexMetadata
    /// Fixed width in a row; `nil` fills a grid cell.
    var width: CGFloat?
    var note: Text?

    var body: some View {
        VStack(alignment: item.isArtist ? .center : .leading, spacing: 6) {
            ArtworkView(path: item.artworkPath, size: (width ?? 180) * 1.2, isCircle: item.isArtist)
                .zoomSourceHere()
                .overlay(alignment: .topLeading) {
                    if let note {
                        note
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: .capsule)
                            .environment(\.colorScheme, .dark)
                            .padding(6)
                    }
                }
            VStack(alignment: item.isArtist ? .center : .leading, spacing: 1) {
                Text(item.title)
                    .font(AlbumCard.font)
                    .lineLimit(1)
                if let subtitle = item.cardSubtitle {
                    Text(subtitle)
                        .font(AlbumCard.font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .contentShape(.rect)
    }
}

private enum HomeMetrics {
    #if os(macOS)
    static let card: CGFloat = 176
    static let spacing: CGFloat = 20
    #else
    static let card: CGFloat = 156
    static let spacing: CGFloat = 14
    #endif
}

// MARK: - Carousel

private struct CarouselLayout: View {
    let items: [PlexMetadata]
    let context: String
    let size: HomeSize
    let note: (PlexMetadata) -> Text?

    var body: some View {
        ShelfScrollView {
            LazyHStack(alignment: .top, spacing: HomeMetrics.spacing) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HomeItemButton(items: items, index: index, context: context) {
                        HomeCard(item: item, width: HomeMetrics.card * size.scale, note: note(item))
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

// MARK: - Cover Flow

/// The covers turned in 3D around the one in the middle, standing on a glossy floor;
/// the middle one's name underneath.
private struct CoverFlowLayout: View {
    let items: [PlexMetadata]
    let context: String
    let size: HomeSize
    let note: (PlexMetadata) -> Text?

    @State private var centered: String?
    @State private var width: CGFloat = 0
    @State private var isHovered = false
    @Environment(\.isDesktop) private var isDesktop

    private var side: CGFloat {
        #if os(macOS)
        210 * size.scale
        #else
        190 * size.scale
        #endif
    }

    var body: some View {
        let current = items.first { $0.id == centered } ?? items.first
        VStack(spacing: 4) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: -side * 0.12) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        cover(item, index: index, isCurrent: item.id == current?.id)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .rotation3DEffect(
                                    .degrees(phase.value * -52),
                                    axis: (x: 0, y: 1, z: 0),
                                    anchor: phase.value < 0 ? .trailing : .leading,
                                    perspective: 0.55
                                )
                                .scaleEffect(1 - min(abs(phase.value), 1) * 0.16)
                                .brightness(-min(abs(phase.value), 1) * 0.18)
                        }
                        .zIndex(item.id == current?.id ? 1 : 0)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(ShelfMetrics.margin, (width - side) / 2), for: .scrollContent)
            .scrollPosition(id: $centered, anchor: .center)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            // In the Mac's window (the iPad's too), tilted covers may grow above and below,
            // not past the page's sides: the first one would slide under the sidebar.
            .shelfEdges(vertical: 80, isOn: isDesktop)
            // The tilted covers grow past their frame: room so they don't cover the title.
            .padding(.top, 22)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .sensoryFeedback(.selection, trigger: centered)
            // A wide window: start in the middle, so covers fan out on both sides.
            .onAppear {
                if isDesktop, centered == nil, items.count > 2 { centered = items[items.count / 2].id }
            }
            #if os(macOS)
            .overlay(alignment: .leading) { arrow(-1, current: current) }
            .overlay(alignment: .trailing) { arrow(1, current: current) }
            .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
            #endif

            if let current {
                VStack(spacing: 1) {
                    Text(current.title)
                        .font(.headline)
                    HStack(spacing: 6) {
                        if let subtitle = current.cardSubtitle { Text(subtitle) }
                        if let note = note(current) { Text(verbatim: "·"); note }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .padding(.horizontal, ShelfMetrics.margin)
                .frame(maxWidth: .infinity)
                .id(current.id)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .animation(.easeOut(duration: 0.2), value: current.id)
            }
        }
    }
}

extension CoverFlowLayout {
    /// The centred cover opens; on the Mac a side one comes to the centre first, as in
    /// Cover Flow (a mouse has no horizontal swipe).
    @ViewBuilder
    fileprivate func cover(_ item: PlexMetadata, index: Int, isCurrent: Bool) -> some View {
        #if os(macOS)
        if isCurrent {
            HomeItemButton(items: items, index: index, context: context) {
                CoverFlowCover(item: item, side: side)
            }
        } else {
            Button {
                withAnimation(.smooth(duration: 0.4)) { centered = item.id }
            } label: {
                CoverFlowCover(item: item, side: side)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(item.title))
        }
        #else
        HomeItemButton(items: items, index: index, context: context) {
            CoverFlowCover(item: item, side: side)
        }
        #endif
    }

    #if os(macOS)
    /// Previous or next cover, on hover.
    @ViewBuilder
    fileprivate func arrow(_ step: Int, current: PlexMetadata?) -> some View {
        let index = current.flatMap { item in items.firstIndex { $0.id == item.id } } ?? 0
        let target = index + step
        if isHovered, items.indices.contains(target) {
            Button {
                withAnimation(.smooth(duration: 0.4)) { centered = items[target].id }
            } label: {
                Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.horizontal, 10)
            .help(step < 0 ? Text("Previous") : Text("Next"))
            .accessibilityLabel(step < 0 ? Text("Previous") : Text("Next"))
            .transition(.opacity)
        }
    }
    #endif
}

private struct CoverFlowCover: View {
    let item: PlexMetadata
    let side: CGFloat

    var body: some View {
        VStack(spacing: 2) {
            ArtworkView(path: item.artworkPath, size: side, cornerRadius: 4, isCircle: item.isArtist)
                .zoomSourceHere()
            // The floor's reflection: the cover upside down, fading out.
            ArtworkView(path: item.artworkPath, size: side, cornerRadius: 4, isCircle: item.isArtist, showsBorder: false)
                .frame(width: side, height: side)
                .scaleEffect(y: -1)
                .frame(width: side, height: side * 0.32, alignment: .top)
                .clipped()
                .mask(LinearGradient(gradient: .fade(to: .black, opacity: 0.35, reversed: true), startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
        }
        .frame(width: side)
        .contentShape(.rect)
    }
}

// MARK: - Grid

private struct GridLayout: View {
    let items: [PlexMetadata]
    let context: String
    let size: HomeSize
    let note: (PlexMetadata) -> Text?

    var body: some View {
        let minimum: CGFloat = switch size {
        case .small: 96
        case .medium: 140
        case .large: 220
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: HomeMetrics.spacing, alignment: .top)], spacing: 18) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                HomeItemButton(items: items, index: index, context: context) {
                    HomeCard(item: item, note: note(item))
                }
            }
        }
        .padding(.horizontal, ShelfMetrics.margin)
    }
}

// MARK: - Mosaic

/// Blocks of five: one big cover with its name on it beside four small ones, the big
/// one swapping sides from block to block. What's left over makes a smaller block of the
/// same height, with no holes.
private struct MosaicLayout: View {
    let items: [PlexMetadata]
    let context: String

    private static let gap: CGFloat = 6

    var body: some View {
        let blocks = Self.blocks(items.count)
        ShelfScrollView {
            // Not lazy: that guesses the length from the first block, and the narrower ones
            // at the end would leave the last out of reach.
            HStack(spacing: Self.gap) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { number, block in
                    let tiles = MosaicBlock(bigFirst: number.isMultiple(of: 2), gap: Self.gap)
                    tiles {
                        ForEach(block, id: \.self) { index in
                            if MosaicBlock.isBig(index - block.lowerBound, of: block.count) {
                                bigTile(index)
                            } else {
                                smallTile(index)
                            }
                        }
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in
                        // One block fills the width; more leave the next one peeking.
                        // The width comes without the shelf's margins.
                        if blocks.count == 1 { return min(width, 560) }
                        return tiles.width(of: block.count, besideFull: min(width - ShelfMetrics.margin * 2 - 24, 560))
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    /// Fives, then what's left; four is a three and a one.
    private static func blocks(_ count: Int) -> [Range<Int>] {
        var blocks: [Range<Int>] = []
        var start = 0
        while start < count {
            let left = count - start
            let size = left >= 5 ? 5 : min(left, 3)
            blocks.append(start..<start + size)
            start += size
        }
        return blocks
    }

    private func bigTile(_ index: Int) -> some View {
        let item = items[index]
        return HomeItemButton(items: items, index: index, context: context) {
            ArtworkView(path: item.artworkPath, size: 340, cornerRadius: 14, showsBorder: false)
                .zoomSourceHere()
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.headline)
                        if let subtitle = item.cardSubtitle {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .bottom) {
                        LinearGradient(gradient: .fade(to: .black, opacity: 0.7), startPoint: .top, endPoint: .bottom)
                            .clipShape(.rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
                            // From above the words, so the soft start isn't under them.
                            .padding(.top, -28)
                    }
                }
        }
    }

    private func smallTile(_ index: Int) -> some View {
        HomeItemButton(items: items, index: index, context: context) {
            ArtworkView(path: items[index].artworkPath, size: 170, cornerRadius: 10)
                .zoomSourceHere()
        }
        .accessibilityLabel(Text(items[index].title))
    }
}

/// Places a block's covers: big ones as tall as the block, small ones stacked in twos.
/// Five are a big and four small, three a big and two small, two and one all big.
private struct MosaicBlock: Layout {
    let bigFirst: Bool
    let gap: CGFloat

    static func isBig(_ position: Int, of count: Int) -> Bool {
        position == 0 || count < 3
    }

    /// The block's width when it's as tall as a full block of the given width.
    func width(of count: Int, besideFull full: CGFloat) -> CGFloat {
        width(of: count, height: (full - gap) / 2)
    }

    private func width(of count: Int, height: CGFloat) -> CGFloat {
        switch count {
        case 1: height
        case 3: height + gap + (height - gap) / 2
        default: height * 2 + gap
        }
    }

    private func height(of count: Int, width: CGFloat) -> CGFloat {
        switch count {
        case 1: width
        case 3: (width - gap / 2) / 1.5
        default: (width - gap) / 2
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 340, height: 170)).width
        return CGSize(width: width, height: max(height(of: subviews.count, width: width), 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = subviews.count
        let big = height(of: count, width: bounds.width)
        let small = (big - gap) / 2
        let smallsWidth = bounds.width - big - gap
        for (position, subview) in subviews.enumerated() {
            let isBig = Self.isBig(position, of: count)
            var point = bounds.origin
            if count < 3 {
                point.x += CGFloat(position) * (big + gap)
            } else if isBig {
                point.x += bigFirst ? 0 : smallsWidth + gap
            } else {
                // Row by row: two columns in a five, one in a three.
                let (row, column) = count == 5 ? ((position - 1) / 2, (position - 1) % 2) : (position - 1, 0)
                point.x += (bigFirst ? big + gap : 0) + CGFloat(column) * (small + gap)
                point.y += CGFloat(row) * (small + gap)
            }
            let side = isBig ? big : small
            subview.place(at: point, proposal: ProposedViewSize(width: side, height: side))
        }
    }
}

// MARK: - Chart

/// Numbered rows in pages of four, the top three numbers in the accent colour.
private struct ChartLayout: View {
    @Environment(\.displayScale) private var displayScale
    let items: [PlexMetadata]
    let context: String
    let note: (PlexMetadata) -> Text?

    var body: some View {
        let rows = min(items.count, 4)
        ShelfScrollView {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(60), spacing: 4), count: rows), spacing: 18) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HomeItemButton(items: items, index: index, context: context) {
                        row(index, item)
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in min(width - 56, 380) }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    private func row(_ index: Int, _ item: PlexMetadata) -> some View {
        HStack(spacing: 12) {
            Text(index + 1, format: .number)
                .font(.title3.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(index < 3 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(minWidth: 26, alignment: .trailing)
            ArtworkView(path: item.artworkPath, size: 56, cornerRadius: 6, isCircle: item.isArtist)
                .frame(width: 52)
                .zoomSourceHere()
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.body)
                    .lineLimit(1)
                if let subtitle = item.cardSubtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let note = note(item) {
                note
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            // Drawn by hand: on the Mac a Divider in here stands upright, through the titles.
            Rectangle().fill(.separator).frame(height: 1 / displayScale).padding(.leading, 90)
        }
        .contentShape(.rect)
    }
}

// MARK: - Vinyl

/// Sleeves in a row; the record slides up out of the one in the middle, turning as
/// you scroll, like flicking through a crate.
private struct VinylLayout: View {
    let items: [PlexMetadata]
    let context: String
    let size: HomeSize

    var body: some View {
        let side = HomeMetrics.card * size.scale
        ShelfScrollView {
            LazyHStack(alignment: .bottom, spacing: HomeMetrics.spacing + 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HomeItemButton(items: items, index: index, context: context) {
                        VinylSleeve(item: item, side: side)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

private struct VinylSleeve: View {
    let item: PlexMetadata
    let side: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottom) {
                VinylDisc(path: item.artworkPath)
                    .frame(width: side * 0.94, height: side * 0.94)
                    .visualEffect { content, proxy in
                        let frame = proxy.frame(in: .scrollView(axis: .horizontal))
                        let viewport = proxy.bounds(of: .scrollView(axis: .horizontal))?.width ?? frame.width * 3
                        let distance = abs(frame.midX - viewport / 2)
                        let out = max(0, 1 - distance / (viewport * 0.5))
                        // Every record peeks out; the one in the middle comes out most.
                        let rise = 0.12 + 0.3 * out * out * (3 - 2 * out)
                        return content
                            .rotationEffect(.degrees(frame.midX * 0.8))
                            .offset(y: -side * rise)
                    }
                    .padding(.bottom, side * 0.03)
                ArtworkView(path: item.artworkPath, size: side, cornerRadius: 3)
                    .frame(width: side)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                    .zoomSourceHere()
            }
            .frame(height: side * 1.4, alignment: .bottom)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(AlbumCard.font)
                    .lineLimit(1)
                if let subtitle = item.cardSubtitle {
                    Text(subtitle)
                        .font(AlbumCard.font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(width: side)
        .contentShape(.rect)
    }
}

/// A black record: grooves, a light sheen that stays put while it turns, and the
/// cover as its label.
struct VinylDisc: View {
    let path: String?

    var body: some View {
        ZStack {
            ZStack {
                Circle().fill(Color(white: 0.07))
                ForEach(0..<9, id: \.self) { ring in
                    Circle()
                        .strokeBorder(Color.white.opacity(ring.isMultiple(of: 3) ? 0.09 : 0.045), lineWidth: 0.7)
                        .scaleEffect(0.96 - CGFloat(ring) * 0.055)
                }
                ArtworkView(path: path, size: 80, isCircle: true, showsBorder: false)
                    .scaleEffect(0.36)
                Circle()
                    .fill(Color(white: 0.9))
                    .scaleEffect(0.03)
            }
            Circle()
                .fill(AngularGradient(
                    colors: [.clear, .white.opacity(0.13), .clear, .clear, .white.opacity(0.09), .clear, .clear],
                    center: .center,
                    angle: .degrees(-30)
                ))
                .blendMode(.screen)
                .allowsHitTesting(false)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
        .accessibilityHidden(true)
    }
}

// MARK: - Spotlight

/// One album, large, on its own colours: the cover with its record sliding out, and
/// buttons to play it.
private struct SpotlightCard: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.isWide) private var isWide
    let album: PlexMetadata

    @State private var palette: ArtworkPalette?
    @State private var isOut = false

    init(album: PlexMetadata) {
        self.album = album
        _palette = State(initialValue: PaletteCache.shared.immediate(album.artworkPath))
    }

    var body: some View {
        let shown = palette ?? .neutral
        PlexLink(item: album, context: "spotlight") {
            Group {
                if isWide {
                    // Side by side needs some 660 points: a narrow window (the Mac's
                    // inspector open) stacks them instead of pushing the page wider.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 28) { record; details }
                        VStack(spacing: 18) { record; details }
                    }
                } else {
                    VStack(spacing: 18) { record; details }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(
                    colors: [shown.backgroundColor, shown.backgroundColor.mix(with: .black, by: 0.35)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
            .environment(\.colorScheme, shown.isLight ? .light : .dark)
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.pressableCard)
        .playbackContextMenu(for: album)
        .padding(.horizontal, ShelfMetrics.margin)
        .animation(.easeInOut(duration: 0.4), value: palette)
        .task {
            if palette == nil {
                palette = await PaletteCache.shared.palette(for: album.artworkPath, library: library)
            }
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.spring(duration: 1.1, bounce: 0.25)) { isOut = true }
        }
    }

    private var record: some View {
        let side: CGFloat = isWide ? 220 : 196
        return ZStack {
            VinylDisc(path: album.artworkPath)
                .frame(width: side * 0.95, height: side * 0.95)
                .rotationEffect(.degrees(isOut ? 200 : 0))
                .offset(x: isOut ? side * 0.36 : 0)
            ArtworkView(path: album.artworkPath, size: side, cornerRadius: 6)
                .frame(width: side)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .zoomSourceHere()
        }
        .offset(x: isOut ? -side * 0.16 : 0)
        .frame(width: side * 1.4)
    }

    private var details: some View {
        VStack(alignment: isWide ? .leading : .center, spacing: 4) {
            Text("Album of the Day")
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text(album.title)
                .font(.title2.bold())
                .lineLimit(2)
            if let artist = album.artistName {
                Text(artist)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(facts)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                button("Play", systemImage: "play.fill", shuffled: false)
                button("Shuffle", systemImage: "shuffle", shuffled: true)
            }
            .padding(.top, 10)
        }
        .multilineTextAlignment(isWide ? .leading : .center)
        .frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
    }

    private var facts: String {
        let genre = album.genres?.first?.tag
        return [album.year.map(String.init), genre].compactMap(\.self).joined(separator: " · ")
    }

    private func button(_ title: LocalizedStringKey, systemImage: String, shuffled: Bool) -> some View {
        Button {
            Task {
                guard let tracks = try? await library.tracks(for: album), !tracks.isEmpty else { return }
                player.play(tracks, shuffled: shuffled)
            }
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 96)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(.primary)
    }
}
