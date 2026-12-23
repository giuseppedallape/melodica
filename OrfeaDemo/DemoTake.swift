import XCTest

/// What every take shares: the app launched in a known look, and the handshake with
/// `scripts/record-demo.sh`, which records only between "ready" and "done".
///
/// The script and the test talk through empty files in a shared folder (the Simulator's
/// test runner can write on the Mac's disk):
///   <take>.ready → the scene is set, start recording
///   <take>.go    → the first frame is on disk, move
///   <take>.done  → the take is over (it holds the start and end times, to trim by)
///   <take>.saved → the movie is written, the next take can start
@MainActor
class DemoTake: XCTestCase {
    let app = XCUIApplication()

    /// Songs and albums to show, chosen by the script.
    var album: String { Self.setting("DEMO_ALBUM") ?? "" }
    var homeAlbum: String { Self.setting("DEMO_HOME_ALBUM") ?? "" }
    var song: String { Self.setting("DEMO_SONG") ?? "" }

    static func setting(_ name: String) -> String? {
        ProcessInfo.processInfo.environment[name].flatMap { $0.isEmpty ? nil : $0 }
    }

    private var folder: URL?

    override func setUp() async throws {
        try await super.setUp()
        // Only the script runs these: nothing to check, and they need its folder.
        guard let path = Self.setting("DEMO_SYNC_DIR") else {
            throw XCTSkip("Demo takes are recorded by scripts/record-demo.sh")
        }
        folder = URL(filePath: path)
        continueAfterFailure = false
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            // Launch arguments win over what's saved, so every take starts the same.
            "-settings.look", Self.look,
            "-settings.streaming.wifi", "original",
            "-settings.playback.crossfade", "0",
        ]
        app.launch()
        try requireSignedIn()
    }

    /// The look as Orfea comes (Classic, Orfea's accent), with a Home of covers: a demo
    /// server hasn't been listened to enough to fill the usual one.
    private static let look: String = {
        let look = """
        {"homeComponents": [
            {"kind": "featured"},
            {"kind": "recentlyAdded", "style": "carousel"},
            {"kind": "decade", "decade": 2010, "style": "coverFlow"},
            {"kind": "albumOfTheDay"}
        ]}
        """
        // Data in a launch argument: "<hex>".
        return "<" + Data(look.utf8).map { String(format: "%02x", $0) }.joined() + ">"
    }()

    private func requireSignedIn() throws {
        guard tab("Home").waitForExistence(timeout: 40) else {
            XCTFail("Orfea isn't signed in on this simulator: open it, sign in once, then run the script again.")
            return
        }
    }

    // MARK: Recording

    /// Records `actions`, stretched to `seconds` when they take less.
    func take(_ name: String, seconds: TimeInterval, _ actions: () -> Void) {
        guard let folder else { return }
        try? Data().write(to: folder.appending(path: "\(name).ready"))
        waitForFile(folder.appending(path: "\(name).go"), timeout: 30)
        // From here the takes keep their own time: XCTest would wait for every animation
        // to end before each tap, and music on screen never stops moving.
        Patience.isSuspended = true
        defer { Patience.isSuspended = false }
        let start = Date()
        actions()
        let left = seconds - Date().timeIntervalSince(start)
        if left > 0 { pause(left) }
        let end = Date()
        // A little more on tape than needed: the trim never runs out of frames.
        pause(0.4)
        try? "\(start.timeIntervalSince1970) \(end.timeIntervalSince1970)\n"
            .write(to: folder.appending(path: "\(name).done"), atomically: true, encoding: .utf8)
        waitForFile(folder.appending(path: "\(name).saved"), timeout: 60)
    }

    private func waitForFile(_ file: URL, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while !FileManager.default.fileExists(atPath: file.path) {
            guard Date() < deadline else { return XCTFail("No answer from record-demo.sh (\(file.lastPathComponent))") }
            Thread.sleep(forTimeInterval: 0.03)
        }
    }

    // MARK: Moves

    func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    func tab(_ name: String) -> XCUIElement { app.tabBars.buttons[name].firstMatch }

    /// Taps an element by position, so that nothing is looked up twice. `height` is where
    /// in it (0…1): a cover's middle can be under the mini player.
    func touch(_ element: XCUIElement, height: CGFloat = 0.5, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        // Looks first: waiting takes a second even when it's there.
        guard element.exists || element.waitForExistence(timeout: timeout) else {
            return XCTFail("Not on screen: \(element)", file: file, line: line)
        }
        // As long as a finger's, to see it pressed.
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height)).press(forDuration: 0.08)
    }

    /// A drag, as a thumb scrolling: from one height of the screen to another (0…1). The
    /// page glides on after it.
    func drag(from: CGFloat, to: CGFloat, speed: CGFloat = 900) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to))
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
    }

    /// Until a page stops gliding, its last points too slow to see: a touch before then
    /// would only stop it.
    func waitUntilStill(_ element: XCUIElement) {
        let deadline = Date().addingTimeInterval(3)
        var last = element.frame
        repeat {
            pause(0.12)
            let now = element.frame
            if now == last { return }
            last = now
        } while Date() < deadline
    }

    func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    /// A button whose label starts with `text`: a row says its value too.
    func row(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    // MARK: Places, off camera

    func openAlbum(_ title: String? = nil) {
        // By searching: in a large library the list doesn't reach it.
        let title = title ?? album
        touch(tab("Search"))
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Artists, Albums, Songs")).firstMatch
        touch(field)
        app.typeText(title)
        touch(row("\(title), Album"))
        XCTAssertTrue(button("Download").waitForExistence(timeout: 15) || button("Remove Download").exists)
    }

    func openPlayer() {
        touch(app.descendants(matching: .any)["miniPlayer.title"].firstMatch)
        XCTAssertTrue(button("Up Next").waitForExistence(timeout: 10))
    }
}

/// XCTest's wait for the app to be still, which has no public switch. Only here, in a
/// target that never ships.
@MainActor
private enum Patience {
    static var isSuspended = false { didSet { _ = install } }

    private static let install: Void = {
        guard let process = NSClassFromString("XCUIApplicationProcess") else { return }
        let short = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        if let method = class_getInstanceMethod(process, short) {
            typealias Wait = @convention(c) (AnyObject, Selector, Bool, Bool) -> Bool
            let original = unsafeBitCast(method_getImplementation(method), to: Wait.self)
            let quick: @convention(block) (AnyObject, Bool, Bool) -> Bool = { target, animations, before in
                MainActor.assumeIsolated { isSuspended } ? true : original(target, short, animations, before)
            }
            method_setImplementation(method, imp_implementationWithBlock(quick))
        }
        let long = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:usingActivity:isPreEvent:")
        if let method = class_getInstanceMethod(process, long) {
            typealias Wait = @convention(c) (AnyObject, Selector, Bool, Bool, Bool) -> Bool
            let original = unsafeBitCast(method_getImplementation(method), to: Wait.self)
            let quick: @convention(block) (AnyObject, Bool, Bool, Bool) -> Bool = { target, animations, activity, before in
                MainActor.assumeIsolated { isSuspended } ? true : original(target, long, animations, activity, before)
            }
            method_setImplementation(method, imp_implementationWithBlock(quick))
        }
    }()
}
