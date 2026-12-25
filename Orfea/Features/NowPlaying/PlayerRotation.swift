#if os(iOS)
import SwiftUI

/// The iPhone's app stays upright: only the full-screen player turns with the phone.
/// `IOSAppDelegate` answers the system from here.
enum PlayerRotation {
    private(set) static var isAllowed = false

    static var orientations: UIInterfaceOrientationMask {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return .all }
        return isAllowed ? .allButUpsideDown : .portrait
    }

    static func allow(_ allowed: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone, allowed != isAllowed else { return }
        isAllowed = allowed
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            let wasSideways = scene.effectiveGeometry.interfaceOrientation.isLandscape
            for window in scene.windows {
                // The screen in front is the one that's asked.
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
                guard !allowed, wasSideways else { continue }
                Task { [weak window] in
                    // Once it has turned back.
                    try? await Task.sleep(for: .seconds(0.6))
                    if let window { BarSchemeRefresh.lookAgain(in: window) }
                }
            }
        }
    }
}

extension View {
    /// While this screen is up the phone can be turned, if the person wants it to.
    /// `color` fills what the screen leaves uncovered as it turns.
    func turnsWithPhone(_ isEnabled: Bool, color: Color) -> some View {
        background(TurnWatcher(isEnabled: isEnabled, color: color).accessibilityHidden(true))
    }
}

/// Knows when the screen has finished opening and closing, which `onAppear` doesn't: a
/// turn in the middle of the zoom leaves the player laid out halfway.
private struct TurnWatcher: UIViewControllerRepresentable {
    let isEnabled: Bool
    let color: Color

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.isEnabled = isEnabled
        controller.color = UIColor(color)
    }

    final class Controller: UIViewController {
        var isEnabled = false
        var color = UIColor.black

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            PlayerRotation.allow(isEnabled)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            PlayerRotation.allow(false)
        }

        /// The player takes its new shape at once, while the window is still turning: the
        /// bright page under it would show for a moment.
        override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            var top: UIViewController = self
            while let parent = top.parent { top = parent }
            guard top.presentingViewController != nil, let screen = top.view, let container = screen.superview else { return }
            let side = max(size.width, size.height) * 2
            let backing = UIView(frame: CGRect(x: -side / 2, y: -side / 2, width: side * 2, height: side * 2))
            backing.backgroundColor = color
            container.insertSubview(backing, belowSubview: screen)
            coordinator.animate(alongsideTransition: nil) { _ in backing.removeFromSuperview() }
        }
    }
}
#endif
