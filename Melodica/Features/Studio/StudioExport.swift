import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
#if os(iOS)
import Photos
#endif

/// A finished picture, drawn at full size only when something asks for the file.
struct StudioPicture: Transferable {
    let art: StudioArt
    let format: StudioFormat

    var fileName: String {
        let name = [art.content.title, art.content.subtitle].filter { !$0.isEmpty }.joined(separator: " - ")
        return name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in
            try await picture.png()
        }
        .suggestedFileName { $0.fileName + ".png" }
    }

    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: art.frame(width: format.size.width, height: format.size.height))
        renderer.scale = format.scale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
}

#if os(iOS)
/// Adds to the library without being able to read it.
enum PhotoSaver {
    nonisolated static func save(_ data: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            return true
        } catch {
            return false
        }
    }
}
#else
/// What the Save panel writes.
struct PNGFile: FileDocument {
    static let readableContentTypes: [UTType] = [.png]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

enum Desktop {
    /// Puts the picture on the screen the app is on. macOS keeps reading the file, so it
    /// stays in the app's folder; the one before it goes.
    static func set(_ data: Data) -> Bool {
        guard let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { return false }
        let folder = URL.applicationSupportDirectory.appending(path: "Wallpapers", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "Melodica \(Int(Date.now.timeIntervalSince1970)).png")
            try data.write(to: file)
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [:])
            // Other screens may still show an older one: only what no screen uses goes.
            let used = Set(NSScreen.screens.compactMap { NSWorkspace.shared.desktopImageURL(for: $0)?.lastPathComponent } + [file.lastPathComponent])
            for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where !used.contains(old.lastPathComponent) {
                try? FileManager.default.removeItem(at: old)
            }
            return true
        } catch {
            return false
        }
    }
}
#endif
