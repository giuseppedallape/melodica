import SwiftUI

extension View {
    /// The iPhone's player follows a finger that pulls it down, and closes when let go
    /// low or fast enough.
    ///
    /// The zoom transition has a swipe of its own, but it settles on a direction within the
    /// first few points: a thumb's drag starts a little sideways, and nothing happened. This
    /// one waits to see where the finger goes. The swipe from the left edge stays the system's.
    @ViewBuilder
    func pullDownToClose(isEnabled: Bool) -> some View {
        #if os(iOS)
        gesture(PullDownGesture(isEnabled: isEnabled))
        #else
        self
        #endif
    }

    /// Drags that start here aren't the player's: the seek and volume bars, where the
    /// finger often wanders down.
    @ViewBuilder
    func keepsItsDrags() -> some View {
        #if os(iOS)
        background(DragKeeper())
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct PullDownGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    @Environment(\.dismiss) private var dismiss

    func makeUIGestureRecognizer(context: Context) -> PullDownRecognizer {
        let recognizer = PullDownRecognizer()
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: PullDownRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
    }

    /// The whole presented screen moves, background and all: an offset inside it would
    /// change its safe area (and so its layout), and the zoom back would start from an
    /// empty top half.
    func handleUIGestureRecognizerAction(_ recognizer: PullDownRecognizer, context: Context) {
        guard let screen = recognizer.presentedScreen else { return }
        switch recognizer.state {
        case .began, .changed:
            // As round as the display's own corners. (The layer's radius gets reset.)
            screen.cornerConfiguration = .corners(radius: 55)
            screen.clipsToBounds = true
            screen.transform = CGAffineTransform(translationX: 0, y: recognizer.distance)
        // Where it would come to rest: a short flick counts as much as a long pull, and
        // pushing back up at the end calls it off.
        case .ended where recognizer.distance + recognizer.velocity * 0.15 > 120:
            dismiss()
        case .ended, .cancelled:
            UIView.animate(springDuration: 0.35, bounce: 0.1, options: .allowUserInteraction) {
                screen.transform = .identity
            } completion: { _ in
                if screen.transform.isIdentity { screen.cornerConfiguration = .corners(radius: 0) }
            }
        default:
            break
        }
    }
}

/// Marks its place for the recognizer to find.
private struct DragKeeper: UIViewRepresentable {
    final class Mark: UIView {}

    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        return mark
    }

    func updateUIView(_ mark: Mark, context: Context) {}
}

/// One finger moving down, even if it set off at an angle.
private final class PullDownRecognizer: UIGestureRecognizer {
    /// How far down since it was recognised, so the player doesn't jump to the finger.
    private(set) var distance: CGFloat = 0
    private(set) var velocity: CGFloat = 0

    /// The view of the full-screen cover the gesture is in.
    var presentedScreen: UIView? {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController, controller.presentingViewController != nil, controller.parent == nil {
                return controller.view
            }
            responder = current.next
        }
        return nil
    }

    /// A drag that starts on a button is still a drag, though the button felt it first.
    override func canBePrevented(by preventing: UIGestureRecognizer) -> Bool { false }

    private var finger: UITouch?
    private var start = CGPoint.zero
    private var origin: CGFloat = 0
    private var last: (y: CGFloat, time: TimeInterval) = (0, 0)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, touches.count == 1, let touch = touches.first else {
            if state == .possible { state = .failed }
            return
        }
        start = touch.location(in: nil)
        // Lyrics and the queue scroll; the system closes from there when they're at the top.
        guard let view, !Self.isTaken(start, in: view) else {
            state = .failed
            return
        }
        finger = touch
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        let point = finger.location(in: nil)
        if state == .possible {
            let down = point.y - start.y, aside = abs(point.x - start.x)
            if down > 10, down > aside * 0.6 {
                origin = point.y
                last = (point.y, finger.timestamp)
                letGoOfButtons(finger)
                state = .began
            } else if down < -10 || aside > 60 {
                state = .failed
            }
            return
        }
        let elapsed = finger.timestamp - last.time
        if elapsed > 0 {
            // Smoothed: a single jerky sample shouldn't decide.
            velocity = velocity * 0.4 + (point.y - last.y) / elapsed * 0.6
        }
        last = (point.y, finger.timestamp)
        distance = max(point.y - origin, 0)
        state = .changed
    }

    /// A button under the finger moves along with the screen, so it would take the end of
    /// the drag for a tap. Switching its recognizer off and on makes it forget the touch.
    private func letGoOfButtons(_ finger: UITouch) {
        guard let screen = presentedScreen else { return }
        for other in finger.gestureRecognizers ?? [] where other !== self && other.isEnabled {
            guard let view = other.view, view.isDescendant(of: screen) else { continue }
            other.isEnabled = false
            other.isEnabled = true
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        guard state == .began || state == .changed else {
            state = .failed
            return
        }
        // Held still before letting go: no speed left.
        if finger.timestamp - last.time > 0.1 { velocity = 0 }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        finger = nil
        distance = 0
        velocity = 0
    }

    /// Whether something at this point does its own dragging.
    private static func isTaken(_ point: CGPoint, in view: UIView) -> Bool {
        view.subviews.contains { subview in
            guard !subview.isHidden, subview.alpha > 0.01 else { return false }
            let isScroll = (subview as? UIScrollView)?.isScrollEnabled ?? false
            if isScroll || subview is DragKeeper.Mark,
               subview.convert(subview.bounds, to: nil).contains(point) { return true }
            return isTaken(point, in: subview)
        }
    }
}
#endif
