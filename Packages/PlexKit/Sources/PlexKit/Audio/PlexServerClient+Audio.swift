#if !os(watchOS)
import AudioToolbox
import Foundation

extension PlexServerClient {
    /// How to open `track` for `AudioEnginePlayer`:
    /// - a download plays from its file;
    /// - the original file streams by byte ranges (exact seeks, nothing converted);
    /// - a lower quality, or a file nothing here can read, is a server transcode to MP3,
    ///   restarted at the seek position when seeking.
    public func audioSource(for track: PlexMetadata, quality: PlaybackQuality, localFile: URL?)
        -> @Sendable () async throws -> any AudioTrackSource {
        if let localFile { return AudioSources.file(localFile) }
        let bitrate = quality.bitrate ?? 320
        let server = self
        let converted: @Sendable () async throws -> any AudioTrackSource = {
            // One transcode session per stream: a seek ends the previous one, and so does
            // dropping the track (the sessions object goes with the source).
            let sessions = TranscodeSessions(server: server)
            return ProgressiveTrackSource.plexTranscode(session: server.http.session) { offset in
                server.transcodedStreamURL(for: track, bitrate: bitrate, protocol: .http,
                                           sessionID: sessions.next(), offset: offset)
            } prepare: { url in
                await server.prepareTranscode(url)
            }
        }
        guard quality.bitrate == nil, let url = directStreamURL(for: track) else { return converted }
        return AudioSources.original(track, url: url, session: http.session,
                                     lossless: { server.tailoredSource(for: track, sampleRate: $0) }, converted: converted)
    }

    /// `track` converted by the server to a FLAC at `sampleRate`. Its bit depth stays: Plex
    /// takes no limit for that.
    func tailoredSource(for track: PlexMetadata, sampleRate: Int) -> @Sendable () async throws -> any AudioTrackSource {
        let server = self
        return {
            let sessions = TranscodeSessions(server: server)
            return try await ProgressiveTrackSource.flacTranscode(session: server.http.session, sampleRate: sampleRate) { offset in
                server.flacStreamURL(for: track, sampleRate: sampleRate, sessionID: sessions.next(), offset: offset)
            } prepare: { url in
                await server.prepareTranscode(url)
            }
        }
    }
}
#endif

#if !os(watchOS)
/// The transcode sessions one track opens, one at a time.
final class TranscodeSessions: @unchecked Sendable {
    private let server: PlexServerClient
    private let lock = NSLock()
    private var current: String?

    init(server: PlexServerClient) { self.server = server }

    /// A new session ID, ending the previous session.
    func next() -> String {
        let id = UUID().uuidString
        let previous = lock.withLock { () -> String? in
            defer { current = id }
            return current
        }
        if let previous { stop(previous) }
        return id
    }

    deinit {
        if let current { stop(current) }
    }

    private func stop(_ id: String) {
        let server = server
        Task.detached { await server.stopTranscode(session: id) }
    }
}

/// Openers that need no server.
public enum AudioSources {
    /// A downloaded file: FLAC through our reader (exact seeks), anything else through
    /// the system.
    public static func file(_ url: URL) -> @Sendable () async throws -> any AudioTrackSource {
        {
            if let source = try? await FLACTrackSource(FileByteSource(url: url)) { return source }
            return try FileTrackSource(url: url)
        }
    }
}
#endif
