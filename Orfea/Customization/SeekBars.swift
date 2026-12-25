import SwiftUI
import PlexKit

/// The seek bar in the chosen style. Every style drags the same way as `ElasticBar`:
/// relative to where the finger lands, so touching never jumps.
struct SeekBar: View {
    let style: SeekBarStyle
    let value: Double
    @Binding var dragValue: Double?
    /// Loudness over the song, 0…1, for the waveform; the bar shows while it's missing.
    var levels: [Float]?
    var onCommit: (Double) -> Void = { _ in }

    var body: some View {
        switch style {
        case .waveform where levels?.isEmpty == false:
            WaveformBar(value: value, dragValue: $dragValue, levels: levels ?? [], onCommit: onCommit)
        case .line:
            LineBar(value: value, dragValue: $dragValue, onCommit: onCommit)
        default:
            ElasticBar(value: value, dragValue: $dragValue, onCommit: onCommit)
        }
    }
}

// MARK: Waveform

/// The song's loudness as bars, the played part bright: you see the quiet intro, the
/// loud chorus, the fade, and can jump right to them.
private struct WaveformBar: View {
    let value: Double
    @Binding var dragValue: Double?
    let levels: [Float]
    var onCommit: (Double) -> Void

    @State private var dragStart: Double?

    private var isDragging: Bool { dragValue != nil }
    private var shown: Double { min(max(dragValue ?? value, 0), 1) }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let barWidth: CGFloat = 3, gap: CGFloat = 2
            let count = max(Int((width + gap) / (barWidth + gap)), 1)
            let heights = Self.resample(levels, to: count)
            let bars = HStack(alignment: .center, spacing: gap) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .frame(width: barWidth, height: max(3, proxy.size.height * CGFloat(heights[index])))
                }
            }
            .frame(width: width, height: proxy.size.height)

            ZStack(alignment: .leading) {
                bars.foregroundStyle(.primary.opacity(0.25))
                bars.foregroundStyle(.primary)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: width * shown)
                    }
            }
            .contentShape(.rect)
            .gesture(relativeDrag(width: width, value: value, dragValue: $dragValue, dragStart: $dragStart, onCommit: onCommit))
        }
        .frame(height: 30)
        .scaleEffect(y: isDragging ? 1.25 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.25), value: isDragging)
        .sensoryFeedback(.selection, trigger: isDragging) { _, dragging in dragging }
    }

    /// Averages (or repeats) the levels to `count` bars.
    static func resample(_ levels: [Float], to count: Int) -> [Float] {
        guard !levels.isEmpty, count > 0 else { return Array(repeating: 0.1, count: max(count, 0)) }
        return (0..<count).map { index in
            let start = index * levels.count / count
            let end = max((index + 1) * levels.count / count, start + 1)
            let slice = levels[start..<min(end, levels.count)]
            return slice.reduce(0, +) / Float(slice.count)
        }
    }
}

// MARK: Line

/// A hairline with a dot that grows while held.
private struct LineBar: View {
    let value: Double
    @Binding var dragValue: Double?
    var onCommit: (Double) -> Void

    @State private var dragStart: Double?

    private var isDragging: Bool { dragValue != nil }
    private var shown: Double { min(max(dragValue ?? value, 0), 1) }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let knob: CGFloat = isDragging ? 16 : 10
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.22)).frame(height: 2)
                Capsule().fill(.primary).frame(width: width * shown, height: 2)
                Circle()
                    .fill(.primary)
                    .frame(width: knob, height: knob)
                    .offset(x: width * shown - knob / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(relativeDrag(width: width, value: value, dragValue: $dragValue, dragStart: $dragStart, onCommit: onCommit))
        }
        .frame(height: 30)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: isDragging)
        .sensoryFeedback(.selection, trigger: isDragging) { _, dragging in dragging }
    }
}

/// The finger moves the value by how far it travels; commits once on release.
@MainActor
private func relativeDrag(width: CGFloat, value: Double, dragValue: Binding<Double?>, dragStart: Binding<Double?>, onCommit: @escaping (Double) -> Void) -> some Gesture {
    DragGesture(minimumDistance: 0)
        .onChanged { gesture in
            let start = dragStart.wrappedValue ?? value
            if dragStart.wrappedValue == nil { dragStart.wrappedValue = start }
            let delta = width > 0 ? gesture.translation.width / width : 0
            dragValue.wrappedValue = min(max(start + delta, 0), 1)
        }
        .onEnded { _ in
            if let committed = dragValue.wrappedValue { onCommit(committed) }
            dragValue.wrappedValue = nil
            dragStart.wrappedValue = nil
        }
}

// MARK: Levels

/// Each song's waveform: from the server's loudness analysis, or else from listening to the
/// song, once, and keeping what was heard on disk.
@MainActor
final class WaveformCache {
    static let shared = WaveformCache()

    private var levels: [String: [Float]] = [:]
    /// Songs the server hasn't analysed: not asked again this session.
    private var unavailable: Set<String> = []
    private var listening: [String: Task<[Float]?, Never>] = [:]

    private func key(_ track: PlexMetadata, _ library: Library?) -> String {
        "\(library?.server.id ?? "offline")-\(track.ratingKey)"
    }

    func cached(_ track: PlexMetadata, library: Library?) -> [Float]? { levels[key(track, library)] }

    /// 0…1 per point, or nil when the server has no analysis for this song.
    func levels(for track: PlexMetadata, library: Library?) async -> [Float]? {
        let key = key(track, library)
        if let known = levels[key] { return known }
        guard let library, !unavailable.contains(key) else { return nil }
        guard let decibels = await library.server.waveform(for: track, samples: 160) else {
            unavailable.insert(key)
            return nil
        }
        let normalized = Self.normalize(decibels)
        levels[key] = normalized
        return normalized
    }

    /// The same, listening to the song when the server has nothing: its download, or a light
    /// conversion (a few MB), which `mayStream` allows. Listening to any song but this one
    /// and `next` stops.
    func levels(for track: PlexMetadata, next: PlexMetadata?, library: Library?, player: PlayerModel, mayStream: Bool) async -> [Float]? {
        let key = key(track, library)
        let wanted = [key, next.map { self.key($0, library) }]
        for (other, task) in listening where !wanted.contains(other) {
            task.cancel()
            listening[other] = nil
        }

        if let known = levels[key] { return known }
        if let task = listening[key] { return await task.value }
        let task = Task { () -> [Float]? in
            if let kept = await LevelsStore.read(key, duration: track.duration) { return kept }
            if let told = await levels(for: track, library: library) { return told }
            // Songs skipped one after the other aren't worth asking for.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let duration = track.durationSeconds, duration > 0 else { return nil }
            for open in openers(for: track, player: player, library: library, mayStream: mayStream) {
                guard let heard = try? await SongLevels.listen(to: try await open(), duration: duration) else {
                    // Dropped, or cut short: on to the next.
                    if Task.isCancelled { return nil }
                    continue
                }
                let normalized = Self.normalize(heard, range: 14)
                await LevelsStore.write(normalized, key, duration: track.duration)
                return normalized
            }
            return nil
        }
        listening[key] = task
        let result = await task.value
        if listening[key] == task { listening[key] = nil }
        if let result { levels[key] = result }
        return result
    }

    private func openers(for track: PlexMetadata, player: PlayerModel, library: Library?, mayStream: Bool)
        -> [@Sendable () async throws -> any AudioTrackSource] {
        if let local = player.sourceResolver?(track), local.isLocal { return [local.open] }
        guard mayStream, let server = library?.server else { return [] }
        let light = server.audioSource(for: track, quality: .low, localFile: nil)
        return [light, light]
    }

    /// dB to 0.1…1 between the song's quiet and loud ends (its 5th and 98th
    /// percentiles), so even a song mastered loud throughout shows its shape.
    ///
    /// `range`: the most dB between the two, so silence at the ends doesn't flatten the rest.
    static func normalize(_ decibels: [Double], range: Double = .infinity) -> [Float] {
        let sorted = decibels.sorted()
        func percentile(_ p: Double) -> Double { sorted[min(Int(Double(sorted.count - 1) * p), sorted.count - 1)] }
        let high = percentile(0.98)
        let low = min(max(percentile(0.05), high - range), high - 6)
        return decibels.map { value in
            let linear = min(max((value - low) / (high - low), 0), 1)
            return Float(0.1 + 0.9 * pow(linear, 1.3))
        }
    }
}

/// Waveforms worked out on this device, on disk (about 1 KB a song).
private nonisolated enum LevelsStore {
    /// The length tells a song from another that got its key when the library was rebuilt.
    private static func file(_ key: String, _ duration: Int?) -> URL {
        let name = "\(key)-\(duration ?? 0)".map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "_" }.joined()
        return URL.cachesDirectory.appending(path: "Levels", directoryHint: .isDirectory).appending(path: name + ".json")
    }

    @concurrent
    static func read(_ key: String, duration: Int?) async -> [Float]? {
        guard let data = try? Data(contentsOf: file(key, duration)),
              let levels = try? JSONDecoder().decode([Float].self, from: data), !levels.isEmpty else { return nil }
        return levels
    }

    @concurrent
    static func write(_ levels: [Float], _ key: String, duration: Int?) async {
        let file = file(key, duration)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(levels.map { ($0 * 100).rounded() / 100 }).write(to: file, options: .atomic)
    }
}
