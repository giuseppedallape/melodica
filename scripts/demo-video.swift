// Turns Simulator recordings into clean clips. Used by record-demo.sh:
//
//   demo-video trim <in> <out> <start> <seconds> <width> <height>
//   demo-video join <out> <fade> <clip>…
//   demo-video info <clip>…
//
// simctl writes a frame only when the screen changes, at the screen's own size. App Store
// Connect wants a steady 30 fps, 886 × 1920 for the 6.9" iPhone, H.264, and a stereo
// track (silent here: the Simulator's sound isn't recorded).
import AVFoundation
import CoreImage

let fps: Int32 = 30

struct Failure: Error, CustomStringConvertible { let description: String }

/// Reads a movie forward, holding each picture until the next one is due.
final class Clip {
    let duration: Double
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private var current: CVPixelBuffer?
    private var next: (time: Double, buffer: CVPixelBuffer)?
    private let origin: Double

    init(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure(description: "No video in \(url.path)") }
        duration = try await asset.load(.duration).seconds
        origin = try await track.load(.timeRange).start.seconds
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure(description: "Can't read \(url.path)") }
        advance()
        current = next?.buffer
    }

    private func advance() {
        next = nil
        while let sample = output.copyNextSampleBuffer() {
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            next = (CMSampleBufferGetPresentationTimeStamp(sample).seconds - origin, buffer)
            return
        }
    }

    func picture(at time: Double) -> CIImage? {
        while let upcoming = next, upcoming.time <= time + 0.0005 {
            current = upcoming.buffer
            advance()
        }
        return current.map { CIImage(cvPixelBuffer: $0, options: [.colorSpace: NSNull()]) }
    }
}

func write(to url: URL, width: Int, height: Int, frames: Int, picture: @escaping (Int) throws -> CIImage?) async throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        // As simctl tags its movies: the app's own colours, unchanged.
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
        AVVideoCompressionPropertiesKey: [
            // App Store Connect's own range is 10–12 Mbps; the full-size masters get more.
            AVVideoAverageBitRateKey: width > 1000 ? 24_000_000 : 11_000_000,
            AVVideoProfileLevelKey: width > 1000 ? AVVideoProfileLevelH264HighAutoLevel : AVVideoProfileLevelH264High40,
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: fps,
        ],
    ])
    video.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ])
    let rate = 44_100
    let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000,
    ])
    audio.expectsMediaDataInRealTime = false
    writer.add(video)
    writer.add(audio)
    guard writer.startWriting() else { throw writer.error ?? Failure(description: "Can't write \(url.path)") }
    writer.startSession(atSourceTime: .zero)

    let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    let samplesPerFrame = rate / Int(fps)

    // Each on its own queue, when the writer asks: fed in turns, they'd wait for each other.
    try await feed(video, count: frames) { frame in
        guard let image = try picture(frame), let pool = adaptor.pixelBufferPool else { throw Failure(description: "No picture for frame \(frame)") }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { throw Failure(description: "Out of memory") }
        context.render(image, to: buffer, bounds: bounds, colorSpace: nil)
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)) else {
            throw writer.error ?? Failure(description: "Frame \(frame) refused")
        }
    } and: { () in
        try await feed(audio, count: frames) { frame in
            audio.append(try silence(samples: samplesPerFrame, at: frame * samplesPerFrame, rate: rate))
        }
    }
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: fps))
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Failure(description: "Couldn't finish \(url.path)") }
}

/// Calls `append` for 0..<count as `input` asks for more, while `other` runs alongside.
func feed(_ input: AVAssetWriterInput, count: Int, append: @escaping (Int) throws -> Void, and other: () async throws -> Void = {}) async throws {
    let (results, finish) = AsyncStream.makeStream(of: Error?.self)
    var index = 0
    input.requestMediaDataWhenReady(on: DispatchQueue(label: "demo-video.\(input.mediaType.rawValue)")) {
        do {
            while input.isReadyForMoreMediaData {
                guard index < count else {
                    input.markAsFinished()
                    finish.yield(nil)
                    return finish.finish()
                }
                try autoreleasepool { try append(index) }
                index += 1
            }
        } catch {
            input.markAsFinished()
            finish.yield(error)
            finish.finish()
        }
    }
    try await other()
    for await error in results { if let error { throw error } }
}

func silence(samples: Int, at position: Int, rate: Int) throws -> CMSampleBuffer {
    var format = AudioStreamBasicDescription(
        mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    var description: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                   magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
    let size = samples * 4
    var block: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil,
                                       customBlockSource: nil, offsetToData: 0, dataLength: size,
                                       flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
    guard let block, let description else { throw Failure(description: "No audio buffer") }
    CMBlockBufferFillDataBytes(with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: size)
    var sample: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: samples,
        presentationTimeStamp: CMTime(value: CMTimeValue(position), timescale: CMTimeScale(rate)),
        packetDescriptions: nil, sampleBufferOut: &sample)
    guard let sample else { throw Failure(description: "No audio sample") }
    return sample
}

/// Fills the frame, keeping the proportions (a hair is cut at the sides: 6.9" isn't
/// exactly 886 × 1920).
func fitted(_ image: CIImage, width: Int, height: Int) -> CIImage {
    let size = image.extent.size
    if Int(size.width) == width, Int(size.height) == height { return image }
    let scale = max(CGFloat(width) / size.width, CGFloat(height) / size.height)
    let scaled = image.clampedToExtent()
        .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
    return scaled.transformed(by: CGAffineTransform(
        translationX: (CGFloat(width) - size.width * scale) / 2, y: (CGFloat(height) - size.height * scale) / 2))
}

func trim(_ arguments: [String]) async throws {
    guard arguments.count == 6, let start = Double(arguments[2]), let seconds = Double(arguments[3]),
          let width = Int(arguments[4]), let height = Int(arguments[5]) else { throw Failure(description: "trim <in> <out> <start> <seconds> <width> <height>") }
    let clip = try await Clip(URL(filePath: arguments[0]))
    try await write(to: URL(filePath: arguments[1]), width: width, height: height, frames: Int((seconds * Double(fps)).rounded())) { frame in
        clip.picture(at: max(start, 0) + Double(frame) / Double(fps)).map { fitted($0, width: width, height: height) }
    }
}

func join(_ arguments: [String]) async throws {
    guard arguments.count >= 3, let fade = Double(arguments[1]) else { throw Failure(description: "join <out> <fade> <clip>…") }
    var clips: [Clip] = []
    for path in arguments.dropFirst(2) { clips.append(try await Clip(URL(filePath: path))) }
    let overlap = Int((fade * Double(fps)).rounded())
    let lengths = clips.map { Int(($0.duration * Double(fps)).rounded()) }
    var starts: [Int] = [], total = 0
    for length in lengths { starts.append(total); total += length - overlap }
    total += overlap
    guard let size = clips[0].picture(at: 0)?.extent.size else { throw Failure(description: "Empty clip") }
    try await write(to: URL(filePath: arguments[0]), width: Int(size.width), height: Int(size.height), frames: total) { frame in
        guard let index = starts.lastIndex(where: { $0 <= frame }) else { return nil }
        let local = frame - starts[index]
        guard let picture = clips[index].picture(at: Double(local) / Double(fps)) else { return nil }
        guard index > 0, local < overlap,
              let previous = clips[index - 1].picture(at: Double(frame - starts[index - 1]) / Double(fps)) else { return picture }
        return previous.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: picture, kCIInputTimeKey: Double(local + 1) / Double(overlap + 1),
        ])
    }
}

func info(_ paths: [String]) async throws {
    for path in paths {
        let asset = AVURLAsset(url: URL(filePath: path))
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { continue }
        let (size, rate) = try await track.load(.naturalSize, .nominalFrameRate)
        let seconds = try await asset.load(.duration).seconds
        let bytes = (try? URL(filePath: path).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        print(String(format: "%5.2f s  %4d × %d  %.0f fps  %5.1f MB  %@", seconds, Int(size.width), Int(size.height), rate, Double(bytes) / 1_000_000, path))
    }
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    switch arguments.first {
    case "trim": try await trim(Array(arguments.dropFirst()))
    case "join": try await join(Array(arguments.dropFirst()))
    case "info": try await info(Array(arguments.dropFirst()))
    default: throw Failure(description: "demo-video trim | join | info")
    }
} catch {
    FileHandle.standardError.write(Data("demo-video: \(error)\n".utf8))
    exit(1)
}
