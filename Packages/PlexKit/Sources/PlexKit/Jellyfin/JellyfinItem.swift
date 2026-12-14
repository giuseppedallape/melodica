import Foundation

/// The parts of Jellyfin's `BaseItemDto` Melodica uses.
struct JellyfinItem: Decodable, Sendable {
    struct NameID: Decodable, Sendable {
        let name: String?
        let id: String
        enum CodingKeys: String, CodingKey { case name = "Name", id = "Id" }
    }

    struct UserData: Decodable, Sendable {
        let playCount: Int?
        let isFavorite: Bool?
        let lastPlayedDate: String?
        enum CodingKeys: String, CodingKey {
            case playCount = "PlayCount", isFavorite = "IsFavorite", lastPlayedDate = "LastPlayedDate"
        }
    }

    struct MediaSource: Decodable, Sendable {
        let container: String?
        let size: Int64?
        let bitrate: Int?
        let mediaStreams: [MediaStream]?
        enum CodingKeys: String, CodingKey {
            case container = "Container", size = "Size", bitrate = "Bitrate", mediaStreams = "MediaStreams"
        }
    }

    struct MediaStream: Decodable, Sendable {
        let type: String?
        let codec: String?
        let bitDepth: Int?
        let sampleRate: Int?
        let channels: Int?
        let bitRate: Int?
        enum CodingKeys: String, CodingKey {
            case type = "Type", codec = "Codec", bitDepth = "BitDepth", sampleRate = "SampleRate"
            case channels = "Channels", bitRate = "BitRate"
        }
    }

    let id: String
    let name: String?
    let sortName: String?
    let type: String?
    let overview: String?
    let albumID: String?
    let album: String?
    let albumArtist: String?
    let albumArtists: [NameID]?
    let artistItems: [NameID]?
    let albumPrimaryImageTag: String?
    let imageTags: [String: String]?
    let productionYear: Int?
    let premiereDate: String?
    let dateCreated: String?
    /// 100-nanosecond units.
    let runTimeTicks: Int64?
    let indexNumber: Int?
    let parentIndexNumber: Int?
    let childCount: Int?
    let genres: [String]?
    let userData: UserData?
    let mediaSources: [MediaSource]?
    let mediaType: String?
    /// dB to bring the track to -18 LUFS (Jellyfin 10.9+).
    let normalizationGain: Double?

    enum CodingKeys: String, CodingKey {
        case id = "Id", name = "Name", sortName = "SortName", type = "Type", overview = "Overview"
        case albumID = "AlbumId", album = "Album", albumArtist = "AlbumArtist", albumArtists = "AlbumArtists"
        case artistItems = "ArtistItems", albumPrimaryImageTag = "AlbumPrimaryImageTag", imageTags = "ImageTags"
        case productionYear = "ProductionYear", premiereDate = "PremiereDate", dateCreated = "DateCreated"
        case runTimeTicks = "RunTimeTicks", indexNumber = "IndexNumber", parentIndexNumber = "ParentIndexNumber"
        case childCount = "ChildCount", genres = "Genres", userData = "UserData", mediaSources = "MediaSources"
        case mediaType = "MediaType", normalizationGain = "NormalizationGain"
    }

    /// Milliseconds.
    var duration: Int? { runTimeTicks.map { Int($0 / 10_000) } }

    static func seconds(_ date: String?) -> Int? {
        guard let date, date.count >= 19 else { return nil }
        // "2024-05-01T12:34:56.1234567Z": fractions past milliseconds trip the formatter.
        return ISO8601DateFormatter().date(from: String(date.prefix(19)) + "Z").map { Int($0.timeIntervalSince1970) }
    }

    /// The app's model. Artwork paths are item ids (`imageURL` turns them into URLs);
    /// favourites are a 10 rating, as in Plex.
    var metadata: PlexMetadata {
        let hasImage = imageTags?["Primary"] != nil
        let rating: Double? = userData?.isFavorite == true ? 10 : nil
        let played = Self.seconds(userData?.lastPlayedDate)
        let genres = genres?.map { PlexTag($0) }
        switch type {
        case "MusicArtist":
            return PlexMetadata(
                ratingKey: id, type: "artist", title: name ?? "", titleSort: sortName, summary: overview,
                thumb: hasImage ? id : nil, art: hasImage ? id : nil, addedAt: Self.seconds(dateCreated),
                lastViewedAt: played, viewCount: userData?.playCount, childCount: childCount,
                userRating: rating, genres: genres
            )
        case "MusicAlbum":
            let artist = albumArtists?.first
            return PlexMetadata(
                ratingKey: id, type: "album", title: name ?? "", titleSort: sortName, summary: overview,
                parentRatingKey: artist?.id, parentTitle: albumArtist ?? artist?.name, parentThumb: artist?.id,
                thumb: hasImage ? id : nil, year: productionYear, duration: duration,
                addedAt: Self.seconds(dateCreated), lastViewedAt: played, viewCount: userData?.playCount,
                leafCount: childCount, userRating: rating,
                originallyAvailableAt: premiereDate.map { String($0.prefix(10)) }, genres: genres
            )
        case "Playlist":
            return PlexMetadata(
                ratingKey: id, type: "playlist", title: name ?? "", summary: overview,
                thumb: hasImage ? id : nil, composite: hasImage ? id : nil, duration: duration,
                addedAt: Self.seconds(dateCreated), leafCount: childCount
            )
        default:
            let albumArtist = albumArtists?.first
            let artists = artistItems?.compactMap(\.name).joined(separator: ", ")
            let source = mediaSources?.first
            let stream = source?.mediaStreams?.first { $0.type == "Audio" }
            let media = source.map { source in
                PlexMedia(
                    duration: duration, bitrate: source.bitrate.map { $0 / 1000 },
                    audioChannels: stream?.channels, audioCodec: stream?.codec ?? source.container,
                    container: source.container,
                    parts: [PlexPart(size: source.size, container: source.container, streams: stream.map {
                        [PlexStream(codec: $0.codec, channels: $0.channels, bitDepth: $0.bitDepth,
                                    samplingRate: $0.sampleRate, bitrate: $0.bitRate.map { $0 / 1000 })]
                    } ?? [])]
                )
            }
            return PlexMetadata(
                ratingKey: id, type: "track", title: name ?? "", titleSort: sortName,
                parentRatingKey: albumID, parentTitle: self.album,
                parentThumb: albumPrimaryImageTag != nil ? albumID : nil, parentIndex: parentIndexNumber,
                parentYear: productionYear,
                grandparentRatingKey: albumArtist?.id ?? artistItems?.first?.id,
                grandparentTitle: self.albumArtist ?? albumArtist?.name ?? artists,
                grandparentThumb: albumArtist?.id,
                originalTitle: artists != nil && artists != self.albumArtist ? artists : nil,
                thumb: hasImage ? id : nil, index: indexNumber, year: productionYear, duration: duration,
                addedAt: Self.seconds(dateCreated), lastViewedAt: played, viewCount: userData?.playCount,
                userRating: rating, genres: genres, media: media.map { [$0] }
            )
        }
    }
}

struct JellyfinItems: Decodable, Sendable {
    let items: [JellyfinItem]
    let totalRecordCount: Int?
    enum CodingKeys: String, CodingKey { case items = "Items", totalRecordCount = "TotalRecordCount" }
}
