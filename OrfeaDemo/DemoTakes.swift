import XCTest

/// The six takes, each a few seconds long. In order: the first prepares what the others
/// need (a song in the player, an album downloaded, a wallpaper already drawn once).
@MainActor
final class DemoTakes: DemoTake {
    /// Off camera: an album on the device, and the song's spectrogram kept by Studio, so
    /// that the takes don't wait for the server.
    func test00Prepare() {
        openAlbum()
        // Pressed again when a song didn't make it: the button comes back.
        let deadline = Date().addingTimeInterval(300)
        while !button("Remove Download").exists, Date() < deadline {
            if button("Download").exists { touch(button("Download")) }
            pause(2)
        }
        XCTAssertTrue(button("Remove Download").exists, "The album didn't download")
        touch(track)
        openPlayer()
        openStudio()
        XCTAssertTrue(studioReady(timeout: 180), "Studio couldn't read the song")
    }

    /// Home scrolls, then a cover zooms into its page, in its own colours.
    func test01HomeAlbum() {
        touch(tab("Home"))
        pause(4)
        take("01-home-album", seconds: 4) {
            drag(from: 0.7, to: 0.52, speed: 600)
            waitUntilStill(row(homeAlbum))
            touch(row(homeAlbum))
            pause(1.5)
        }
    }

    /// A song starts, the player opens from the mini player, then Up Next.
    func test02NowPlaying() {
        openAlbum()
        pause(1.5)
        let song = track
        let mini = miniPlayer
        take("02-now-playing", seconds: 5) {
            pause(0.3)
            touch(song)
            pause(0.8)
            touch(mini)
            pause(1.4)
            touch(button("Up Next"))
        }
    }

    /// The quality under the seek bar opens the signal path. Only lossless songs have it:
    /// the album comes from DEMO_LOSSLESS_ALBUM.
    func test03SignalPath() throws {
        guard let lossless = Self.setting("DEMO_LOSSLESS_ALBUM") else {
            throw XCTSkip("No lossless album to show")
        }
        openAlbum(lossless)
        touch(button("Play"))
        openPlayer()
        let quality = app.descendants(matching: .any)["nowPlaying.quality"].firstMatch
        XCTAssertTrue(quality.waitForExistence(timeout: 20) && quality.isHittable, "\(lossless) isn't lossless")
        pause(2)
        take("03-signal-path", seconds: 5) {
            pause(0.5)
            touch(quality)
            pause(1.4)
            drag(from: 0.56, to: 0.12, speed: 1400)
        }
    }

    /// Two themes, one after the other, on the live player.
    func test04Themes() {
        openAlbum()
        touch(track)
        openSettings()
        touch(row("Personalization"))
        let page = row("Themes and Style")
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        pause(1)
        take("04-themes", seconds: 5) {
            touch(page)
            pause(0.8)
            touch(button("Vinyl"))
            pause(0.8)
            touch(button("Club"))
        }
    }

    /// The song becomes a wallpaper, in one style and then another.
    func test05Studio() {
        openAlbum()
        XCTAssertTrue(track.waitForExistence(timeout: 15))
        pause(2)
        // The song's own menu: the one level with its title.
        let menus = app.buttons.matching(NSPredicate(format: "label == %@", "More")).allElementsBoundByIndex
        let line = track.frame.midY
        guard let menu = menus.min(by: { abs($0.frame.midY - line) < abs($1.frame.midY - line) }) else {
            return XCTFail("No menu for \(song)")
        }
        take("05-studio", seconds: 5) {
            touch(menu)
            pause(0.6)
            touch(button("Create Wallpaper…"))
            pause(1.6)
            touch(button("Ridges"))
        }
    }

    /// The three servers, then the music kept on the device.
    func test06ServersOffline() {
        // The Library tab stays on Downloaded, one tap away.
        touch(tab("Library"))
        touch(row("Downloaded"))
        openSettings()
        let change = row("Change Server")
        XCTAssertTrue(change.waitForExistence(timeout: 10))
        pause(1)
        take("06-servers-offline", seconds: 4) {
            touch(change)
            pause(1)
            drag(from: 0.1, to: 0.9, speed: 2600)
            // The sheet is gone before the tabs answer.
            pause(0.7)
            touch(tab("Library"))
            pause(1.4)
        }
    }

    // MARK: Things on screen

    private var track: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", song)).firstMatch
    }

    private var miniPlayer: XCUIElement { app.descendants(matching: .any)["miniPlayer.title"].firstMatch }

    private func openSettings() {
        touch(tab("Home"))
        touch(button("Settings"))
    }

    private func openStudio() {
        touch(button("More"))
        touch(button("Create Wallpaper…"))
    }

    /// Another version, share and save wake up once there's a picture.
    private func studioReady(timeout: TimeInterval) -> Bool {
        let save = button("Save to Photos")
        return save.wait(for: \.isEnabled, toEqual: true, timeout: timeout)
    }
}
