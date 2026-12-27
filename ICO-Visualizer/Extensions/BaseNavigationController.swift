import UIKit

class BaseNavigationController: UINavigationController, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        navigationBar.tintColor = ColorLayout.default_orange
        navigationBar.prefersLargeTitles = false
        interactivePopGestureRecognizer?.delegate = self
        if #available(iOS 26.0, *) {
            // Preserve system chrome.
        } else {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = ColorLayout.default_background
            navigationBar.standardAppearance = appearance
            navigationBar.scrollEdgeAppearance = appearance
        }
    }

    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        // Legacy screens lay out their own headers in local coordinates.
        viewController.edgesForExtendedLayout = []
        setNavigationBarHidden(viewController is ReelsViewController, animated: animated)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1 && transitionCoordinator == nil
    }
}
