#if os(tvOS)
import UIKit

extension UITabBarController {
    /// Hides the system tab bar behind Luna's own top bar and moves focus out of it.
    ///
    /// tvOS 27.0 still offers the buttons of a hidden tab bar as the preferred focus target, ahead of the
    /// selected tab's content. Disabling them makes the focus search continue into the content.
    func concealNativeTabBar() {
        if !isTabBarHidden { setTabBarHidden(true, animated: false) }
        if !tabBar.isHidden { tabBar.isHidden = true }
        if tabBar.isUserInteractionEnabled { tabBar.isUserInteractionEnabled = false }
        if tabBar.alpha != 0 { tabBar.alpha = 0 }
        Self.disableControls(in: tabBar)

        if let focusSystem = UIFocusSystem.focusSystem(for: self),
           let focusedView = focusSystem.focusedItem as? UIView,
           focusedView.isDescendant(of: tabBar) {
            focusSystem.requestFocusUpdate(to: self)
            focusSystem.updateFocusIfNeeded()
        }
    }

    private static func disableControls(in view: UIView) {
        for subview in view.subviews {
            if let control = subview as? UIControl, control.isEnabled { control.isEnabled = false }
            disableControls(in: subview)
        }
    }
}
#endif
