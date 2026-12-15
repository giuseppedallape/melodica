import Foundation
import PlexKit
import UIKit
import WidgetKit

/// Keeps the complications' snapshot (WatchWidgetSnapshot) in step with what plays,
/// on the Watch or on the iPhone.
enum ComplicationSync {
    /// After a stop the last song stays, paused, so the face can offer it again.
    static func share(_ track: PlexMetadata?, isPlaying: Bool, position: TimeInterval, onPhone: Bool) {
        let previous = WatchWidgetSnapshot.read()
        guard let track else {
            guard var snapshot = previous, snapshot.isPlaying else { return }
            snapshot.isPlaying = false
            snapshot.writtenAt = .now
            snapshot.write()
            reload()
            return
        }
        let sameCover = previous?.albumID == track.parentRatingKey && track.parentRatingKey != nil
        var snapshot = WatchWidgetSnapshot(
            title: track.title, artist: track.artistName, albumTitle: track.parentTitle, albumID: track.parentRatingKey,
            isPlaying: isPlaying, position: position, duration: track.durationSeconds, writtenAt: .now,
            artworkFile: sameCover ? previous?.artworkFile : nil
        )
        snapshot.onPhone = onPhone
        guard snapshot.differs(from: previous) else { return }
        snapshot.write()
        reload()
    }

    /// The cover, once loaded.
    static func shareArtwork(_ image: UIImage, path: String, for track: PlexMetadata) {
        guard var snapshot = WatchWidgetSnapshot.read(), snapshot.albumID == track.parentRatingKey,
              snapshot.title == track.title, snapshot.artworkFile == nil,
              let file = WatchWidgetSnapshot.saveArtwork(image, key: path) else { return }
        snapshot.artworkFile = file
        snapshot.write()
        reload()
    }

    static func reload() {
        WidgetCenter.shared.reloadTimelines(ofKind: WatchWidgetSnapshot.widgetKind)
    }
}

private extension WatchWidgetSnapshot {
    /// Worth a reload: another song, play/pause, the device, or the position off by more
    /// than a couple of seconds from where the bar would be.
    func differs(from other: WatchWidgetSnapshot?) -> Bool {
        guard let other else { return true }
        if title != other.title || albumID != other.albumID || isPlaying != other.isPlaying || onPhone != other.onPhone {
            return true
        }
        let expected = other.position + (other.isPlaying ? writtenAt.timeIntervalSince(other.writtenAt) : 0)
        return abs(expected - position) > 2
    }
}
