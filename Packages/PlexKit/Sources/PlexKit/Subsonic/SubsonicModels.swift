import Foundation

/// A Subsonic answer: every method fills one of these.
public struct SubsonicResponse: Decodable, Sendable {
    struct Failure: Decodable, Sendable {
        let code: Int
        let message: String?
    }
    struct Artists: Decodable, Sendable {
        struct Index: Decodable, Sendable { let artist: [SubsonicArtist]? }
        let index: [Index]?
    }
    struct AlbumList: Decodable, Sendable { let album: [SubsonicAlbum]? }
    struct Search: Decodable, Sendable {
        let artist: [SubsonicArtist]?
        let album: [SubsonicAlbum]?
        let song: [SubsonicSong]?
    }
    struct Playlists: Decodable, Sendable { let playlist: [SubsonicPlaylist]? }
    struct Songs: Decodable, Sendable { let song: [SubsonicSong]? }
    struct Genres: Decodable, Sendable {
        struct Genre: Decodable, Sendable {
            let value: String
            let albumCount: Int?
        }
        let genre: [Genre]?
    }
    struct LyricsList: Decodable, Sendable {
        struct Structured: Decodable, Sendable {
            struct Line: Decodable, Sendable {
                let start: Int?
                let value: String
            }
            let synced: Bool
            let line: [Line]?
        }
        let structuredLyrics: [Structured]?
    }
    struct ArtistInfo: Decodable, Sendable { let biography: String? }
    struct PlainLyrics: Decodable, Sendable { let value: String? }
    struct TranscodeDecision: Decodable, Sendable {
        let canTranscode: Bool?
        let transcodeParams: String?
    }

    public let status: String
    public let type: String?
    public let serverVersion: String?
    let error: Failure?
    let artists: Artists?
    let artist: SubsonicArtist?
    let album: SubsonicAlbum?
    let song: SubsonicSong?
    let albumList2: AlbumList?
    let searchResult3: Search?
    let playlists: Playlists?
    let playlist: SubsonicPlaylist?
    let starred2: Search?
    let topSongs: Songs?
    let randomSongs: Songs?
    let genres: Genres?
    let lyricsList: LyricsList?
    let lyrics: PlainLyrics?
    let artistInfo2: ArtistInfo?
    let transcodeDecision: TranscodeDecision?
}

/// What the app plays, as OpenSubsonic's "transcoding" extension wants it told.
struct SubsonicPlayer: Encodable {
    struct Direct: Encodable {
        let containers = ["flac"], audioCodecs = ["flac"], protocols = ["http"], maxAudioChannels = 2
    }
    struct Conversion: Encodable {
        let container = "flac", audioCodec = "flac", `protocol` = "http", maxAudioChannels = 2
    }
    struct Codec: Encodable {
        struct Limitation: Encodable {
            let name = "audioSamplerate", comparison = "LessThanEqual", required = true
            let values: [String]
        }
        let type = "AudioCodec", name = "flac"
        let limitations: [Limitation]
    }
    let name = "Orfea", platform = "Apple", maxAudioBitrate = 0, maxTranscodingAudioBitrate = 0
    let directPlayProfiles = [Direct()], transcodingProfiles = [Conversion()]
    let codecProfiles: [Codec]

    init(flacUpTo sampleRate: Int) {
        codecProfiles = [Codec(limitations: [.init(values: [String(sampleRate)])])]
    }
}

struct SubsonicReplayGain: Decodable, Sendable {
    let trackGain: Double?
    let albumGain: Double?
    let trackPeak: Double?
    let albumPeak: Double?
}

struct SubsonicNamed: Decodable, Sendable {
    let id: String?
    let name: String
}

/// Dates come as ISO 8601, with or without fractions.
private func seconds(_ date: String?) -> Int? {
    JellyfinItem.seconds(date)
}

/// Subsonic rates 1–5 and stars separately; Orfea rates 0–10, a favourite being 10.
private func rating(starred: String?, userRating: Int?) -> Double? {
    if starred != nil { return 10 }
    return userRating.map { Double($0 * 2) }
}

struct SubsonicArtist: Decodable, Sendable {
    let id: String
    let name: String
    let coverArt: String?
    let albumCount: Int?
    let starred: String?
    let userRating: Int?
    let album: [SubsonicAlbum]?

    var metadata: PlexMetadata { metadata(biography: nil) }

    func metadata(biography: String?) -> PlexMetadata {
        PlexMetadata(ratingKey: id, type: "artist", title: name, summary: biography.map(Self.plain), thumb: coverArt, art: coverArt,
                     childCount: albumCount, userRating: rating(starred: starred, userRating: userRating))
    }

    /// A biography comes as HTML, ending with a link to read on at Last.fm.
    static func plain(_ html: String) -> String {
        var text = html.replacing(/<a\b[^>]*>\s*Read more[^<]*<\/a>\.?/.ignoresCase(), with: "")
            .replacing(/<br\s*\/?>|<\/p>/.ignoresCase(), with: "\n")
            .replacing(/<[^>]+>/, with: "")
        for (entity, character) in [("&quot;", "\""), ("&#34;", "\""), ("&#39;", "'"), ("&apos;", "'"),
                                    ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SubsonicAlbum: Decodable, Sendable {
    let id: String
    let name: String?
    let title: String?
    let artist: String?
    let artistId: String?
    let coverArt: String?
    let songCount: Int?
    /// Seconds.
    let duration: Int?
    let playCount: Int?
    let created: String?
    let played: String?
    let year: Int?
    let genre: String?
    let genres: [SubsonicNamed]?
    /// OpenSubsonic, from MusicBrainz: "Album", "EP", "Single", "Live"…
    let releaseTypes: [String]?
    let starred: String?
    let userRating: Int?
    let song: [SubsonicSong]?

    var metadata: PlexMetadata {
        let genres = (genres?.map(\.name) ?? genre.map { [$0] } ?? []).map { PlexTag($0) }
        return PlexMetadata(
            ratingKey: id, type: "album", title: name ?? title ?? "",
            parentRatingKey: artistId, parentTitle: artist, parentThumb: artistId.map { "ar-\($0)" },
            thumb: coverArt, year: year, duration: duration.map { $0 * 1000 },
            addedAt: seconds(created), lastViewedAt: seconds(played), viewCount: playCount,
            leafCount: songCount, userRating: rating(starred: starred, userRating: userRating),
            genres: genres.isEmpty ? nil : genres,
            // One list for both of Plex's: `releaseKind` looks for the names it knows.
            formats: releaseTypes?.map { PlexTag($0) }, subformats: releaseTypes?.map { PlexTag($0) }
        )
    }
}

struct SubsonicSong: Decodable, Sendable {
    let id: String
    let title: String
    let album: String?
    let albumId: String?
    let artist: String?
    let artistId: String?
    let albumArtists: [SubsonicNamed]?
    let displayAlbumArtist: String?
    let track: Int?
    let discNumber: Int?
    let year: Int?
    let genre: String?
    let coverArt: String?
    let size: Int64?
    let suffix: String?
    let duration: Int?
    let bitRate: Int?
    let bitDepth: Int?
    let samplingRate: Int?
    let channelCount: Int?
    let playCount: Int?
    let played: String?
    let created: String?
    let starred: String?
    let userRating: Int?
    let replayGain: SubsonicReplayGain?

    var loudness: TrackLoudness? {
        guard let gain = replayGain?.trackGain else { return nil }
        // ReplayGain 2 aims at -18 LUFS; TrackLoudness wants the album gain relative to the track's.
        return TrackLoudness(loudness: -18 - gain, gain: 0, albumGain: replayGain?.albumGain.map { $0 - gain },
                             peak: replayGain?.trackPeak, albumPeak: replayGain?.albumPeak)
    }

    var metadata: PlexMetadata {
        let albumArtist = albumArtists?.first
        let albumArtistName = displayAlbumArtist ?? albumArtist?.name ?? artist
        let container = suffix?.lowercased()
        // Only the file's extension is told: an M4A with a bit depth is ALAC, without it's AAC.
        let codec = container == "m4a" ? ((bitDepth ?? 0) > 0 ? "alac" : "aac") : container
        let media = PlexMedia(
            duration: duration.map { $0 * 1000 }, bitrate: bitRate, audioChannels: channelCount,
            audioCodec: codec, container: container,
            parts: [PlexPart(size: size, container: container, streams: [
                PlexStream(codec: codec, channels: channelCount, bitDepth: bitDepth,
                           samplingRate: samplingRate, bitrate: bitRate),
            ])]
        )
        return PlexMetadata(
            ratingKey: id, type: "track", title: title,
            parentRatingKey: albumId, parentTitle: album, parentThumb: coverArt, parentIndex: discNumber,
            parentYear: year,
            grandparentRatingKey: albumArtist?.id ?? artistId, grandparentTitle: albumArtistName,
            grandparentThumb: (albumArtist?.id ?? artistId).map { "ar-\($0)" },
            originalTitle: artist != albumArtistName ? artist : nil,
            thumb: coverArt, index: track, year: year, duration: duration.map { $0 * 1000 },
            addedAt: seconds(created), lastViewedAt: seconds(played), viewCount: playCount,
            userRating: rating(starred: starred, userRating: userRating),
            genres: genre.map { [PlexTag($0)] }, media: [media]
        )
    }
}

struct SubsonicPlaylist: Decodable, Sendable {
    let id: String
    let name: String
    let comment: String?
    let songCount: Int?
    let duration: Int?
    let created: String?
    let coverArt: String?
    let entry: [SubsonicSong]?

    var metadata: PlexMetadata {
        PlexMetadata(ratingKey: id, type: "playlist", title: name, summary: comment, thumb: coverArt,
                     composite: coverArt, duration: duration.map { $0 * 1000 }, addedAt: seconds(created),
                     leafCount: songCount)
    }
}
