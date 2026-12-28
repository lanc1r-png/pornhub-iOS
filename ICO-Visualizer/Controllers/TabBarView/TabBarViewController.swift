import UIKit

/// UIKit owns the tab bar, safe-area changes and selection accessibility.
/// Each tab retains its own navigation stack rather than replacing another tab's root.
final class TabBarViewController: UITabBarController {
    private let home = HomeViewController()
    private let bookmarks = BookmarksViewController()
    private let stars = StarsViewController()
    private let reels = ReelsViewController()
    private var authenticated = false
    private var startedAuthentication = false
    private var pendingFakeScreen = false

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        view.backgroundColor = ColorLayout.default_background
        view.tintColor = ColorLayout.default_orange
        tabBar.tintColor = ColorLayout.default_orange
        if #available(iOS 26.0, *) {
            // Keep the system's native Liquid Glass appearance.
        } else {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = ColorLayout.default_tab_background
            tabBar.standardAppearance = appearance
            tabBar.scrollEdgeAppearance = appearance
        }

        home.tabDelegate = self
        bookmarks.tabDelegate = self
        stars.tabDelegate = self
        reels.tabDelegate = self
        let roots: [(UIViewController, String, String, String)] = [
            (home, "Home", "house", "house.fill"),
            (bookmarks, "Library", "bookmark", "bookmark.fill"),
            (stars, "Pornstars", "person.2", "person.2.fill"),
            (reels, "Reels", "play.rectangle", "play.rectangle.fill")
        ]
        viewControllers = roots.enumerated().map { index, entry in
            let (root, title, symbol, selectedSymbol) = entry
            root.title = title.localized
            root.edgesForExtendedLayout = []
            let navigation = BaseNavigationController(rootViewController: root)
            navigation.tabBarItem = UITabBarItem(title: title.localized, image: UIImage(systemName: symbol), selectedImage: UIImage(systemName: selectedSymbol))
            if index != 3 {
                let settingsItem = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain, target: self, action: #selector(openSettings))
                settingsItem.accessibilityLabel = "Settings".localized
                root.navigationItem.rightBarButtonItem = settingsItem
                if root === bookmarks { bookmarks.setSettingsItem(settingsItem) }
            }
            return navigation
        }
        NotificationCenter.default.addObserver(self, selector: #selector(onCorrectPin), name: .didEnterCorrectPin, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onFakePin), name: .didEnterFakePin, object: nil)
        setLocked(true)
        #if targetEnvironment(simulator)
        onCorrectPin()
        #endif
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if pendingFakeScreen {
            presentFakeScreenIfReady()
            return
        }
        guard !authenticated, !startedAuthentication else { return }
        startedAuthentication = true
        let pin = PinSetupViewController()
        pin.pinType = UserPreferences.shared.userPin == nil ? .newPin : .auth
        pin.modalPresentationStyle = .fullScreen
        present(pin, animated: false)
    }

    private func setLocked(_ locked: Bool) {
        tabBar.isUserInteractionEnabled = !locked
        tabBar.accessibilityElementsHidden = locked
        home.navigationItem.rightBarButtonItem?.isEnabled = !locked
    }

    @objc private func onCorrectPin() {
        guard !authenticated else { return }
        authenticated = true
        pendingFakeScreen = false
        setLocked(false)
        home.unlock()
    }

    @objc private func onFakePin() {
        pendingFakeScreen = true
        presentFakeScreenIfReady()
    }

    private func presentFakeScreenIfReady() {
        guard pendingFakeScreen, presentedViewController == nil, view.window != nil else { return }
        pendingFakeScreen = false
        let fake = FakeViewController()
        fake.modalPresentationStyle = .fullScreen
        present(fake, animated: false)
    }

    @objc private func openSettings() {
        guard authenticated, let navigation = selectedViewController as? UINavigationController,
              !(navigation.topViewController is SettingsViewController) else { return }
        let settings = SettingsViewController()
        settings.title = "Settings".localized
        navigation.pushViewController(settings, animated: true)
    }

    func pauseReelsIfNeeded() {
        (selectedViewController as? UINavigationController).flatMap { $0.topViewController as? ReelsViewController }?.pauseVideoIfNeeded()
    }

    func playReelsIfNeeded() {
        guard authenticated, presentedViewController == nil,
              let navigation = selectedViewController as? UINavigationController,
              navigation.presentedViewController == nil,
              let reels = navigation.topViewController as? ReelsViewController,
              reels.presentedViewController == nil, reels.viewIfLoaded?.window != nil else { return }
        reels.playVideoIfNeeded()
    }

    deinit { NotificationCenter.default.removeObserver(self) }
}

extension TabBarViewController: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        authenticated
    }
}

extension TabBarViewController: TabBarViewControllerDelegate {
    /// Explicit deep links reset only their destination stack. Regular tab switches never do.
    func setPage(index: Int) {
        guard authenticated, let tabs = viewControllers, tabs.indices.contains(index),
              let destination = tabs[index] as? UINavigationController else { return }
        destination.popToRootViewController(animated: false)
        selectedIndex = index
        if index == 2, stars.isViewLoaded, stars.view.window != nil {
            stars.viewDidSet()
        }
    }

    func searchForCategory(category: String) {
        guard authenticated else { return }
        home.searchForCategory(category: category)
    }

    func setHeader() {
        // The native navigation item supplies the title now.
    }
}
