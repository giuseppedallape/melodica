import Foundation

extension PlexServerClient {
    /// The loudness of an analysed audio stream over its length, in dB (about -60…0):
    /// what Plexamp draws its waveform seek bar from. Empty when the server hasn't
    /// analysed the track yet.
    ///
    /// - Parameters:
    ///   - streamID: the audio stream's `id` (from the track's full metadata).
    ///   - samples: how many points across the whole track.
    public func loudnessLevels(ofStream streamID: Int, samples: Int) async throws -> [Double] {
        let url = try url("/library/streams/\(streamID)/levels", query: [URLQueryItem(name: "subsample", value: String(samples))])
        let request = HTTPClient.request(url, headers: client.headers(token: token))
        return try await http.decode(LevelsResponse.self, from: request).levels
    }
}

/// `{"MediaContainer": {"Level": [{"v": -23.1}, …]}}`
struct LevelsResponse: Decodable {
    let levels: [Double]

    private struct Container: Decodable {
        let Level: [Level]?
    }

    private struct Level: Decodable {
        let v: Double
    }

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let container = try c.decode(Container.self, forKey: .mediaContainer)
        levels = (container.Level ?? []).map(\.v)
    }
}
