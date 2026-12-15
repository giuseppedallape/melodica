#if os(macOS)
import AppKit
import PlexKit

/// The Dock icon's menu, as Music's: the song playing, then Play or Pause, Next and
/// Previous, without opening the window.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the app at launch.
    @MainActor static weak var player: PlayerModel?

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let player = Self.player else { return nil }
        let menu = NSMenu()
        if let track = player.current {
            let title = NSMenuItem(title: track.title, action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            if let artist = track.artistName {
                let subtitle = NSMenuItem(title: artist, action: nil, keyEquivalent: "")
                subtitle.isEnabled = false
                menu.addItem(subtitle)
            }
            menu.addItem(.separator())
        }
        menu.addItem(item(player.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                          #selector(togglePlayPause), enabled: player.current != nil))
        menu.addItem(item(String(localized: "Next"), #selector(next), enabled: player.hasNext))
        menu.addItem(item(String(localized: "Previous"), #selector(previous), enabled: player.current != nil))
        return menu
    }

    private func item(_ title: String, _ action: Selector, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func togglePlayPause() { Self.player?.togglePlayPause() }
    @objc private func next() { Self.player?.next() }
    @objc private func previous() { Self.player?.previous() }
}
#endif
