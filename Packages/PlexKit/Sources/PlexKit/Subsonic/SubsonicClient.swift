import CryptoKit
import Foundation

/// Talks to a Subsonic server (Navidrome, Gonic, Airsonic…), with OpenSubsonic extras
/// when the server has them.
///
/// Signs every request with a salted token, `md5(password + salt)`: the password itself
/// is never kept, only the token and its salt.
public struct SubsonicClient: Sendable {
    public struct Credentials: Codable, Sendable, Hashable {
        public let user: String
        public let token: String
        public let salt: String

        /// Hashes the password at once; only the result is kept.
        public init(user: String, password: String) {
            let salt = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
            let digest = Insecure.MD5.hash(data: Data((password + salt).utf8))
            self.user = user
            self.salt = salt
            self.token = digest.map { String(format: "%02x", $0) }.joined()
        }
    }

    public let baseURL: URL
    public let credentials: Credentials
    let http: HTTPClient

    public init(baseURL: URL, credentials: Credentials, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.credentials = credentials
        self.http = HTTPClient(session: session)
    }

    var authQuery: [URLQueryItem] {
        [
            URLQueryItem(name: "u", value: credentials.user),
            URLQueryItem(name: "t", value: credentials.token),
            URLQueryItem(name: "s", value: credentials.salt),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "Orfea"),
            URLQueryItem(name: "f", value: "json"),
        ]
    }

    /// `/rest/<method>` with the signature. Also the URL handed to the audio engine.
    func url(_ method: String, _ query: [String: String] = [:]) -> URL? {
        url(method, items: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    /// With parameters that repeat, like a playlist's `songId`s.
    func url(_ method: String, items: [URLQueryItem]) -> URL? {
        guard var components = URLComponents(url: baseURL.appending(path: "rest/\(method)"), resolvingAgainstBaseURL: false)
        else { return nil }
        components.queryItems = authQuery + items
        return components.url
    }

    /// Calls a method and returns its answer, throwing the server's error when it reports one
    /// (Subsonic answers errors with HTTP 200).
    func call(_ method: String, _ query: [String: String] = [:], timeout: TimeInterval = 30) async throws -> SubsonicResponse {
        try await call(method, items: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) },
                       timeout: timeout)
    }

    func call(_ method: String, items: [URLQueryItem], body: (any Encodable)? = nil, timeout: TimeInterval = 30) async throws -> SubsonicResponse {
        guard let url = url(method, items: items) else { throw PlexError.invalidURL }
        var request = HTTPClient.request(url, method: body == nil ? "GET" : "POST", headers: ["Accept": "application/json"], timeout: timeout)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let envelope = try await http.decode(SubsonicEnvelope.self, from: request)
        let response = envelope.response
        if response.status != "ok" {
            switch response.error?.code {
            case 40, 41, 44: throw PlexError.unauthorized
            case 70: throw SubsonicError.notFound
            default: throw SubsonicError.server(response.error?.message ?? "")
            }
        }
        return response
    }

    /// Where to get a song converted to a FLAC at `sampleRate` at most, from `offset`; `nil`
    /// when the server won't. OpenSubsonic's "transcoding" extension (Navidrome has it):
    /// told what the app plays, the server answers with what it would send.
    func flacStreamURL(for id: String, sampleRate: Int, offset: TimeInterval) async throws -> URL? {
        let song = [URLQueryItem(name: "mediaId", value: id), URLQueryItem(name: "mediaType", value: "song")]
        let decision = try await call("getTranscodeDecision", items: song, body: SubsonicPlayer(flacUpTo: sampleRate), timeout: 10).transcodeDecision
        guard let decision, decision.canTranscode == true, let parameters = decision.transcodeParams else { return nil }
        return url("getTranscodeStream", items: song + [URLQueryItem(name: "transcodeParams", value: parameters),
                                                        URLQueryItem(name: "offset", value: String(Int(offset)))])
    }

    /// Checks the address and the name and password.
    public func ping() async throws -> SubsonicResponse {
        try await call("ping", timeout: 10)
    }
}

public enum SubsonicError: Error, Sendable, Equatable, LocalizedError {
    case notFound
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .notFound: String(localized: "Not found.")
        case .server(let message): message
        }
    }
}

struct SubsonicEnvelope: Decodable {
    let response: SubsonicResponse
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
}
