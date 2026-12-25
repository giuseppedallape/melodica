#if os(iOS)
import SwiftUI

/// When the phone goes from dark to light with the app open, the tab bar and the mini player
/// can stay dark until the app is reopened: white text on white glass. The system looks at the
/// page under them too early, while it's still dark, and doesn't look again.
///
/// Behind the tabs, this makes it look again if the bar was left behind. On a page with a
/// scheme of its own (an album's colours) that changes nothing. It can't live in the mini
/// player, which is made anew at each change.
struct BarSchemeRefresh: UIViewRepresentable {
    let scheme: ColorScheme

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func makeCoordinator() -> Coordinator { Coordinator(scheme: scheme) }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.update(to: scheme, from: view)
    }

    final class Coordinator {
        private var scheme: ColorScheme
        private var task: Task<Void, Never>?

        init(scheme: ColorScheme) { self.scheme = scheme }

        func update(to new: ColorScheme, from view: UIView) {
            guard new != scheme else { return }
            scheme = new
            task?.cancel()
            task = Task { [weak view] in
                // The bar goes dark again a moment after the change; the later looks are for
                // slower phones.
                for delay in [0.1, 0.3, 0.6] {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let tabs = view?.window?.rootViewController?.firstTabs else { return }
                    let style: UIUserInterfaceStyle = new == .dark ? .dark : .light
                    if tabs.tabBar.traitCollection.userInterfaceStyle != style { Self.lookAgain(tabs) }
                }
            }
        }

        /// Hidden and shown within one frame, so nothing is seen.
        private static func lookAgain(_ tabs: UITabBarController) {
            guard let page = tabs.selectedViewController?.view, !page.isHidden else { return }
            page.isHidden = true
            page.layoutIfNeeded()
            page.isHidden = false
        }
    }
}

private extension UIViewController {
    var firstTabs: UITabBarController? {
        if let tabs = self as? UITabBarController { return tabs }
        for child in children {
            if let tabs = child.firstTabs { return tabs }
        }
        return nil
    }
}
#endif
