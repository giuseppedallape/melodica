import SwiftUI
import CryptoKit
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}

/// Artwork, kept twice: decoded in memory, so covers already seen show instantly, and
/// as files on disk, so the next launch shows them without asking the server.
final class ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSURL, PlatformImage>()
    private var inFlight: [URL: Task<PlatformImage?, Never>] = [:]
    /// The sharpest copy seen of each artwork path, whatever its size: a page opening
    /// on a cover already shown small starts from it while the large one loads.
    private let byPath = NSCache<NSString, Sized>()
    private let disk = DiskImageStore()
    /// Covers come in bursts (a whole shelf at once): more at a time than the default.
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpMaximumConnectionsPerHost = 10
        configuration.urlCache = nil // the disk store is the cache
        return URLSession(configuration: configuration)
    }()

    private final class Sized {
        let image: PlatformImage
        let pixels: CGFloat
        init(_ image: PlatformImage, pixels: CGFloat) {
            self.image = image
            self.pixels = pixels
        }
    }

    private init() {
        cache.countLimit = 1500
        cache.totalCostLimit = 200 * 1024 * 1024
        byPath.countLimit = 1500
        Task.detached(priority: .background) { [disk] in disk.trim() }
    }

    func cached(_ url: URL) -> PlatformImage? {
        cache.object(forKey: url as NSURL)
    }

    func anySize(for path: String?) -> PlatformImage? {
        guard let path else { return nil }
        return byPath.object(forKey: path as NSString)?.image
    }

    func remember(_ image: PlatformImage, for path: String?) {
        guard let path else { return }
        let pixels = Self.pixels(of: image)
        if let known = byPath.object(forKey: path as NSString), known.pixels >= pixels { return }
        byPath.setObject(Sized(image, pixels: pixels), forKey: path as NSString)
    }

    /// Loads once per URL (concurrent requests share one load): from disk if it was
    /// ever downloaded, otherwise from the server, then saved.
    func image(for url: URL) async -> PlatformImage? {
        if let cached = cached(url) { return cached }
        if let running = inFlight[url] { return await running.value }

        let key = DiskImageStore.key(for: url)
        let task = Task { [disk, session] () -> PlatformImage? in
            if let data = await disk.data(for: key), let image = await Self.decode(data) {
                return image
            }
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode ?? 200 == 200,
                  let image = await Self.decode(data)
            else { return nil }
            Task.detached(priority: .utility) { disk.store(data, for: key) }
            return image
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image { store(image, for: url) }
        return image
    }

    /// Fetches covers ahead of time (the shelves about to be shown), without waiting.
    func prefetch(_ urls: [URL]) {
        for url in urls where cached(url) == nil && inFlight[url] == nil {
            Task(priority: .utility) { _ = await image(for: url) }
        }
    }

    /// A local image file (covers saved with downloads), cached like remote ones.
    func image(contentsOf file: URL) async -> PlatformImage? {
        if let cached = cached(file) { return cached }
        guard let data = try? Data(contentsOf: file), let image = await Self.decode(data) else { return nil }
        store(image, for: file)
        return image
    }

    private func store(_ image: PlatformImage, for url: URL) {
        let pixels = Int(Self.pixels(of: image))
        cache.setObject(image, forKey: url as NSURL, cost: pixels * pixels * 4)
    }

    private static func pixels(of image: PlatformImage) -> CGFloat {
        #if canImport(UIKit)
        image.size.width * image.scale
        #else
        image.size.width
        #endif
    }

    /// Decodes off the main thread so scrolling stays smooth.
    @concurrent
    nonisolated private static func decode(_ data: Data) async -> PlatformImage? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        return await image.byPreparingForDisplay() ?? image
        #else
        return NSImage(data: data)
        #endif
    }
}

/// Downloaded artwork as files in Caches, named after the image and its size, not the
/// server address or token: the same cover is found again on another network.
nonisolated final class DiskImageStore: Sendable {
    /// Room for a large library's covers at a couple of sizes.
    private let limit = 600 * 1024 * 1024
    private let folder: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appending(path: "Artwork", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// The artwork path and width from a photo-transcoder URL; the whole URL otherwise.
    static func key(for url: URL) -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let path = items.first(where: { $0.name == "url" })?.value else { return url.absoluteString }
        let width = items.first(where: { $0.name == "width" })?.value ?? ""
        return width + "@" + path
    }

    @concurrent
    func data(for key: String) async -> Data? {
        let file = file(for: key)
        guard let data = try? Data(contentsOf: file) else { return nil }
        // Recently used: the last to go when the folder is trimmed.
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
        return data
    }

    func store(_ data: Data, for key: String) {
        try? data.write(to: file(for: key), options: .atomic)
    }

    /// Deletes the least recently used files beyond the limit.
    func trim() {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .totalFileAllocatedSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        let entries = files.compactMap { file -> (URL, Date, Int)? in
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            return (file, values.contentModificationDate ?? .distantPast, values.totalFileAllocatedSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        guard total > limit else { return }
        for (file, _, size) in entries.sorted(by: { $0.1 < $1.1 }) where total > limit {
            try? FileManager.default.removeItem(at: file)
            total -= size
        }
    }

    private func file(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: digest)
    }
}
