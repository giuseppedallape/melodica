import Foundation
import PlexKit

/// The iPhone side of the iPhone ↔ Watch link.
///
/// Sends the Plex account to the Watch (so it never signs in on its own), forwards
/// "Download to Apple Watch" requests, and keeps what the Watch reports it has.
@Observable
final class WatchLink {
    /// A Watch is paired and has Melodica installed.
    private(set) var isAvailable = false
    private(set) var downloaded: Set<String> = []
    private(set) var downloadedAlbums: Set<String> = []
    private(set) var pending: Set<String> = []
    private(set) var bytes: Int64 = 0

    func hasDownloads(for item: PlexMetadata) -> Bool {
        switch item.kind {
        case .track: downloaded.contains(item.ratingKey) || pending.contains(item.ratingKey)
        case .album: downloadedAlbums.contains(item.ratingKey)
        default: false
        }
    }

    /// Carries out the Watch's remote commands (AppServices), answering with the state.
    @ObservationIgnored var remoteHandler: ((RemoteCommand) async -> WatchRemoteMessage)?

    #if os(iOS)
    @ObservationIgnored private var delegate: PhoneSessionDelegate?
    /// Last account sent; re-sent once the session activates.
    @ObservationIgnored private var credentials: [String: String] = [:]
    @ObservationIgnored private var isActivated = false

    /// Called at launch, before any window: the Watch can wake the app in the background
    /// with a command, which only arrives once the session is active.
    func activate() {
        guard WCSession.isSupported(), !isActivated else { return }
        isActivated = true
        let delegate = PhoneSessionDelegate(onEvent: { @Sendable [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }, onCommand: { @Sendable [weak self] command, reply in
            Task { @MainActor in
                let answer = await self?.remoteHandler?(command) ?? .failure(.noLibrary)
                reply.send(answer)
            }
        })
        self.delegate = delegate
        WCSession.default.delegate = delegate
        WCSession.default.activate()
    }

    /// The server the iPhone has open: Plex (its account token and server), or a Jellyfin
    /// or Subsonic `session`. No token and no session tells the Watch the iPhone signed out.
    func sendCredentials(token: String?, serverID: String?, session: RemoteServerSession? = nil) {
        let json = session.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
        credentials = [WatchSync.token: token ?? "", WatchSync.serverID: serverID ?? "", WatchSync.session: json ?? ""]
        pushCredentials()
    }

    /// The iPhone's player changed: tell the Watch, if its app is open to hear it.
    func sendRemoteState(_ state: RemotePlaybackState) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable,
              let data = WatchRemoteMessage.state(state).encoded() else { return }
        session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
    }

    func download(_ keys: [String]) {
        guard isAvailable, !keys.isEmpty else { return }
        WCSession.default.transferUserInfo([WatchSync.download: keys])
        pending.formUnion(keys)
    }

    func remove(_ keys: [String]) {
        guard isAvailable, !keys.isEmpty else { return }
        WCSession.default.transferUserInfo([WatchSync.remove: keys])
        downloaded.subtract(keys)
        pending.subtract(keys)
    }

    private func pushCredentials() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              !credentials.isEmpty else { return }
        try? session.updateApplicationContext(credentials)
    }

    private func handle(_ event: PhoneSessionDelegate.Event) {
        switch event {
        case let .state(available):
            isAvailable = available
            pushCredentials()
        case let .status(status):
            downloaded = Set(status.downloaded)
            downloadedAlbums = Set(status.albums)
            pending = Set(status.pending)
            bytes = status.bytes
        case let .played(plays, server):
            Task { await LocalPlayHistory.shared.record(plays, server: server) }
        }
    }
    #else
    // No Watch on the Mac.
    func activate() {}
    func sendCredentials(token: String?, serverID: String?, session: RemoteServerSession? = nil) {}
    func sendRemoteState(_ state: RemotePlaybackState) {}
    func download(_ keys: [String]) {}
    func remove(_ keys: [String]) {}
    #endif
}

#if os(iOS)
import WatchConnectivity

/// WatchConnectivity calls back on its own queue: unpack here, pass Sendable values on.
nonisolated final class PhoneSessionDelegate: NSObject, WCSessionDelegate, Sendable {
    struct Status: Sendable {
        let downloaded: [String]
        let albums: [String]
        let pending: [String]
        let bytes: Int64
    }

    enum Event: Sendable {
        case state(available: Bool)
        case status(Status)
        case played([LocalPlay], server: String)
    }

    /// Answers a Watch command, once, with a `WatchRemoteMessage`.
    struct Reply: @unchecked Sendable {
        let handler: (Data) -> Void
        func send(_ message: WatchRemoteMessage) {
            handler(message.encoded() ?? Data())
        }
    }

    private let onEvent: @Sendable (Event) -> Void
    private let onCommand: @Sendable (RemoteCommand, Reply) -> Void

    init(onEvent: @escaping @Sendable (Event) -> Void, onCommand: @escaping @Sendable (RemoteCommand, Reply) -> Void) {
        self.onEvent = onEvent
        self.onCommand = onCommand
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void) {
        guard case .command(let command) = WatchRemoteMessage.decode(messageData) else {
            replyHandler(Data())
            return
        }
        onCommand(command, Reply(handler: replyHandler))
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        report(session)
        deliver(session.receivedApplicationContext)
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        report(session)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Switched to another Watch: start talking to the new one.
        session.activate()
    }

    private func report(_ session: WCSession) {
        onEvent(.state(available: session.activationState == .activated && session.isPaired && session.isWatchAppInstalled))
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchSync.played] as? Data, let server = userInfo[WatchSync.playedServer] as? String,
              let plays = try? JSONDecoder().decode([LocalPlay].self, from: data) else { return }
        onEvent(.played(plays, server: server))
    }

    private func deliver(_ context: [String: Any]) {
        guard let downloaded = context[WatchSync.downloaded] as? [String] else { return }
        onEvent(.status(Status(
            downloaded: downloaded,
            albums: context[WatchSync.downloadedAlbums] as? [String] ?? [],
            pending: context[WatchSync.pending] as? [String] ?? [],
            bytes: (context[WatchSync.bytes] as? NSNumber)?.int64Value ?? 0
        )))
    }
}
#endif
