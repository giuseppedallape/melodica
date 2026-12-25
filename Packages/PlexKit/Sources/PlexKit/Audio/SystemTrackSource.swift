#if !os(watchOS)
import AudioToolbox
import AVFoundation
import Synchronization

/// A file in any format the system reads (ALAC, WAV, AIFF, MP3, AAC…), decoded as its bytes
/// are read from wherever it is, with exact seeking.
///
/// The system's reader asks for bytes and waits for them, so it has a thread of its own:
/// waiting on one of Swift's would hold up everything else.
public actor SystemTrackSource: AudioTrackSource {
    private let queue: DispatchSerialQueue
    private let bytes: BlockingBytes
    private let file: Opened
    private let output: AVAudioFormat

    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// `container`: the file's extension or the like, a hint for formats that don't start
    /// with their name. Throws `Unreadable` when the system can't read what's in there.
    public init(_ source: ByteSource, container: String? = nil) async throws {
        let bytes = BlockingBytes(source, size: try await source.length())
        let queue = DispatchSerialQueue(label: "orfea.system-track", qos: .userInitiated)
        file = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { continuation.resume(with: Result { try Opened(bytes, hint: Self.fileType(container)) }) }
            }
        } onCancel: { bytes.cancel() }
        self.queue = queue
        self.bytes = bytes
        output = file.format
    }

    public struct Unreadable: Error {
        public let status: OSStatus
    }

    public var format: AVAudioFormat { output }

    public func seek(to seconds: TimeInterval) async throws {
        try await waiting {
            ExtAudioFileSeek(file.reader, Int64((max(seconds, 0) * output.sampleRate).rounded()))
        }
    }

    public func next() async throws -> PCMChunk? {
        // About half a second per buffer.
        guard let buffer = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(output.sampleRate / 2)) else { return nil }
        let chunk = PCMChunk(buffer: buffer)
        try await waiting {
            var frames = chunk.buffer.frameCapacity
            chunk.buffer.frameLength = frames
            let status = ExtAudioFileRead(file.reader, &frames, chunk.buffer.mutableAudioBufferList)
            chunk.buffer.frameLength = frames
            return status
        }
        return chunk.frames > 0 ? chunk : nil
    }

    /// Runs one of the system's calls. When bytes couldn't be had it may well take that for
    /// the end of the file: what went wrong with them comes first.
    private func waiting(_ call: () -> OSStatus) async throws {
        try Task.checkCancellation()
        let bytes = bytes
        bytes.begin()
        let status = await withTaskCancellationHandler { call() } onCancel: { bytes.cancel() }
        if let failure = bytes.takeFailure() { throw failure }
        guard status == noErr else { throw Unreadable(status: status) }
    }

    /// The system's reader on the file. Only used on the queue.
    private final class Opened: @unchecked Sendable {
        private let bytes: BlockingBytes
        private let file: AudioFileID
        let reader: ExtAudioFileRef
        let format: AVAudioFormat

        init(_ bytes: BlockingBytes, hint: AudioFileTypeID) throws {
            func check(_ status: OSStatus) throws {
                if let failure = bytes.takeFailure() { throw failure }
                guard status == noErr else { throw Unreadable(status: status) }
            }
            var file: AudioFileID?
            try check(AudioFileOpenWithCallbacks(Unmanaged.passUnretained(bytes).toOpaque(), { client, position, count, buffer, actual in
                Unmanaged<BlockingBytes>.fromOpaque(client).takeUnretainedValue().read(position, Int(count), into: buffer, actual)
            }, nil, { client in
                Unmanaged<BlockingBytes>.fromOpaque(client).takeUnretainedValue().size
            }, nil, hint, &file))
            guard let file else { throw Unreadable(status: kAudioFileUnspecifiedError) }
            var reader: ExtAudioFileRef?
            do {
                try check(ExtAudioFileWrapAudioFileID(file, false, &reader))
                guard let reader else { throw Unreadable(status: kAudioFileUnspecifiedError) }
                var stored = AudioStreamBasicDescription()
                var size = UInt32(MemoryLayout.size(ofValue: stored))
                try check(ExtAudioFileGetProperty(reader, kExtAudioFileProperty_FileDataFormat, &size, &stored))
                // It reads FLAC in an Ogg file badly: it stops early, and seeks to the wrong place.
                var container: AudioFileTypeID = 0
                size = UInt32(MemoryLayout.size(ofValue: container))
                try check(AudioFileGetProperty(file, kAudioFilePropertyFileFormat, &size, &container))
                guard stored.mFormatID != kAudioFormatFLAC || container == kAudioFileFLACType else {
                    throw Unreadable(status: kAudioFileUnsupportedDataFormatError)
                }
                // More than two channels need a layout: the server mixes those down.
                guard stored.mSampleRate > 0, (1...2).contains(stored.mChannelsPerFrame),
                      let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: stored.mSampleRate,
                                                 channels: stored.mChannelsPerFrame, interleaved: false)
                else { throw Unreadable(status: kAudioFileUnsupportedDataFormatError) }
                try check(ExtAudioFileSetProperty(reader, kExtAudioFileProperty_ClientDataFormat,
                                                  UInt32(MemoryLayout<AudioStreamBasicDescription>.size), format.streamDescription))
                self.bytes = bytes
                self.file = file
                self.reader = reader
                self.format = format
            } catch {
                if let reader { ExtAudioFileDispose(reader) }
                AudioFileClose(file)
                throw error
            }
        }

        deinit {
            ExtAudioFileDispose(reader)
            AudioFileClose(file)
        }
    }

    private static func fileType(_ container: String?) -> AudioFileTypeID {
        switch container?.lowercased() {
        case "mp3": kAudioFileMP3Type
        case "m4a", "m4b": kAudioFileM4AType
        case "mp4": kAudioFileMPEG4Type
        case "aac", "adts": kAudioFileAAC_ADTSType
        case "wav": kAudioFileWAVEType
        case "aif", "aiff": kAudioFileAIFFType
        case "aifc": kAudioFileAIFCType
        case "caf": kAudioFileCAFType
        case "flac": kAudioFileFLACType
        default: 0
        }
    }
}

/// A `ByteSource` for code that waits for its bytes.
private final class BlockingBytes: Sendable {
    private struct State {
        var failure: Error?
        /// The read going on, to let go of when nobody wants the audio any more.
        var waiting: Answer?
        var isCancelled = false
    }

    /// One read's result; the first to come counts.
    private final class Answer: Sendable {
        private let result = Mutex<Result<Data, Error>?>(nil)
        private let ready = DispatchSemaphore(value: 0)

        func give(_ new: Result<Data, Error>) {
            let isFirst = result.withLock { result in
                guard result == nil else { return false }
                result = new
                return true
            }
            if isFirst { ready.signal() }
        }

        func wait() -> Result<Data, Error> {
            ready.wait()
            return result.withLock { $0 } ?? .failure(CancellationError())
        }
    }

    let size: Int64
    private let source: ByteSource
    private let state = Mutex(State())

    init(_ source: ByteSource, size: Int64) {
        self.source = source
        self.size = size
    }

    /// Before each of the system's calls: an earlier one's cancellation is over.
    func begin() {
        state.withLock { $0.isCancelled = false }
    }

    func cancel() {
        let answer = state.withLock { state in
            state.isCancelled = true
            return state.waiting
        }
        answer?.give(.failure(CancellationError()))
    }

    func takeFailure() -> Error? {
        state.withLock { state in
            defer { state.failure = nil }
            return state.failure
        }
    }

    func read(_ position: Int64, _ count: Int, into buffer: UnsafeMutableRawPointer, _ actual: UnsafeMutablePointer<UInt32>) -> OSStatus {
        actual.pointee = 0
        guard position < size, count > 0 else { return position < size ? noErr : kAudioFileEndOfFileError }
        let answer = Answer()
        let isCancelled = state.withLock { state in
            state.waiting = answer
            return state.isCancelled
        }
        if isCancelled { answer.give(.failure(CancellationError())) }
        defer { state.withLock { $0.waiting = nil } }
        let source = source, range = position..<min(position + Int64(count), size)
        let task = Task.detached(priority: .userInitiated) {
            do { answer.give(.success(try await source.read(range))) } catch { answer.give(.failure(error)) }
            // What comes next, while this is decoded.
            if let http = source as? HTTPByteSource {
                await http.prefetch(range.upperBound..<range.upperBound + 2 * HTTPByteSource.chunkSize)
            }
        }
        switch answer.wait() {
        case .success(let data):
            data.copyBytes(to: UnsafeMutableRawBufferPointer(start: buffer, count: count))
            actual.pointee = UInt32(data.count)
            return noErr
        case .failure(let error):
            task.cancel()
            state.withLock { $0.failure = error }
            return kAudioFileUnspecifiedError
        }
    }
}

extension AudioSources {
    /// The file as it is on the server: FLAC through our reader, anything else through the
    /// system. What the system can't read, the server converts: to FLAC when nothing would
    /// be lost and it's able to (`lossless`), or else with `converted`.
    static func original(_ track: PlexMetadata, url: URL, session: URLSession,
                         lossless: @escaping @Sendable (Int) -> (@Sendable () async throws -> any AudioTrackSource)?,
                         converted: @escaping @Sendable () async throws -> any AudioTrackSource)
        -> @Sendable () async throws -> any AudioTrackSource {
        let container = (track.primaryPart?.container ?? track.media?.first?.container)?.lowercased()
        let codec = (track.media?.first?.audioCodec ?? container)?.lowercased()
        let quality = track.audioQuality
        return {
            let bytes = HTTPByteSource(url: url, session: session)
            if codec == "flac", container == nil || container == "flac" { return try await FLACTrackSource(bytes) }
            do {
                return try await SystemTrackSource(bytes, container: container)
            } catch is SystemTrackSource.Unreadable {
                if let quality, quality.isLossless, let rate = quality.sampleRate,
                   let open = lossless(rate), let source = try? await open() { return source }
                return try await converted()
            }
        }
    }
}
#endif
