import AVFoundation
import MediaPlayer
import PlexKit
import SwiftUI

/// The play queue and transport, on top of our own `AudioEnginePlayer`.
///
/// **Next track.** The engine holds the current track and the one that plays after it
/// (`autoNextID`). `syncBuffer()` tells it after every queue change (reorder, remove,
/// shuffle, repeat…); the engine starts decoding that track before the current one
/// ends and plays the two back to back, without a gap.
///
/// **Time and track changes** come from the samples the engine has actually played,
/// so the position is exact (seeks too) and the move to the next track lands on it.
@Observable
final class PlayerModel {

    // MARK: State

    private(set) var queue: [QueueEntry] = []
    private(set) var currentID: UUID?
    private(set) var isPlaying = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var isShuffled = false
    private(set) var notice: QueueNotice?
    /// Bumped on every seek, for those that follow the position from afar (the Watch).
    private(set) var seekCount = 0

    var repeatMode: RepeatMode = .off {
        didSet {
            syncBuffer()
            scheduleSave()
        }
    }

    var currentIndex: Int? {
        guard let currentID else { return nil }
        return queue.firstIndex { $0.id == currentID }
    }

    var current: PlexMetadata? {
        currentIndex.map { queue[$0].track }
    }

    /// Entries after the current one, in play order.
    var upNext: [QueueEntry] {
        guard let currentIndex else { return [] }
        return Array(queue[(currentIndex + 1)...])
    }

    var duration: TimeInterval { current?.durationSeconds ?? 0 }
    var hasNext: Bool { skipTargetID != nil }

    /// Waiting for audio: opening a track, seeking far, or the network behind.
    private(set) var isBuffering = false

    @ObservationIgnored let engine = AudioEnginePlayer()
    /// The music as frequency bands, for the visualizers.
    @ObservationIgnored let spectrum = SpectrumMonitor()
    /// The output changed while the current song was being heard.
    @ObservationIgnored private var streamsStale = false
    /// Reload attempts per queue entry after a failed load.
    @ObservationIgnored private var loadRetries: [UUID: Int] = [:]

    // MARK: Internals

    @ObservationIgnored var server: (any MusicServer)?
    /// Picks how to play a track: the downloaded file, or a stream at the quality the
    /// settings ask for on the current network. Set by the app shell.
    @ObservationIgnored var sourceResolver: ((PlexMetadata) -> ResolvedSource?)?

    struct ResolvedSource {
        let open: @Sendable () async throws -> any AudioTrackSource
        let quality: PlaybackQuality
        /// A download: nothing to fetch.
        var isLocal = false
        /// The highest sample rate the output can use, when the server is to send no more.
        var rateLimit: Int?
    }

    /// Normalization and crossfade, read from the settings by the app shell, and whether songs
    /// may be streamed just to measure their volume.
    @ObservationIgnored var options: () -> (normalizesVolume: Bool, crossfade: TimeInterval, mayMeasure: Bool) = { (false, 0, false) }

    /// The normalization gain applied to each queue entry, in dB (signal path view).
    private(set) var appliedGain: [UUID: Double] = [:]

    var currentAppliedGain: Double? { currentID.flatMap { appliedGain[$0] } }

    /// What the engine actually plays and where it goes.
    var outputFormat: AVAudioFormat? { engine.outputFormat }
    var hardwareSampleRate: Double { engine.hardwareSampleRate }

    /// The quality each queue entry is actually delivered at (for the Now Playing badge).
    private(set) var deliveredQuality: [UUID: PlaybackQuality] = [:]
    /// Entries asked for as they are that came as a 320 kbps MP3: nothing here reads the file.
    private var convertedAnyway: Set<UUID> = []
    /// The sample rate the server converts an entry to, lossless, as the output can't use
    /// the file's own.
    private(set) var tailoredRate: [UUID: Int] = [:]
    var currentTailoredRate: Int? { currentID.flatMap { tailoredRate[$0] } }
    /// The limit each entry was asked with.
    @ObservationIgnored private var rateLimits: [UUID: Int] = [:]
    /// Files' own sample rates, by track; 0 when there's nothing to convert.
    @ObservationIgnored private var fileRates: [String: Int] = [:]
    /// iPhone: where a cable or USB device turned out to stop, until another is connected.
    @ObservationIgnored private var measuredRate: Int?

    var currentDeliveredQuality: PlaybackQuality? {
        currentID.flatMap { convertedAnyway.contains($0) ? .high : deliveredQuality[$0] }
    }

    /// Unshuffled order, to restore when shuffle is turned off.
    @ObservationIgnored private var originalOrder: [QueueEntry]?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var sessionObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var lastTimelineReport = Date.distantPast
    /// When a song counts as heard, for servers whose history lives on this device.
    @ObservationIgnored private var playCounter = PlayCounter()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored var artworkTask: Task<Void, Never>?
    /// Keyed by Plex artwork path, so a whole album downloads its cover once.
    @ObservationIgnored var artworkCache: [String: MPMediaItemArtwork] = [:]

    /// The app's own volume (the Mac's toolbar slider), kept between launches.
    var volume: Double = UserDefaults.standard.object(forKey: "playerVolume") as? Double ?? 1 {
        didSet {
            engine.volume = Float(volume)
            UserDefaults.standard.set(volume, forKey: "playerVolume")
        }
    }

    init() {
        engine.volume = Float(volume)
        spectrum.attach(engine)
        Self.registerRemoteCommands(on: .shared(), for: self)
        observeEngine()
        observeAudioSession()
    }

    func attach(to server: any MusicServer) {
        if self.server?.id != server.id {
            // Another server: this one's queue is kept for when it's back.
            saveNow()
            stop()
        }
        self.server = server
    }

    // MARK: Starting playback

    /// Replaces the queue and starts playing.
    func play(_ tracks: [PlexMetadata], startingAt index: Int = 0, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        loadRetries = [:]
        let entries = tracks.map(QueueEntry.init)
        if shuffled {
            originalOrder = entries
            queue = entries.shuffled()
            isShuffled = true
            startFresh(at: queue[0].id)
        } else {
            originalOrder = nil
            queue = entries
            isShuffled = false
            startFresh(at: entries[min(max(index, 0), entries.count - 1)].id)
        }
        resume()
    }

    // MARK: Transport

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func resume() {
        guard let currentID else { return }
        activateAudioSession()
        if engine.currentItemID == nil || (streamsStale && isStreamStale(currentID)) { startFresh(at: currentID, from: elapsed) }
        engine.play()
        isPlaying = true
        updateNowPlaying()
        report(.playing)
    }

    func pause() {
        engine.pause()
        isPlaying = false
        updateNowPlaying()
        report(.paused)
        scheduleSave()
    }

    func next() {
        guard let target = skipTargetID else { return }
        report(.stopped)
        move(to: target)
    }

    /// Restarts the track after 3 seconds, otherwise goes to the previous one (like Apple Music).
    func previous() {
        guard let currentIndex else { return }
        if elapsed > 3 || (currentIndex == 0 && repeatMode != .all) {
            seek(to: 0)
            return
        }
        let target = currentIndex > 0 ? queue[currentIndex - 1].id : queue[queue.count - 1].id
        report(.stopped)
        move(to: target)
    }

    func seek(to time: TimeInterval) {
        let time = min(max(time, 0), max(duration - 0.5, 0))
        // Exact, to the sample: the engine jumps straight to the frame holding it.
        engine.seek(to: time)
        elapsed = time
        seekCount += 1
        updateNowPlaying()
        scheduleSave()
    }

    func stop() {
        if current != nil { report(.stopped) }
        engine.stop()
        queue = []
        originalOrder = nil
        currentID = nil
        isShuffled = false
        isPlaying = false
        elapsed = 0
        updateNowPlaying()
    }

    // MARK: Queue editing

    /// Plays a queue entry right away (e.g. tapped in the Up Next list).
    func jump(to id: UUID) {
        guard id != currentID, queue.contains(where: { $0.id == id }) else { return }
        report(.stopped)
        move(to: id)
        if !isPlaying { resume() }
    }

    func playNext(_ tracks: [PlexMetadata]) {
        guard !tracks.isEmpty else { return }
        guard let currentIndex, let currentID else {
            play(tracks)
            return
        }
        let entries = tracks.map(QueueEntry.init)
        queue.insert(contentsOf: entries, at: currentIndex + 1)
        if let position = originalOrder?.firstIndex(where: { $0.id == currentID }) {
            originalOrder?.insert(contentsOf: entries, at: position + 1)
        }
        syncBuffer()
        scheduleSave()
        notice = QueueNotice(kind: .playNext)
    }

    func addToQueue(_ tracks: [PlexMetadata]) {
        guard !tracks.isEmpty else { return }
        guard currentID != nil else {
            play(tracks)
            return
        }
        let entries = tracks.map(QueueEntry.init)
        queue.append(contentsOf: entries)
        originalOrder?.append(contentsOf: entries)
        syncBuffer()
        scheduleSave()
        notice = QueueNotice(kind: .addedToQueue)
    }

    /// Reorders within Up Next. Offsets are relative to `upNext`.
    func moveUpNext(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let currentIndex else { return }
        let base = currentIndex + 1
        queue.move(fromOffsets: IndexSet(source.map { $0 + base }), toOffset: destination + base)
        syncBuffer()
        scheduleSave()
    }

    /// Removes from Up Next. Offsets are relative to `upNext`.
    func removeUpNext(atOffsets offsets: IndexSet) {
        guard let currentIndex else { return }
        let removed = Set(offsets.map { queue[$0 + currentIndex + 1].id })
        queue.removeAll { removed.contains($0.id) }
        originalOrder?.removeAll { removed.contains($0.id) }
        syncBuffer()
        scheduleSave()
    }

    func clearUpNext() {
        guard let currentIndex else { return }
        let removed = Set(queue[(currentIndex + 1)...].map(\.id))
        queue.removeSubrange((currentIndex + 1)...)
        originalOrder?.removeAll { removed.contains($0.id) }
        syncBuffer()
        scheduleSave()
    }

    /// Shuffles what's left to play; turning it off restores the original order.
    func toggleShuffle() {
        guard let currentIndex, let currentID else {
            isShuffled.toggle()
            return
        }
        if isShuffled {
            if let original = originalOrder {
                let alive = Set(queue.map(\.id))
                queue = original.filter { alive.contains($0.id) }
            }
            originalOrder = nil
            isShuffled = false
        } else {
            originalOrder = queue
            let rest = queue[(currentIndex + 1)...].shuffled()
            queue = Array(queue[...currentIndex]) + rest
            isShuffled = true
        }
        // The current entry stays current in either order.
        self.currentID = currentID
        syncBuffer()
        scheduleSave()
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    /// Confirmation HUD for actions that aren't queue edits (e.g. sent to the Watch).
    func showNotice(_ kind: QueueNotice.Kind) {
        notice = QueueNotice(kind: kind)
    }

    func dismissNotice(_ id: UUID) {
        if notice?.id == id { notice = nil }
    }

    // MARK: Engine

    /// The song that follows by itself.
    var nextTrack: PlexMetadata? {
        autoNextID.flatMap { id in queue.first { $0.id == id }?.track }
    }

    /// What plays after the current entry when it ends, honoring repeat.
    private var autoNextID: UUID? {
        guard let currentIndex else { return nil }
        if repeatMode == .one { return queue[currentIndex].id }
        return skipTargetID
    }

    /// What the Next button goes to (Repeat One doesn't stop a manual skip).
    private var skipTargetID: UUID? {
        guard let currentIndex else { return nil }
        if currentIndex + 1 < queue.count { return queue[currentIndex + 1].id }
        if repeatMode != .off, let first = queue.first { return first.id }
        return nil
    }

    /// Loads `id` into the engine (from `time`), with what plays after it lined up.
    private func startFresh(at id: UUID, from time: TimeInterval = 0) {
        currentID = id
        elapsed = time
        streamsStale = false
        guard let item = makeItem(id, after: nil) else {
            engine.stop()
            didChangeTrack()
            return
        }
        engine.load(item, at: time, next: autoNextID.flatMap { makeItem($0, after: id) })
        if isPlaying { engine.play() }
        didChangeTrack()
    }

    /// Makes `id` current, from its start.
    private func move(to id: UUID) {
        startFresh(at: id)
    }

    /// The highest sample rate the output can use; `nil` when there's no telling (yet).
    func outputRateLimit(on kind: AudioOutput.Kind?) -> Int? {
        #if os(macOS)
        // The device works at the rate it's set to, in Audio MIDI Setup.
        let rate = Int(engine.hardwareSampleRate)
        return kind?.maximumSampleRate ?? (rate > 0 ? rate : nil)
        #else
        return kind?.maximumSampleRate ?? measuredRate
        #endif
    }

    /// The sound goes elsewhere, or the settings changed what to ask for there.
    func outputChanged() {
        measuredRate = nil
        streamingChanged()
    }

    /// The next song comes as it suits the output now, and so does the current one unless
    /// it's being heard, which goes on as it is.
    private func streamingChanged() {
        guard let currentID, engine.currentItemID != nil else { return }
        if isStreamStale(currentID) {
            if !isPlaying { return startFresh(at: currentID, from: elapsed) }
            // Headphones pulled out: about to pause. It's looked at again on resuming.
            streamsStale = true
        }
        if let next = autoNextID, next != currentID, isStreamStale(next), engine.canReplaceNext,
           let item = makeItem(next, after: currentID) {
            engine.replaceNext(item)
        }
    }

    /// Whether `id` would be asked for differently now.
    private func isStreamStale(_ id: UUID) -> Bool {
        guard let track = queue.first(where: { $0.id == id })?.track, let quality = deliveredQuality[id],
              let now = sourceResolver?(track) else { return false }
        guard now.quality == quality else { return true }
        guard let rate = fileRates[track.ratingKey] else { return now.rateLimit != rateLimits[id] }
        return OutputRate.target(for: rate, limit: now.rateLimit) != OutputRate.target(for: rate, limit: rateLimits[id])
    }

    /// iOS doesn't say how far a cable or USB device goes, but it's asked for the song's
    /// rate: when it stays below, that's its limit, for the songs that follow.
    private func measureOutput() {
        #if os(iOS)
        guard measuredRate == nil, elapsed > 3, let wanted = engine.outputFormat?.sampleRate, wanted > 48_000,
              case let rate = engine.hardwareSampleRate, rate >= 44_100, rate < wanted else { return }
        measuredRate = Int(rate)
        streamingChanged()
        #endif
    }

    /// The file's sample rate, 0 when it isn't lossless: only the track's own page has it.
    private func fileRate(of track: PlexMetadata) async -> Int? {
        if let known = fileRates[track.ratingKey] { return known }
        var quality = track.audioQuality
        if quality?.sampleRate == nil { quality = (try? await server?.item(track.ratingKey))?.audioQuality }
        guard let quality, let rate = quality.sampleRate else { return nil }
        fileRates[track.ratingKey] = quality.isLossless ? rate : 0
        return fileRates[track.ratingKey]
    }

    /// `track` converted to what the output can use, when that's less than the file.
    private func tailored(_ track: PlexMetadata, for id: UUID, limit: Int) async -> (any AudioTrackSource)? {
        guard let rate = await fileRate(of: track), let target = OutputRate.target(for: rate, limit: limit),
              let open = server?.tailoredSource(for: track, sampleRate: target), let source = try? await open() else { return nil }
        // Asked for otherwise in the meantime?
        if rateLimits[id] == limit { tailoredRate[id] = target }
        return source
    }

    /// Tells the engine what plays after the current track.
    private func syncBuffer() {
        guard currentID != nil else { return }
        engine.setNext(autoNextID.flatMap { makeItem($0, after: currentID) })
    }

    /// The engine item for queue entry `id`, played after `previous` (for the crossfade).
    private func makeItem(_ id: UUID, after previous: UUID?) -> AudioEnginePlayer.Item? {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return nil }
        let entry = queue[index]
        let resolved = sourceResolver?(entry.track) ?? server.map {
            ResolvedSource(open: $0.audioSource(for: entry.track, quality: .original, localFile: nil), quality: .original)
        }
        guard let resolved else { return nil }
        deliveredQuality[entry.id] = resolved.quality
        tailoredRate[entry.id] = nil
        rateLimits[entry.id] = resolved.rateLimit
        convertedAnyway.remove(entry.id)

        let options = options()
        let album = entry.track.parentRatingKey
        let previousTrack = previous.flatMap { previous in queue.first { $0.id == previous }?.track }
        // Tracks of one album keep their transitions (gapless), whatever the setting.
        let sameAlbumAsPrevious = album != nil && previousTrack?.parentRatingKey == album
        let crossfade = options.crossfade > 0 && previousTrack != nil && !sameAlbumAsPrevious ? options.crossfade : 0
        let albumMode = playsInAlbum(index)

        var base = resolved.open
        if resolved.quality == .original {
            let open = base
            base = { [weak self] in
                let source = try await open()
                if (source as? ProgressiveTrackSource)?.isLossy == true { await self?.recordConversion(of: id) }
                return source
            }
        }
        // Not again after it broke off: the file itself is the surer way.
        if let limit = resolved.rateLimit, loadRetries[id, default: 0] == 0 {
            let original = base, track = entry.track
            base = { [weak self] in
                if let source = await self?.tailored(track, for: id, limit: limit) { return source }
                return try await original()
            }
        }
        guard options.normalizesVolume, let server else {
            appliedGain[id] = nil
            return AudioEnginePlayer.Item(id: id, crossfade: crossfade, open: base)
        }
        let track = entry.track
        let open: @Sendable () async throws -> any AudioTrackSource = { [weak self, base] in
            async let source = base()
            let unlevelled = await self?.followsUnlevelled(sameAlbumAsPrevious ? previous : nil) ?? false
            guard let loudness = await SongListener.shared.loudness(of: track, inAlbum: albumMode, followsUnlevelled: unlevelled, server: server) else {
                await self?.recordGain(nil, for: id)
                return try await source
            }
            let db = loudness.gainDB(albumMode: albumMode)
            await self?.recordGain(db, for: id)
            return GainedSource(try await source, gain: Float(pow(10, db / 20)))
        }
        return AudioEnginePlayer.Item(id: id, crossfade: crossfade, open: open)
    }

    private func recordConversion(of id: UUID) {
        convertedAnyway.insert(id)
    }

    private func recordGain(_ db: Double?, for id: UUID) {
        appliedGain[id] = db
    }

    private func followsUnlevelled(_ previous: UUID?) -> Bool {
        previous.map { appliedGain[$0] == nil } ?? false
    }

    /// Whether a neighbour in the queue is from the same album: the album then keeps its own
    /// balance between tracks.
    private func playsInAlbum(_ index: Int) -> Bool {
        guard let album = queue[index].track.parentRatingKey else { return false }
        return (index > 0 && queue[index - 1].track.parentRatingKey == album)
            || (index + 1 < queue.count && queue[index + 1].track.parentRatingKey == album)
    }

    /// Has the volume of the next song known before it starts, and this one's for next time.
    private func prepareVolume() {
        let options = options()
        guard options.normalizesVolume, elapsed > 3, let server, let currentIndex else { return }
        let next = autoNextID.flatMap { id in queue.firstIndex { $0.id == id } }
        let songs = [next, currentIndex].compactMap(\.self)
            .map { SongListener.Queued(track: queue[$0].track, inAlbum: playsInAlbum($0)) }
        SongListener.shared.prepare(songs, server: server, player: self, mayStream: options.mayMeasure)
    }

    /// The engine moved to the next track by itself, without a gap.
    private func engineAdvanced(to id: UUID) {
        // The same id again is Repeat One starting over.
        if let track = current { report(.stopped, track: track, position: duration) }
        currentID = id
        elapsed = 0
        streamsStale = false
        loadRetries[id] = nil
        syncBuffer()
        didChangeTrack()
    }

    /// The last track ended: back to the top, paused, like Apple Music.
    private func engineFinished() {
        if let track = current { report(.stopped, track: track, position: duration) }
        isPlaying = false
        elapsed = 0
        if let first = queue.first { startFresh(at: first.id) }
        updateNowPlaying()
    }

    /// A track that can't load or broke off (for the next track: once the current one
    /// has played out). Typical cause: a dying connection to the server. Reload it from
    /// where it was, twice at most, then move on.
    private func engineFailed(_ id: UUID, _ error: Error) {
        if id != currentID {
            if let track = current { report(.stopped, track: track, position: duration) }
            currentID = id
            elapsed = 0
        }
        let attempts = loadRetries[id, default: 0]
        if attempts < 2 {
            loadRetries[id] = attempts + 1
            let position = elapsed
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard currentID == id else { return }
                startFresh(at: id, from: position)
            }
        } else {
            loadRetries[id] = nil
            if let next = autoNextID, next != id {
                startFresh(at: next)
            } else {
                pause()
            }
        }
    }

    private func didChangeTrack() {
        updateNowPlaying()
        loadArtwork()
        if isPlaying { report(.playing) }
        scheduleSave()
    }

    // MARK: Persistence

    /// Brings back the last queue, paused at the saved position. Only if nothing is
    /// playing yet and the queue belongs to this server.
    func restoreQueue(for serverID: String) async {
        guard currentID == nil, let snapshot = await QueueStore.read(serverID: serverID),
              !snapshot.entries.isEmpty, currentID == nil else { return }
        queue = snapshot.entries
        originalOrder = snapshot.originalOrder
        isShuffled = snapshot.isShuffled
        repeatMode = snapshot.repeatMode
        isPlaying = false
        let start = snapshot.entries.contains { $0.id == snapshot.currentID } ? snapshot.currentID : snapshot.entries[0].id
        startFresh(at: start, from: snapshot.position > 1 ? snapshot.position : 0)
    }

    /// Saves right away (e.g. when the app goes to the background).
    func saveNow() {
        saveTask?.cancel()
        guard let snapshot = snapshot() else { return }
        Task { await QueueStore.write(snapshot) }
    }

    /// Coalesces bursts of changes (dragging in the queue, skipping) into one write.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let snapshot = snapshot() else { return }
            await QueueStore.write(snapshot)
        }
    }

    private func snapshot() -> QueueSnapshot? {
        guard let server, let currentID, !queue.isEmpty else { return nil }
        return QueueSnapshot(
            serverID: server.id,
            entries: queue,
            currentID: currentID,
            position: elapsed,
            repeatMode: repeatMode,
            isShuffled: isShuffled,
            originalOrder: originalOrder
        )
    }

    // MARK: Observation

    private func observeEngine() {
        engine.onAdvance = { [weak self] id in self?.engineAdvanced(to: id) }
        engine.onFinish = { [weak self] in self?.engineFinished() }
        engine.onFailure = { [weak self] id, error in self?.engineFailed(id, error) }
        engine.onBuffering = { [weak self] buffering in
            guard let self else { return }
            self.isBuffering = buffering
            if !buffering { self.elapsed = self.engine.currentTime }
            self.updateNowPlaying()
        }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.tick()
            }
        }
    }

    private func tick() {
        guard current != nil, isPlaying, !isBuffering else { return }
        elapsed = engine.currentTime
        measureOutput()
        prepareVolume()
        if Date.now.timeIntervalSince(lastTimelineReport) > 10 {
            report(.playing)
        }
    }

    /// What AVPlayer used to handle by itself: calls and other interruptions, and
    /// headphones being unplugged.
    private func observeAudioSession() {
        #if os(iOS)
        let center = NotificationCenter.default
        sessionObservers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo
            let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init)
            MainActor.assumeIsolated {
                guard let self else { return }
                switch type {
                case .began:
                    if self.isPlaying {
                        self.pause()
                        self.resumeAfterInterruption = true
                    }
                case .ended:
                    if self.resumeAfterInterruption, options?.contains(.shouldResume) == true { self.resume() }
                    self.resumeAfterInterruption = false
                default:
                    break
                }
            }
        })
        sessionObservers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated {
                // Headphones out: stop, rather than carry on through the speaker.
                if reason == .oldDeviceUnavailable, self?.isPlaying == true { self?.pause() }
            }
        })
        #endif
    }

    private func activateAudioSession() {
        #if os(iOS)
        // setActive can block for a while: keep it off the main thread.
        Task.detached(priority: .userInitiated) {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            try? session.setActive(true)
        }
        #endif
    }

    // MARK: Plex timeline

    private func report(_ state: PlaybackReport, track: PlexMetadata? = nil, position: TimeInterval? = nil) {
        guard let server, let track = track ?? current else { return }
        lastTimelineReport = .now
        let position = position ?? elapsed
        Task { try? await server.reportPlayback(track, state: state, position: position) }
        if !server.capabilities.contains(.playHistory), playCounter.heard(track, at: position) {
            let id = server.id
            Task { await LocalPlayHistory.shared.record([LocalPlay(track)], server: id) }
        }
    }
}

