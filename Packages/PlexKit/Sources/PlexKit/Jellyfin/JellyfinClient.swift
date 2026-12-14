import Foundation

/// Talks to a Jellyfin server: sign-in (Quick Connect or name and password) and JSON requests.
///
/// Requests carry the `Authorization: MediaBrowser …` header Jellyfin clients use; URLs
/// handed to the audio engine (which can't set headers) carry `api_key` instead.
public struct JellyfinClient: Sendable {
    public let baseURL: URL
    public let deviceID: String
    let token: String?
    let http: HTTPClient

    public init(baseURL: URL, deviceID: String, token: String? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.deviceID = deviceID
        self.token = token
        self.http = HTTPClient(session: session)
    }

    public func signedIn(token: String) -> JellyfinClient {
        JellyfinClient(baseURL: baseURL, deviceID: deviceID, token: token, session: http.session)
    }

    // MARK: Requests

    var headers: [String: String] {
        #if os(macOS)
        let device = "Mac"
        #elseif os(watchOS)
        let device = "Apple Watch"
        #else
        let device = "iPhone"
        #endif
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        var value = #"MediaBrowser Client="Melodica", Device="\#(device)", DeviceId="\#(deviceID)", Version="\#(version)""#
        if let token { value += #", Token="\#(token)""# }
        return ["Authorization": value, "Accept": "application/json"]
    }

    func url(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)
        else { throw PlexError.invalidURL }
        let items = query.filter { $0.value != nil }
        if !items.isEmpty { components.queryItems = items }
        guard let url = components.url else { throw PlexError.invalidURL }
        return url
    }

    /// A URL for the audio engine or a download: the token goes in the query.
    func mediaURL(_ path: String, query: [URLQueryItem] = []) -> URL? {
        try? url(path, query: query + [URLQueryItem(name: "api_key", value: token)])
    }

    func get<T: Decodable>(_ type: T.Type, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await http.decode(T.self, from: HTTPClient.request(try url(path, query: query), headers: headers))
    }

    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: (any Encodable)? = nil) async throws -> Data {
        var request = HTTPClient.request(try url(path, query: query), method: method, headers: headers)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return try await http.data(for: request)
    }

    // MARK: Server

    public struct PublicInfo: Decodable, Sendable {
        public let serverName: String
        public let id: String
        public let version: String?
        enum CodingKeys: String, CodingKey { case serverName = "ServerName", id = "Id", version = "Version" }
    }

    /// Answers without signing in: checks the address is a Jellyfin server.
    public func publicInfo() async throws -> PublicInfo {
        let request = HTTPClient.request(try url("/System/Info/Public"), headers: headers, timeout: 8)
        return try await http.decode(PublicInfo.self, from: request)
    }

    // MARK: Sign-in

    public struct Session: Codable, Sendable, Hashable {
        public let token: String
        public let userID: String
        public let userName: String
    }

    private struct AuthResult: Decodable {
        struct User: Decodable {
            let id: String
            let name: String
            enum CodingKeys: String, CodingKey { case id = "Id", name = "Name" }
        }
        let accessToken: String
        let user: User
        enum CodingKeys: String, CodingKey { case accessToken = "AccessToken", user = "User" }
        var session: Session { Session(token: accessToken, userID: user.id, userName: user.name) }
    }

    public func signIn(user: String, password: String) async throws -> Session {
        struct Body: Encodable { let Username: String; let Pw: String }
        let data = try await send("POST", "/Users/AuthenticateByName", body: Body(Username: user, Pw: password))
        return try JSONDecoder().decode(AuthResult.self, from: data).session
    }

    public struct QuickConnect: Decodable, Sendable {
        /// Shown to the user, who approves it in another Jellyfin app or the web dashboard.
        public let code: String
        let secret: String
        enum CodingKeys: String, CodingKey { case code = "Code", secret = "Secret" }
    }

    /// Starts Quick Connect. Fails when the server has it turned off.
    public func startQuickConnect() async throws -> QuickConnect {
        let data = try await send("POST", "/QuickConnect/Initiate")
        return try JSONDecoder().decode(QuickConnect.self, from: data)
    }

    /// Waits until the code is approved, then signs in with it.
    public func finishQuickConnect(_ quickConnect: QuickConnect) async throws -> Session {
        struct State: Decodable {
            let authenticated: Bool
            enum CodingKeys: String, CodingKey { case authenticated = "Authenticated" }
        }
        while true {
            try Task.checkCancellation()
            let state = try await get(State.self, "/QuickConnect/Connect", query: [URLQueryItem(name: "secret", value: quickConnect.secret)])
            if state.authenticated { break }
            try await Task.sleep(for: .seconds(2))
        }
        struct Body: Encodable { let Secret: String }
        let data = try await send("POST", "/Users/AuthenticateWithQuickConnect", body: Body(Secret: quickConnect.secret))
        return try JSONDecoder().decode(AuthResult.self, from: data).session
    }

    // MARK: Libraries

    public struct View: Codable, Sendable, Hashable {
        public let id: String
        public let name: String
        public let collectionType: String?
        enum CodingKeys: String, CodingKey { case id = "Id", name = "Name", collectionType = "CollectionType" }
    }

    /// The user's music libraries.
    public func musicLibraries(userID: String) async throws -> [View] {
        struct Views: Decodable {
            let items: [View]
            enum CodingKeys: String, CodingKey { case items = "Items" }
        }
        return try await get(Views.self, "/Users/\(userID)/Views").items.filter { $0.collectionType == "music" }
    }
}
