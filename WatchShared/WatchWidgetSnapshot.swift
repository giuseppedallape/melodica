import Foundation
import UIKit

/// What the watch face shows: the song playing on the Watch, or the last one heard.
///
/// Written by the Watch app (WatchPlayer) into the App Group, read by the complications
/// (MelodicaWatchWidgets). The cover sits next to it as a small JPEG.
nonisolated struct WatchWidgetSnapshot: Codable, Sendable, Equatable {
    var title: String
    var artist: String?
    var albumTitle: String?
    var albumID: String?
    var isPlaying: Bool
    /// Where the song was when this was written, and when.
    var position: TimeInterval
    var duration: TimeInterval?
    var writtenAt: Date
    /// The cover's file in the App Group (nil until it's loaded).
    var artworkFile: String?
    /// Playing on the iPhone, with the Watch as its remote.
    var onPhone: Bool? = nil

    static let group = "group.dev.melodica.Melodica"
    static let widgetKind = "dev.melodica.watch.complication"

    /// melodica://watch/nowplaying and melodica://watch/album/<id>, opened by a tap.
    static let nowPlayingURL = URL(string: "melodica://watch/nowplaying")!
    static func albumURL(_ id: String) -> URL? {
        var components = URLComponents()
        components.scheme = "melodica"
        components.host = "watch"
        components.path = "/album/\(id)"
        return components.url
    }

    /// The span the song plays over, for a progress bar that moves on its own.
    var playingInterval: ClosedRange<Date>? {
        guard isPlaying, let duration, duration > 0 else { return nil }
        let start = writtenAt.addingTimeInterval(-position)
        return start...start.addingTimeInterval(duration)
    }

    var fraction: Double {
        guard let duration, duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    // MARK: Storage

    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "WatchWidget", directoryHint: .isDirectory)
    }

    private static var file: URL? { folder?.appending(path: "snapshot.json") }

    static func read() -> WatchWidgetSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WatchWidgetSnapshot.self, from: data)
    }

    func write() {
        guard let folder = Self.folder, let file = Self.file, let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    static func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// The cover, small enough for a complication.
    var artwork: UIImage? {
        guard let artworkFile, let url = Self.folder?.appending(path: artworkFile) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Saves a cover (scaled down) and returns its file name; older covers are removed.
    static func saveArtwork(_ image: UIImage, key: String) -> String? {
        guard let folder else { return nil }
        let name = "cover-\(abs(key.hashValue)).jpg"
        let side = 120
        guard let cgImage = image.cgImage,
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let scaled = context.makeImage(),
              let data = UIImage(cgImage: scaled).jpegData(compressionQuality: 0.8) else { return nil }
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for old in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix("cover-") && old != name {
            try? manager.removeItem(at: folder.appending(path: old))
        }
        try? data.write(to: folder.appending(path: name), options: .atomic)
        return name
    }
}
