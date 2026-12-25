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
    /// A `orfea://` link from a widget, kept until the library is on screen to open it
    /// (it can arrive while the app is still connecting).
    var pendingLink: DeepLink?
    private(set) var user: PlexUser? {
        // Kept for the server list in Settings, which shows it while another server is open.
        didSet { if let name = user?.displayName { UserDefaults.standard.set(name, forKey: Keys.plexUserName) } }
    }

    var library: Library? {
        if case .ready(let library) = phase { library } else { nil }
    }

    @ObservationIgnored let clientInfo = PlexClientInfo.current()
    @ObservationIgnored private lazy var plexTV = PlexTVClient(client: clientInfo)
    @ObservationIgnored private let keychain = KeychainStore(service: "dev.orfea.Orfea")
    @ObservationIgnored private var accountToken: String?
    @ObservationIgnored private var servers: [PlexResource] = []
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var isCheckingConnection = false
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
        static let plexUserName = "plex.userName"
    }

    /// Everything needed to open a Jellyfin library again.
    struct JellyfinLogin: Codable {
        let url: URL
        let serverID: String
        let serverName: String
        let session: JellyfinClient.Session
        let library: JellyfinClient.View
    }

    /// The kinds of server Orfea can open.
    enum ServerKind: String, CaseIterable, Identifiable {
        case plex, jellyfin, subsonic
        var id: Self { self }
    }

    /// Bumped whenever a sign-in is saved or forgotten, so views asking `account(for:)` update.
    private var accountsVersion = 0

    /// The kind of server that's open, or that opens at launch.
    var activeKind: ServerKind {
        switch library?.server {
        case is JellyfinMusicServer: .jellyfin
        case is SubsonicMusicServer: .subsonic
        case is PlexMusicServer: .plex
        default: UserDefaults.standard.string(forKey: Keys.activeServer).flatMap(ServerKind.init) ?? .plex
        }
    }

    /// Who is signed in on each kind of server ("giuseppe · fin.example.com"), nil when nobody is.
    func account(for kind: ServerKind) -> String? {
        _ = accountsVersion
        switch kind {
        case .plex:
            guard accountToken != nil || keychain.string(for: Keys.accountToken) != nil else { return nil }
            let name = user?.displayName ?? UserDefaults.standard.string(forKey: Keys.plexUserName) ?? "Plex"
            let server = keychain.string(for: Keys.lastSession)
                .flatMap { try? JSONDecoder().decode(SavedSession.self, from: Data($0.utf8)) }?.resource.name
            return [name, server].compactMap(\.self).joined(separator: " · ")
        case .jellyfin:
            return savedJellyfin().map { "\($0.session.userName) · \($0.serverName)" }
        case .subsonic:
            return savedSubsonic().map { "\($0.credentials.user) · \($0.url.host() ?? $0.serverName)" }
        }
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
        if activeKind != .plex, account(for: activeKind) != nil {
            await switchTo(activeKind)
            return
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
        var isUsable = false
        if !connection.relay {
            isUsable = await PlexConnectionResolver.isReachable(connection, resource: saved.resource, client: clientInfo)
        }
        if !isUsable {
            // Another network (or the slow relay last time): the server's other known addresses, still without plex.tv.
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

    /// The network changed or the server stopped answering: if its address no longer works
    /// (home to away, a VPN, a new IP) the library goes on at one that does. The pages and
    /// the music stay where they are.
    func checkConnection() async {
        guard !isCheckingConnection, let library, let connection = library.connection,
              let plex = library.server as? PlexMusicServer, let token = accountToken,
              let json = keychain.string(for: Keys.lastSession),
              let saved = try? JSONDecoder().decode(SavedSession.self, from: Data(json.utf8)),
              saved.resource.clientIdentifier == plex.id
        else { return }
        isCheckingConnection = true
        defer { isCheckingConnection = false }

        // Plex's relay works but is slow: from there, a direct address is always worth a look.
        if !connection.relay,
           await PlexConnectionResolver.isReachable(connection, resource: saved.resource, client: clientInfo) { return }
        var resource = saved.resource
        var found = try? await PlexConnectionResolver.resolve(resource, client: clientInfo)
        if found == nil, let current = try? await plexTV.servers(token: token).first(where: { $0.clientIdentifier == plex.id }) {
            resource = current
            found = try? await PlexConnectionResolver.resolve(resource, client: clientInfo)
        }
        // The same one answering again, or another server opened meanwhile: nothing to do.
        guard let found, found != connection, self.library === library,
              let server = try? PlexServerClient(resource: resource, connection: found, accountToken: token, client: clientInfo)
        else { return }
        let moved = Library(server: PlexMusicServer(client: server, section: plex.section), connection: found)
        moved.resume(from: library)
        open(moved, resource: resource, token: token)
    }

    /// Servers and profile from plex.tv, without touching what's open.
    private func refreshAccount(token: String) async {
        async let account = plexTV.user(token: token)
        do {
            servers = try await plexTV.servers(token: token)
        } catch PlexError.unauthorized {
            await forget(.plex)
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
        syncWatch()
    }

    func retry() async {
        if account(for: activeKind) != nil {
            await switchTo(activeKind)
        } else {
            phase = .signedOut
        }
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
                accountsVersion += 1
                UserDefaults.standard.removeObject(forKey: Keys.activeServer)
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

    /// Back to the server that was open, if any, else to the welcome screen.
    func cancelSignIn() {
        webAuth.cancel()
        signInTask?.cancel()
        signInTask = nil
        if let other = ServerKind.allCases.first(where: { $0 != .plex && account(for: $0) != nil }) {
            Task { await switchTo(other) }
        } else {
            phase = .signedOut
        }
    }

    /// Signs out of every server.
    func signOut() {
        signInTask?.cancel()
        forgetCredentials(.plex)
        forgetCredentials(.jellyfin)
        forgetCredentials(.subsonic)
        UserDefaults.standard.removeObject(forKey: Keys.activeServer)
        QueueStore.clear()
        LyricsStore.clear()
        RecentSearches.clearAll()
        phase = .signedOut
        syncWatch() // Only now that nothing is open: the Watch signs out too.
    }

    // MARK: Switching

    /// Opens another kind of server with its saved sign-in, or starts signing in to Plex.
    func switchTo(_ kind: ServerKind) async {
        switch kind {
        case .plex:
            UserDefaults.standard.removeObject(forKey: Keys.activeServer)
            guard let token = accountToken ?? keychain.string(for: Keys.accountToken) else {
                signIn()
                return
            }
            accountToken = token
            if await reopenLastSession(token: token) { return }
            await loadServers()
        case .jellyfin:
            if let login = savedJellyfin() { await openJellyfin(login) }
        case .subsonic:
            if let login = savedSubsonic() { await openSubsonic(login) }
        }
    }

    /// Signs out of one kind of server. If it was open, another signed-in one opens, or
    /// the welcome screen.
    func forget(_ kind: ServerKind) async {
        let wasOpen = kind == activeKind
        forgetCredentials(kind)
        guard wasOpen else { return }
        UserDefaults.standard.removeObject(forKey: Keys.activeServer)
        if let next = ServerKind.allCases.first(where: { account(for: $0) != nil }) {
            await switchTo(next)
        } else {
            phase = .signedOut
        }
        syncWatch()
    }

    private func forgetCredentials(_ kind: ServerKind) {
        switch kind {
        case .plex:
            keychain.set(nil, for: Keys.accountToken)
            UserDefaults.standard.removeObject(forKey: Keys.selectedServer)
            UserDefaults.standard.removeObject(forKey: Keys.plexUserName)
            keychain.set(nil, for: Keys.lastSession)
            accountToken = nil
            user = nil
            servers = []
        case .jellyfin:
            keychain.set(nil, for: Keys.jellyfin)
        case .subsonic:
            keychain.set(nil, for: Keys.subsonic)
        }
        accountsVersion += 1
        // The open server's own sign-in: the Watch hears once another one is open, or none.
        if kind != activeKind { syncWatch() }
    }

    /// Tells the Watch which server to use: the one open here, Plex or not.
    func syncWatch() {
        let token = accountToken ?? keychain.string(for: Keys.accountToken)
        let plexServer = UserDefaults.standard.string(forKey: Keys.selectedServer)
        var session: RemoteServerSession?
        switch library?.server {
        case let server as JellyfinMusicServer:
            session = .jellyfin(url: server.client.baseURL, deviceID: server.client.deviceID, serverID: server.serverID,
                                serverName: server.name, session: server.session, library: server.library)
        case let server as SubsonicMusicServer:
            session = .subsonic(url: server.client.baseURL, serverName: server.name, credentials: server.client.credentials)
        default:
            break
        }
        watchLink?.sendCredentials(token: token, serverID: plexServer, session: session)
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
            await forget(.plex)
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

    // MARK: Jellyfin and Subsonic

    private func savedSubsonic() -> SubsonicLogin? {
        keychain.string(for: Keys.subsonic).flatMap { try? JSONDecoder().decode(SubsonicLogin.self, from: Data($0.utf8)) }
    }

    /// Opens a Subsonic server (Navidrome) and makes it the one to open at launch.
    func openSubsonic(_ login: SubsonicLogin) async {
        if let data = try? JSONEncoder().encode(login) {
            keychain.set(String(decoding: data, as: UTF8.self), for: Keys.subsonic)
            accountsVersion += 1
        }
        UserDefaults.standard.set("subsonic", forKey: Keys.activeServer)
        phase = .connecting(serverName: login.serverName)
        let client = SubsonicClient(baseURL: login.url, credentials: login.credentials)
        do {
            _ = try await client.ping()
            phase = .ready(Library(server: SubsonicMusicServer(client: client, serverName: login.serverName)))
            syncWatch()
        } catch PlexError.unauthorized {
            await forget(.subsonic)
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
            accountsVersion += 1
        }
        UserDefaults.standard.set("jellyfin", forKey: Keys.activeServer)
        phase = .connecting(serverName: login.serverName)
        let client = JellyfinClient(baseURL: login.url, deviceID: clientInfo.identifier)
        do {
            _ = try await client.publicInfo()
            let server = JellyfinMusicServer(client: client, session: login.session, serverID: login.serverID,
                                             serverName: login.serverName, library: login.library)
            phase = .ready(Library(server: server))
            syncWatch()
        } catch {
            failOrGoOffline(error)
        }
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
