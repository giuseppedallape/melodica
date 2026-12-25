import Foundation

// Memberwise initialisers for servers whose JSON isn't Plex's (Jellyfin, Subsonic): they
// build the app's model from their own types.

extension PlexMetadata {
    init(
        ratingKey: String, type: String, title: String,
        key: String? = nil, guid: String? = nil, titleSort: String? = nil, summary: String? = nil,
        parentRatingKey: String? = nil, parentTitle: String? = nil, parentThumb: String? = nil,
        parentIndex: Int? = nil, parentYear: Int? = nil,
        grandparentRatingKey: String? = nil, grandparentTitle: String? = nil, grandparentThumb: String? = nil,
        originalTitle: String? = nil, thumb: String? = nil, art: String? = nil, composite: String? = nil,
        index: Int? = nil, year: Int? = nil, duration: Int? = nil, addedAt: Int? = nil,
        lastViewedAt: Int? = nil, viewCount: Int? = nil, leafCount: Int? = nil, childCount: Int? = nil,
        userRating: Double? = nil, smart: Bool? = nil, studio: String? = nil,
        originallyAvailableAt: String? = nil, genres: [PlexTag]? = nil,
        formats: [PlexTag]? = nil, subformats: [PlexTag]? = nil, media: [PlexMedia]? = nil
    ) {
        self.ratingKey = ratingKey
        self.key = key
        self.guid = guid
        self.type = type
        self.title = title
        self.titleSort = titleSort
        self.summary = summary
        self.parentRatingKey = parentRatingKey
        self.parentTitle = parentTitle
        self.parentThumb = parentThumb
        self.parentIndex = parentIndex
        self.parentYear = parentYear
        self.grandparentRatingKey = grandparentRatingKey
        self.grandparentTitle = grandparentTitle
        self.grandparentThumb = grandparentThumb
        self.originalTitle = originalTitle
        self.thumb = thumb
        self.art = art
        self.composite = composite
        self.index = index
        self.year = year
        self.duration = duration
        self.addedAt = addedAt
        self.lastViewedAt = lastViewedAt
        self.viewCount = viewCount
        self.leafCount = leafCount
        self.childCount = childCount
        self.userRating = userRating
        self.smart = smart
        self.studio = studio
        self.originallyAvailableAt = originallyAvailableAt
        self.genres = genres
        self.formats = formats
        self.subformats = subformats
        self.media = media
    }

    /// The same item with another play count (servers that only count plays per track).
    func with(viewCount: Int?) -> PlexMetadata {
        PlexMetadata(
            ratingKey: ratingKey, type: type, title: title, key: key, guid: guid, titleSort: titleSort,
            summary: summary, parentRatingKey: parentRatingKey, parentTitle: parentTitle,
            parentThumb: parentThumb, parentIndex: parentIndex, parentYear: parentYear,
            grandparentRatingKey: grandparentRatingKey, grandparentTitle: grandparentTitle,
            grandparentThumb: grandparentThumb, originalTitle: originalTitle, thumb: thumb, art: art,
            composite: composite, index: index, year: year, duration: duration, addedAt: addedAt,
            lastViewedAt: lastViewedAt, viewCount: viewCount, leafCount: leafCount, childCount: childCount,
            userRating: userRating, smart: smart, studio: studio,
            originallyAvailableAt: originallyAvailableAt, genres: genres,
            formats: formats, subformats: subformats, media: media
        )
    }
}

extension PlexTag {
    init(_ tag: String) { self.tag = tag }
}

extension PlexMedia {
    init(duration: Int?, bitrate: Int?, audioChannels: Int?, audioCodec: String?, container: String?, parts: [PlexPart]) {
        self.id = nil
        self.duration = duration
        self.bitrate = bitrate
        self.audioChannels = audioChannels
        self.audioCodec = audioCodec
        self.container = container
        self.parts = parts
    }
}

extension PlexPart {
    init(size: Int64?, container: String?, streams: [PlexStream]) {
        self.id = nil
        self.key = nil
        self.duration = nil
        self.file = nil
        self.size = size
        self.container = container
        self.streams = streams
    }
}

extension PlexStream {
    /// An audio stream.
    init(codec: String?, channels: Int?, bitDepth: Int?, samplingRate: Int?, bitrate: Int?) {
        self.id = nil
        self.key = nil
        self.streamType = 2
        self.format = nil
        self.provider = nil
        self.codec = codec
        self.channels = channels
        self.bitDepth = bitDepth
        self.samplingRate = samplingRate
        self.bitrate = bitrate
        self.loudness = nil
        self.gain = nil
        self.albumGain = nil
        self.peak = nil
        self.albumPeak = nil
    }
}

extension PlexHub {
    init(identifier: String, title: String, type: String, items: [PlexMetadata]) {
        self.hubIdentifier = identifier
        self.title = title
        self.type = type
        self.size = items.count
        self.metadata = items
    }
}
