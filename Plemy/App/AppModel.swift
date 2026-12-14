import SwiftUI
import PlexKit

/// Sign-in, server choice and connection. Owns the app's top-level phase.
@Observable
final class AppModel {
    enum Phase {
        case launching
        case signedOut
        case awaitingApproval(URL)
        case choosingServer([PlexResource])
        case connecting(serverName: String?)
        case ready(Library)
        case failed(String)
        /// The server can't be reached but there is downloaded music to play.
        case offline
    }

    private(set) var phase: Phase = .launching
    /// A `plemy://` link from a widget, kept until the library is on screen to open it
    /// (it can arrive while the app is still connecting).
    var pendingLink: DeepLink?
    private(set) var user: PlexUser?

    var library: Library? {
        if case .ready(let library) = phase { library } else { nil }
    }

    @ObservationIgnored let clientInfo = PlexClientInfo.current()
    @ObservationIgnored private lazy var plexTV = PlexTVClient(client: clientInfo)
    @ObservationIgnored private let keychain = KeychainStore(service: "dev.plemy.Plemy")
    @ObservationIgnored private var accountToken: String?
    @ObservationIgnored private var servers: [PlexResource] = []
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var isStarting = false
    /// Receives the account whenever it's ready or gone, for the Apple Watch.
    @ObservationIgnored var watchLink: WatchLink?
    @ObservationIgnored private let webAuth = WebAuthSession()

    private enum Keys {
        static let accountToken = "plex.accountToken"
        static let selectedServer = "plex.selectedServer"
        /// The server, address and library of the last connection (the server's own
        /// token is in it, hence the Keychain).
        static let lastSession = "plex.lastSession"
        /// A Jellyfin server, user and library (with the user's token, hence the Keychain).
        static let jellyfin = "jellyfin.session"
        /// A Subsonic server and the salted token for it (never the password).
        static let subsonic = "subsonic.session"
        /// "jellyfin" or "subsonic" when one of those is the open server, else Plex.
        static let activeServer = "activeServer"
    }

    /// Everything needed to open a Jellyfin library again.
    struct JellyfinLogin: Codable {
        let url: URL
        let serverID: String
        let serverName: String
        let session: JellyfinClient.Session
        let library: JellyfinClient.View
    }

    /// Everything needed to open a Subsonic server again.
    struct SubsonicLogin: Codable {
        let url: URL
        let serverName: String
        let credentials: SubsonicClient.Credentials
    }

    /// The account name for Settings, whichever server is open.
    var accountName: String? {
        if let jellyfin = library?.server as? JellyfinMusicServer { return jellyfin.session.userName }
        if let subsonic = library?.server as? SubsonicMusicServer { return subsonic.client.credentials.user }
        return user?.displayName
    }


    /// Enough to open the library again without asking plex.tv anything.
    private struct SavedSession: Codable {
        let resource: PlexResource
        let connection: PlexConnection
        let section: PlexLibrarySection
    }

    // MARK: Launch

    func start() async {
        // Once: the window and a widget's button may both ask at launch.
        guard case .launching = phase, !isStarting else { return }
        isStarting = true
        switch UserDefaults.standard.string(forKey: Keys.activeServer) {
        case "jellyfin":
            if let login = savedJellyfin() { await openJellyfin(login); return }
        case "subsonic":
            if let login = savedSubsonic() { await openSubsonic(login); return }
        default: break
        }
        guard let token = keychain.string(for: Keys.accountToken) else {
            phase = .signedOut
            return
        }
        accountToken = token
        if await reopenLastSession(token: token) { return }
        await loadServers()
    }

    /// The address that worked last time, checked with one quick request: on the same
    /// network the library opens in a blink. Then plex.tv is asked, in the background,
    /// for anything that changed.
    private func reopenLastSession(token: String) async -> Bool {
        guard let json = keychain.string(for: Keys.lastSession),
              let saved = try? JSONDecoder().decode(SavedSession.self, from: Data(json.utf8))
        else { return false }
        var connection = saved.connection
        if await !PlexConnectionResolver.isReachable(connection, resource: saved.resource, client: clientInfo) {
            // Another network: the server's other known addresses, still without plex.tv.
            guard let other = try? await PlexConnectionResolver.resolve(saved.resource, client: clientInfo, timeout: 3)
            else { return false }
            connection = other
        }
        guard let server = try? PlexServerClient(resource: saved.resource, connection: connection, accountToken: token, client: clientInfo)
        else { return false }
        open(Library(server: PlexMusicServer(client: server, section: saved.section), connection: connection), resource: saved.resource, token: token)
        Task { await refreshAccount(token: token) }
        return true
    }

    /// Servers and profile from plex.tv, without touching what's open.
    private func refreshAccount(token: String) async {
        async let account = plexTV.user(token: token)
        do {
            servers = try await plexTV.servers(token: token)
        } catch PlexError.unauthorized {
            signOut()
            return
        } catch {}
        user = try? await account
        // New addresses or token for the open server: remembered for next time.
        if let library, let plex = library.server as? PlexMusicServer, let connection = library.connection,
           let resource = servers.first(where: { $0.clientIdentifier == plex.id }) {
            save(SavedSession(resource: resource, connection: connection, section: plex.section))
        }
    }

    private func save(_ session: SavedSession) {
        if let data = try? JSONEncoder().encode(session) {
            keychain.set(String(decoding: data, as: UTF8.self), for: Keys.lastSession)
        }
    }

    private func open(_ library: Library, resource: PlexResource, token: String) {
        UserDefaults.standard.removeObject(forKey: Keys.activeServer)
        UserDefaults.standard.set(resource.clientIdentifier, forKey: Keys.selectedServer)
        if let plex = library.server as? PlexMusicServer, let connection = library.connection {
            save(SavedSession(resource: resource, connection: connection, section: plex.section))
        }
        phase = .ready(library)
        watchLink?.sendCredentials(token: token, serverID: resource.clientIdentifier)
    }

    func retry() async {
        if accountToken == nil { phase = .signedOut } else { await loadServers() }
    }

    // MARK: Sign-in

    func signIn() {
        signInTask?.cancel()
        signInTask = Task {
            do {
                let pin = try await plexTV.createPin()
                // No forwardUrl: plex.tv ignores custom schemes and lands on watch.plex.tv instead.
                let url = plexTV.authURL(for: pin)
                phase = .awaitingApproval(url)
                webAuth.start(url: url)
                let token = try await plexTV.waitForToken(pin: pin)
                webAuth.cancel()
                keychain.set(token, for: Keys.accountToken)
                accountToken = token
                await loadServers()
            } catch {
                webAuth.cancel()
                guard !Task.isCancelled else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// Shows the plex.tv page again if the user closed the sheet before approving.
    func reopenSignInPage() {
        if case .awaitingApproval(let url) = phase { webAuth.start(url: url) }
    }

    func cancelSignIn() {
        webAuth.cancel()
        signInTask?.cancel()
        signInTask = nil
        phase = .signedOut
    }

    func signOut() {
        signInTask?.cancel()
        keychain.set(nil, for: Keys.accountToken)
        UserDefaults.standard.removeObject(forKey: Keys.selectedServer)
        keychain.set(nil, for: Keys.lastSession)
        QueueStore.clear()
        watchLink?.sendCredentials(token: nil, serverID: nil)
        accountToken = nil
        user = nil
        servers = []
        phase = .signedOut
    }

    // MARK: Servers

    private func loadServers() async {
        guard let token = accountToken else {
            phase = .signedOut
            return
        }
        phase = .connecting(serverName: nil)
        do {
            async let account = plexTV.user(token: token)
            servers = try await plexTV.servers(token: token)
            user = try? await account

            let savedID = UserDefaults.standard.string(forKey: Keys.selectedServer)
            if let saved = servers.first(where: { $0.clientIdentifier == savedID }) {
                await connect(to: saved)
            } else if servers.count == 1 {
                await connect(to: servers[0])
            } else {
                phase = .choosingServer(servers)
            }
        } catch PlexError.unauthorized {
            signOut()
        } catch {
            failOrGoOffline(error)
        }
    }

    func chooseAnotherServer() {
        phase = .choosingServer(servers)
    }

    func connect(to resource: PlexResource) async {
        guard let token = accountToken else { return }
        phase = .connecting(serverName: resource.name)
        do {
            let connection = try await PlexConnectionResolver.resolve(resource, client: clientInfo)
            let server = try PlexServerClient(resource: resource, connection: connection, accountToken: token, client: clientInfo)
            guard let section = try await server.musicSections().first else {
                phase = .failed(String(localized: "\(resource.name) has no music library."))
                return
            }
            open(Library(server: PlexMusicServer(client: server, section: section), connection: connection), resource: resource, token: token)
        } catch {
            failOrGoOffline(error)
        }
    }

    // MARK: Jellyfin

    private func savedSubsonic() -> SubsonicLogin? {
        keychain.string(for: Keys.subsonic).flatMap { try? JSONDecoder().decode(SubsonicLogin.self, from: Data($0.utf8)) }
    }

    /// Opens a Subsonic server (Navidrome) and makes it the one to open at launch.
    func openSubsonic(_ login: SubsonicLogin) async {
        if let data = try? JSONEncoder().encode(login) {
            keychain.set(String(decoding: data, as: UTF8.self), for: Keys.subsonic)
        }
        UserDefaults.standard.set("subsonic", forKey: Keys.activeServer)
        phase = .connecting(serverName: login.serverName)
        let client = SubsonicClient(baseURL: login.url, credentials: login.credentials)
        do {
            _ = try await client.ping()
            phase = .ready(Library(server: SubsonicMusicServer(client: client, serverName: login.serverName)))
        } catch PlexError.unauthorized {
            await disconnectServer()
        } catch {
            failOrGoOffline(error)
        }
    }

    private func savedJellyfin() -> JellyfinLogin? {
        keychain.string(for: Keys.jellyfin).flatMap { try? JSONDecoder().decode(JellyfinLogin.self, from: Data($0.utf8)) }
    }

    /// Opens a Jellyfin library and makes it the server to open at launch.
    func openJellyfin(_ login: JellyfinLogin) async {
        if let data = try? JSONEncoder().encode(login) {
            keychain.set(String(decoding: data, as: UTF8.self), for: Keys.jellyfin)
        }
        UserDefaults.standard.set("jellyfin", forKey: Keys.activeServer)
        phase = .connecting(serverName: login.serverName)
        let client = JellyfinClient(baseURL: login.url, deviceID: clientInfo.identifier)
        do {
            _ = try await client.publicInfo()
            let server = JellyfinMusicServer(client: client, session: login.session, serverID: login.serverID,
                                             serverName: login.serverName, library: login.library)
            phase = .ready(Library(server: server))
        } catch {
            failOrGoOffline(error)
        }
    }

    /// Leaves Jellyfin or Navidrome: back to Plex when signed in there, else to the welcome screen.
    func disconnectServer() async {
        keychain.set(nil, for: Keys.jellyfin)
        keychain.set(nil, for: Keys.subsonic)
        UserDefaults.standard.removeObject(forKey: Keys.activeServer)
        QueueStore.clear()
        if accountToken == nil, let token = keychain.string(for: Keys.accountToken) { accountToken = token }
        if accountToken == nil { phase = .signedOut } else { await loadServers() }
    }

    // MARK: Offline

    /// No network or server: with downloads, open them instead of an error screen.
    private func failOrGoOffline(_ error: any Error) {
        if Self.isConnectivityError(error), DownloadFiles.hasCompletedDownloads {
            phase = .offline
        } else {
            phase = .failed(error.localizedDescription)
        }
    }

    private static func isConnectivityError(_ error: any Error) -> Bool {
        if case PlexError.noReachableConnection = error { return true }
        guard let urlError = error as? URLError else { return false }
        return [.notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost,
                .networkConnectionLost, .dnsLookupFailed, .dataNotAllowed].contains(urlError.code)
    }
}
