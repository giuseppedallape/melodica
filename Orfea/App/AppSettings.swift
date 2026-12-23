import Foundation
import Network
import PlexKit
import SwiftUI

/// User preferences, persisted in UserDefaults. The home of everything customizable.
@Observable
final class AppSettings {
    var wifiQuality: PlaybackQuality {
        didSet { save(wifiQuality.rawValue, Keys.wifiQuality) }
    }
    var cellularQuality: PlaybackQuality {
        didSet { save(cellularQuality.rawValue, Keys.cellularQuality) }
    }
    var downloadQuality: PlaybackQuality {
        didSet { save(downloadQuality.rawValue, Keys.downloadQuality) }
    }
    var downloadOverCellular: Bool {
        didSet { save(downloadOverCellular, Keys.downloadOverCellular) }
    }
    /// Brings every track to the same loudness (Plex's analysis), like Sound Check.
    var normalizesVolume: Bool {
        didSet { save(normalizesVolume, Keys.normalizesVolume) }
    }
    /// Seconds of overlap between tracks of different albums; 0 is off (gapless).
    var crossfade: Double {
        didSet { save(crossfade, Keys.crossfade) }
    }

    /// The equalizer: see `Equalizer`. The engine hears of every change at once.
    var equalizer: Equalizer {
        didSet {
            guard equalizer != oldValue else { return }
            equalizerChanged?(equalizer.output)
            guard let data = try? JSONEncoder().encode(equalizer) else { return }
            defaults.set(data, forKey: Keys.equalizer)
        }
    }
    /// Plays the new curve; set by the app, which has the player.
    @ObservationIgnored var equalizerChanged: ((EqualizerCurve?) -> Void)?
    /// The equalizer's button in the full-screen player.
    var showsEqualizerInPlayer: Bool {
        didSet { save(showsEqualizerInPlayer, Keys.equalizerInPlayer) }
    }
    /// The equalizer's button in the player bar (iPad and Mac).
    var showsEqualizerInBar: Bool {
        didSet { save(showsEqualizerInBar, Keys.equalizerInBar) }
    }

    /// Siri: when a name is both an album and a song, which one plays.
    var siriPreference: PlayPreference {
        didSet { save(siriPreference.rawValue, Keys.siriPreference) }
    }
    /// Siri: live, demo and remix versions only when asked for.
    var siriAvoidsAlternateVersions: Bool {
        didSet { save(siriAvoidsAlternateVersions, Keys.siriAvoidsAlternates) }
    }
    /// Siri: what "play <artist>" plays.
    var siriArtistPlay: SiriArtistPlay {
        didSet { save(siriArtistPlay.rawValue, Keys.siriArtistPlay) }
    }

    /// Mac: the player in the menu bar.
    var showsMenuBarPlayer: Bool {
        didSet { save(showsMenuBarPlayer, Keys.menuBarPlayer) }
    }

    /// The player's styles, the accent colour, Home's shelves: see `Look`.
    var look: Look {
        didSet {
            guard look != oldValue, let data = try? JSONEncoder().encode(look) else { return }
            defaults.set(data, forKey: Keys.look)
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Keys {
        static let wifiQuality = "settings.streaming.wifi"
        static let cellularQuality = "settings.streaming.cellular"
        static let downloadQuality = "settings.downloads.quality"
        static let downloadOverCellular = "settings.downloads.cellular"
        static let normalizesVolume = "settings.playback.normalize"
        static let crossfade = "settings.playback.crossfade"
        static let equalizer = "settings.equalizer"
        static let equalizerInPlayer = "settings.equalizer.inPlayer"
        static let equalizerInBar = "settings.equalizer.inBar"
        static let look = "settings.look"
        static let menuBarPlayer = "settings.mac.menuBarPlayer"
        static let siriPreference = "settings.siri.preference"
        static let siriAvoidsAlternates = "settings.siri.avoidsAlternates"
        static let siriArtistPlay = "settings.siri.artist"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func quality(_ key: String, _ fallback: PlaybackQuality) -> PlaybackQuality {
            defaults.string(forKey: key).flatMap(PlaybackQuality.init(rawValue:)) ?? fallback
        }
        wifiQuality = quality(Keys.wifiQuality, .original)
        cellularQuality = quality(Keys.cellularQuality, .high)
        downloadQuality = quality(Keys.downloadQuality, .original)
        downloadOverCellular = defaults.object(forKey: Keys.downloadOverCellular) as? Bool ?? false
        normalizesVolume = defaults.object(forKey: Keys.normalizesVolume) as? Bool ?? true
        crossfade = defaults.object(forKey: Keys.crossfade) as? Double ?? 0
        equalizer = defaults.data(forKey: Keys.equalizer).flatMap { try? JSONDecoder().decode(Equalizer.self, from: $0) } ?? Equalizer()
        showsEqualizerInPlayer = defaults.object(forKey: Keys.equalizerInPlayer) as? Bool ?? true
        showsEqualizerInBar = defaults.object(forKey: Keys.equalizerInBar) as? Bool ?? true
        showsMenuBarPlayer = defaults.object(forKey: Keys.menuBarPlayer) as? Bool ?? true
        siriPreference = defaults.string(forKey: Keys.siriPreference).flatMap(PlayPreference.init(rawValue:)) ?? .album
        siriAvoidsAlternateVersions = defaults.object(forKey: Keys.siriAvoidsAlternates) as? Bool ?? true
        siriArtistPlay = defaults.string(forKey: Keys.siriArtistPlay).flatMap(SiriArtistPlay.init(rawValue:)) ?? .popular
        look = defaults.data(forKey: Keys.look).flatMap { try? JSONDecoder().decode(Look.self, from: $0) } ?? Look()
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}

/// What "play <artist>" plays.
enum SiriArtistPlay: String, CaseIterable, Identifiable {
    /// Their best known songs, then the rest shuffled.
    case popular
    /// All their songs, shuffled.
    case shuffle

    var id: Self { self }
}

extension PlaybackQuality {
    var title: LocalizedStringKey {
        switch self {
        case .original: "Original"
        case .high: "High · 320 kbps"
        case .normal: "Normal · 192 kbps"
        case .low: "Data Saver · 128 kbps"
        }
    }
}

/// Whether the current connection is cellular / metered, to pick the streaming quality.
@Observable
final class NetworkMonitor {
    private(set) var isExpensive = false
    private(set) var isConnected = true

    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        // @Sendable: NWPathMonitor calls back on its own queue.
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let expensive = path.isExpensive
            let connected = path.status == .satisfied
            Task { @MainActor in
                self?.isExpensive = expensive
                self?.isConnected = connected
            }
        }
        monitor.start(queue: DispatchQueue(label: "dev.orfea.network"))
    }
}
