#if !os(watchOS)
import AVFoundation

/// What to ask the server for so a file is no bigger than the output can use: the same
/// lossless audio, at a sample rate that gets there.
public enum OutputRate {
    /// The rate to have a file of `rate` converted to for an output that stops at `limit`;
    /// `nil`: the file as it is.
    ///
    /// Up to 48 kHz a file is never converted: there'd be next to nothing to save.
    public static func target(for rate: Int, limit: Int?) -> Int? {
        guard let limit, rate > 48_000, rate > limit else { return nil }
        let possible = [176_400, 192_000, 88_200, 96_000, 44_100, 48_000].filter { $0 <= max(limit, 44_100) && $0 < rate }
        // Half or a quarter of the file's own when there is one: 88.2 to 44.1, 96 to 48.
        return possible.filter { rate % $0 == 0 }.max() ?? possible.max()
    }
}

extension AudioOutput.Kind {
    /// The highest rate that gets through, where it's always the same. Bluetooth compresses
    /// at most this, AirPlay and CarPlay carry it, the device's speakers work at it. A cable
    /// or a USB device has its own.
    public var maximumSampleRate: Int? {
        switch self {
        case .bluetooth, .builtIn, .airPlay, .carPlay, .hdmi: 48_000
        case .wired, .usb, .other: nil
        }
    }
}

/// A download read while it arrives, kept in a file: a lossless song is too much to hold
/// in memory, and leaving it on the network until needed would let the server give up.
actor SpooledDownload {
    private let handle: FileHandle
    private var written: UInt64 = 0
    private var taken: UInt64 = 0
    private var isFinished = false
    private var failure: Error?

    init() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: url)
        handle = try FileHandle(forUpdating: url)
        // Only the handle needs it: gone from the disk with it, whatever happens to the app.
        try FileManager.default.removeItem(at: url)
    }

    func append(_ data: Data) throws {
        try handle.seek(toOffset: written)
        try handle.write(contentsOf: data)
        written += UInt64(data.count)
    }

    func finish(_ error: Error? = nil) {
        isFinished = true
        failure = error
    }

    /// The next bytes, waiting for them; `nil` at the end.
    func next() async throws -> Data? {
        while taken == written {
            if let failure { throw failure }
            if isFinished { return nil }
            try await Task.sleep(for: .milliseconds(20))
        }
        try handle.seek(toOffset: taken)
        let data = try handle.read(upToCount: 64 * 1024) ?? Data()
        taken += UInt64(data.count)
        return data
    }

    /// A response's bytes as a stream; the download stops when nobody reads it any more.
    static func stream(_ bytes: URLSession.AsyncBytes) throws -> AsyncThrowingStream<Data, Error> {
        let spool = try SpooledDownload()
        let download = Task {
            do {
                var chunk = Data()
                chunk.reserveCapacity(64 * 1024)
                for try await byte in bytes {
                    chunk.append(byte)
                    if chunk.count >= 64 * 1024 {
                        try await spool.append(chunk)
                        chunk.removeAll(keepingCapacity: true)
                    }
                }
                try await spool.append(chunk)
                await spool.finish()
            } catch {
                await spool.finish(error)
            }
        }
        let reader = Reader(spool: spool, download: download)
        return AsyncThrowingStream { try await reader.spool.next() }
    }

    /// Lives as long as the stream does.
    private final class Reader: Sendable {
        let spool: SpooledDownload
        private let download: Task<Void, Never>

        init(spool: SpooledDownload, download: Task<Void, Never>) {
            self.spool = spool
            self.download = download
        }

        deinit { download.cancel() }
    }
}

extension ProgressiveTrackSource {
    /// A FLAC the server converts to `sampleRate`, started at the offset asked for. Throws
    /// when what comes isn't that: servers send something else rather than refuse.
    static func flacTranscode(session: URLSession, sampleRate: Int, url: @escaping @Sendable (TimeInterval) async throws -> URL?,
                              prepare: @escaping @Sendable (URL) async -> Void) async throws -> ProgressiveTrackSource {
        let source = ProgressiveTrackSource(fileType: kAudioFileFLACType) { offset in
            guard let url = try await url(offset) else { throw URLError(.badURL) }
            await prepare(url)
            let (bytes, response) = try await session.bytes(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw ByteSourceError.http(status: http.statusCode)
            }
            return try SpooledDownload.stream(bytes)
        }
        guard let format = try await source.openedFormat(), Int(format.sampleRate) == sampleRate else {
            throw URLError(.cannotDecodeContentData)
        }
        return source
    }
}
#endif
