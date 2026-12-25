import Foundation

/// A track's loudness, and the gain that brings it to a common level.
public struct TrackLoudness: Sendable, Equatable {
    /// Integrated loudness of the track, LUFS.
    public var loudness: Double
    /// Track and album gains (dB), relative to the same reference level.
    public var gain: Double
    public var albumGain: Double?
    /// Sample peaks, linear (1 = full scale).
    public var peak: Double?
    public var albumPeak: Double?

    /// Apple Music's Sound Check level.
    public static let target: Double = -16

    public init(loudness: Double, gain: Double, albumGain: Double? = nil, peak: Double? = nil, albumPeak: Double? = nil) {
        self.loudness = loudness
        self.gain = gain
        self.albumGain = albumGain
        self.peak = peak
        self.albumPeak = albumPeak
    }

    /// What a gain of 0 dB means to Plex, in LUFS: the median of a library's albums (it
    /// measures them its own way, so they range from -19 to -22).
    static let plexReference = -19.7

    /// Plex's `gain` is the album's too, the same for all its songs: only `loudness` is the
    /// song's own. The album's level is worked out from its gain.
    public init?(stream: PlexStream) {
        guard let loudness = stream.loudness, stream.gain != nil else { return nil }
        let album = stream.albumGain.map { Self.plexReference - $0 }
        self.init(loudness: loudness, gain: 0, albumGain: album.map { loudness - $0 }, peak: stream.peak, albumPeak: stream.albumPeak)
    }

    /// The gain in dB that brings the track (or, in album mode, its whole album, keeping
    /// the album's own balance between tracks) to `target`, never past full scale.
    public func gainDB(albumMode: Bool, target: Double = TrackLoudness.target) -> Double {
        // The gains aim at a reference; the track's loudness says where that is.
        let shift = target - loudness - gain
        let useAlbum = albumMode && albumGain != nil
        var db = (useAlbum ? albumGain! : gain) + shift
        // No clipping: the loudest sample may reach full scale, not beyond.
        if let peak = useAlbum ? (albumPeak ?? peak) : peak, peak > 0 {
            db = min(db, -20 * log10(peak))
        }
        return db
    }

    public func linearGain(albumMode: Bool, target: Double = TrackLoudness.target) -> Float {
        Float(pow(10, gainDB(albumMode: albumMode, target: target) / 20))
    }
}

extension PlexServerClient {
    /// The track's loudness analysis, or nil when the server hasn't analysed it.
    public func loudness(for track: PlexMetadata) async -> TrackLoudness? {
        let stream: (PlexMetadata?) -> PlexStream? = { $0?.primaryPart?.streams.first { $0.streamType == 2 } }
        if let known = stream(track).flatMap(TrackLoudness.init(stream:)) { return known }
        // Lists often leave the streams out: ask for the track itself.
        guard let details = try? await metadata(track.ratingKey) else { return nil }
        return stream(details).flatMap(TrackLoudness.init(stream:))
    }
}
