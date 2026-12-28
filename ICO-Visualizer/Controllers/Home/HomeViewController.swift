import UIKit
import SDWebImage

enum HomeGridMode: String, CaseIterable {
    case compact, standard, large
    var title: String {
        switch self {
        case .compact: return "Compact grid".localized
        case .standard: return "Standard grid".localized
        case .large: return "Large cards".localized
        }
    }
    var symbol: String {
        switch self {
        case .compact: return "square.grid.3x2"
        case .standard: return "square.grid.2x2"
        case .large: return "rectangle.grid.1x2"
        }
    }
}

final class HomeViewController: BaseViewController {
    private var coordinator: HomeViewCoordinator?
    private var loadingData = false
    private var loadingInitialPage = false
    private var failed = false
    private var failureMessage = ""
    private var prefetchGeneration = UUID()
    private var prefetchTokens: [IndexPath: (id: UUID, token: SDWebImagePrefetchToken)] = [:]
    private let imagePrefetcher = SDWebImagePrefetcher(imageManager: SDWebImageManager.shared)
    private let searchBar = UISearchBar()
    private let categoryButton = UIButton(type: .system)
    private let sortButton = UIButton(type: .system)
    private let gridButton = UIButton(type: .system)
    private let statusLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let statusRow = UIStackView()
    private let sortOptions: [(title: String, key: String, hasPeriod: Bool)] = [
        ("Popular", "mostviewed", true), ("New", "newest", false),
        ("Top Rated", "rating", true), ("Featured", "featured", false)
    ]
    private let periodOptions: [(title: String, key: String?)] = [
        ("All Time", nil), ("This Week", "weekly"), ("This Month", "monthly")
    ]
    private var currentOrdering = "mostviewed"
    private var currentPeriod: String?
    private var gridMode = HomeGridMode(rawValue: UserDefaults.standard.string(forKey: "home.gridMode") ?? "") ?? .standard
    private var previousWidth: CGFloat = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.isHidden = true
    }

    /// Called only after the existing PIN/biometric flow has succeeded.
    func unlock() {
        loadViewIfNeeded()
        guard coordinator == nil else { return }
        coordinator = HomeViewCoordinator(self)
        buildCatalogUI()
        NotificationCenter.default.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(bookmarksChanged), name: .didUpdateBookmarks, object: nil)
        beginLoad(initial: true)
        coordinator?.loadData()
    }

    private func buildCatalogUI() {
        collectionView.isHidden = false
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.prefetchDataSource = self
        collectionView.register(HomeVideoCardCell.self, forCellWithReuseIdentifier: HomeVideoCardCell.reuseIdentifier)
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .onDrag
        collectionView.contentInsetAdjustmentBehavior = .automatic
        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.estimatedItemSize = .zero
            layout.sectionInset = UIEdgeInsets(top: 8, left: 12, bottom: 12, right: 12)
            layout.minimumLineSpacing = 12
            layout.minimumInteritemSpacing = 10
        }
        let refresh = UIRefreshControl()
        refresh.tintColor = .label
        refresh.addTarget(self, action: #selector(refreshCatalog), for: .valueChanged)
        collectionView.refreshControl = refresh
        imagePrefetcher.maxConcurrentPrefetchCount = 2
        imagePrefetcher.options = [.lowPriority, .scaleDownLargeImages]

        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "Search...".localized
        searchBar.autocapitalizationType = .none
        searchBar.returnKeyType = .search
        searchBar.searchTextField.clearButtonMode = .always
        searchBar.searchTextField.adjustsFontForContentSizeCategory = true
        searchBar.delegate = self
        searchBar.accessibilityLabel = "Search...".localized

        let chips = UIStackView(arrangedSubviews: [categoryButton, sortButton, gridButton])
        chips.axis = .horizontal
        chips.spacing = 8
        chips.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.addSubview(chips)
        NSLayoutConstraint.activate([
            chips.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 12),
            chips.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -12),
            chips.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            chips.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            chips.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        for button in [categoryButton, sortButton, gridButton] {
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: DesignTokens.minimumControlHeight).isActive = true
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        categoryButton.addTarget(self, action: #selector(openCategories), for: .touchUpInside)
        sortButton.showsMenuAsPrimaryAction = true
        gridButton.showsMenuAsPrimaryAction = true

        statusLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        statusRow.axis = .horizontal
        statusRow.alignment = .center
        statusRow.spacing = 8
        statusRow.isLayoutMarginsRelativeArrangement = true
        statusRow.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        statusRow.addArrangedSubview(spinner)
        statusRow.addArrangedSubview(statusLabel)
        statusRow.addArrangedSubview(retryButton)
        spinner.hidesWhenStopped = true
        retryButton.setTitle("Retry loading".localized, for: .normal)
        retryButton.titleLabel?.font = UIFont.preferredFont(forTextStyle: .footnote)
        retryButton.titleLabel?.adjustsFontForContentSizeCategory = true
        retryButton.titleLabel?.numberOfLines = 0
        retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        retryButton.addTarget(self, action: #selector(retry), for: .touchUpInside)
        retryButton.isHidden = true
        statusRow.isHidden = true

        let controls = UIStackView(arrangedSubviews: [searchBar, scroll, statusRow])
        controls.axis = .vertical
        controls.spacing = 4
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        collectionTopConstraint?.isActive = false
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            controls.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            collectionView.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: 4)
        ])
        let minimumHeight = scroll.heightAnchor.constraint(equalToConstant: ceil(UIFont.preferredFont(forTextStyle: .subheadline).lineHeight + 20))
        minimumHeight.priority = .defaultHigh
        minimumHeight.isActive = true
        updateMenus()
    }

    private func style(_ button: UIButton, title: String?, symbol: String, active: Bool = false) {
        var config = Glass.buttonConfiguration(prominent: active)
        config.title = title
        config.image = UIImage(systemName: symbol)
        config.imagePadding = 6
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        config.baseForegroundColor = .label
        if active { config.baseBackgroundColor = ColorLayout.default_orange }
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
            var attributes = input
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return attributes
        }
        button.configuration = config
    }

    private func updateMenus() {
        let category = coordinator?.category?.replacingOccurrences(of: "-", with: " ").capitalizingFirstLetter()
        style(categoryButton, title: category ?? "Categories".localized, symbol: "square.grid.2x2", active: category != nil)
        if category != nil {
            categoryButton.menu = UIMenu(children: [
                UIAction(title: "All categories".localized, image: UIImage(systemName: "xmark.circle")) { [weak self] _ in self?.submitSearch(nil) },
                UIAction(title: "Categories".localized, image: UIImage(systemName: "list.bullet")) { [weak self] _ in self?.openCategories() }
            ])
            categoryButton.showsMenuAsPrimaryAction = true
        } else {
            categoryButton.menu = nil
            categoryButton.showsMenuAsPrimaryAction = false
        }

        let option = sortOptions.first { $0.key == currentOrdering }
        let period = periodOptions.first { $0.key == currentPeriod }?.title.localized
        let name = option?.title.localized ?? "Popular".localized
        let sortTitle = currentPeriod == nil ? name : [name, period ?? ""].joined(separator: " · ")
        style(sortButton, title: sortTitle, symbol: "arrow.up.arrow.down")
        var actions: [UIMenuElement] = sortOptions.map { item in
            UIAction(title: item.title.localized, state: item.key == currentOrdering ? .on : .off) { [weak self] _ in
                guard let self = self, self.currentOrdering != item.key else { return }
                self.currentOrdering = item.key
                if !item.hasPeriod { self.currentPeriod = nil }
                self.applySort()
            }
        }
        if option?.hasPeriod == true {
            actions.append(UIMenu(title: "Period".localized, children: periodOptions.map { item in
                UIAction(title: item.title.localized, state: currentPeriod == item.key ? .on : .off) { [weak self] _ in
                    guard let self = self, self.currentPeriod != item.key else { return }
                    self.currentPeriod = item.key
                    self.applySort()
                }
            }))
        }
        sortButton.menu = UIMenu(children: actions)
        sortButton.accessibilityLabel = "Sort".localized
        sortButton.accessibilityValue = sortTitle
        style(gridButton, title: nil, symbol: gridMode.symbol)
        gridButton.accessibilityLabel = "Card layout".localized
        gridButton.accessibilityValue = gridMode.title
        gridButton.menu = UIMenu(title: "Card layout".localized, children: HomeGridMode.allCases.map { mode in
            UIAction(title: mode.title, image: UIImage(systemName: mode.symbol), state: mode == gridMode ? .on : .off) { [weak self] _ in
                self?.changeGrid(mode)
            }
        })
    }

    @objc private func openCategories() {
        searchBar.resignFirstResponder()
        let screen = CategoriesViewController()
        screen.tabDelegate = tabDelegate
        screen.selectedCategory = coordinator?.category
        navigationController?.pushViewController(screen, animated: true)
    }

    private func changeGrid(_ mode: HomeGridMode) {
        guard mode != gridMode else { return }
        let anchor = collectionView.indexPathsForVisibleItems.min()
        gridMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "home.gridMode")
        updateMenus()
        cancelAllPrefetches()
        collectionView.collectionViewLayout.invalidateLayout()
        collectionView.reloadData()
        collectionView.layoutIfNeeded()
        if let anchor = anchor, anchor.item < (coordinator?.videos.count ?? 0) {
            collectionView.scrollToItem(at: anchor, at: .top, animated: false)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard abs(collectionView.bounds.width - previousWidth) > 0.5 else { return }
        previousWidth = collectionView.bounds.width
        collectionView.collectionViewLayout.invalidateLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory,
           coordinator != nil {
            updateMenus()
            collectionView.collectionViewLayout.invalidateLayout()
            collectionView.reloadData()
        }
    }

    private func beginLoad(initial: Bool) {
        loadingData = true
        loadingInitialPage = initial
        failed = false
        failureMessage = ""
        updateStatus()
    }

    private func updateStatus() {
        let cached = coordinator?.fromCache == true
        retryButton.isHidden = !failed
        let showLoading = loadingData && loadingInitialPage && coordinator?.videos.isEmpty == true
        if showLoading { spinner.startAnimating() } else { spinner.stopAnimating() }
        statusLabel.text = failed ? failureMessage : (cached ? "Cached catalog".localized : (showLoading ? "Loading…".localized : nil))
        statusRow.isHidden = !showLoading && !failed && !cached
    }

    private func resetPosition() {
        cancelAllPrefetches()
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }

    private func applySort() {
        guard let coordinator = coordinator else { return }
        resetPosition()
        beginLoad(initial: true)
        coordinator.applySort(ordering: currentOrdering, period: currentPeriod)
        updateStatus()
        collectionView.reloadData()
        updateMenus()
    }

    private func submitSearch(_ query: String?) {
        guard let coordinator = coordinator else { return }
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let value = trimmed.isEmpty ? nil : trimmed
        searchBar.text = value
        resetPosition()
        beginLoad(initial: true)
        coordinator.search(searchText: value)
        updateStatus()
        collectionView.reloadData()
        updateMenus()
    }

    func searchForCategory(category: String) {
        guard let coordinator = coordinator, !ContentFilter.current.hides(category) else { return }
        searchBar.text = nil
        resetPosition()
        beginLoad(initial: true)
        coordinator.searchForCategory(category: category)
        updateStatus()
        collectionView.reloadData()
        updateMenus()
    }

    @objc private func refreshCatalog() {
        guard let coordinator = coordinator else { return }
        cancelAllPrefetches()
        beginLoad(initial: true)
        coordinator.reload()
    }

    @objc private func retry() {
        guard let coordinator = coordinator else { return }
        if loadingInitialPage || coordinator.videos.isEmpty || coordinator.ended { refreshCatalog() }
        else { beginLoad(initial: false); coordinator.loadData() }
    }

    @objc private func filtersChanged() {
        guard let coordinator = coordinator else { return }
        resetPosition()
        beginLoad(initial: true)
        let filter = ContentFilter.current
        if filter.hides(coordinator.category) || filter.hides(coordinator.searchText) {
            searchBar.text = nil
            coordinator.search(searchText: nil)
        } else {
            coordinator.reload(clear: true)
        }
        updateStatus()
        collectionView.reloadData()
        updateMenus()
    }

    @objc private func bookmarksChanged() {
        for case let cell as HomeVideoCardCell in collectionView.visibleCells {
            if let path = collectionView.indexPath(for: cell), let rows = coordinator?.videos, rows.indices.contains(path.item) {
                cell.updateBookmark(rows[path.item])
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        cancelAllPrefetches()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        cancelAllPrefetches()
    }

    private func cancelAllPrefetches() {
        prefetchGeneration = UUID()
        prefetchTokens.values.forEach { $0.token.cancel() }
        prefetchTokens.removeAll()
    }

    deinit {
        cancelAllPrefetches()
        NotificationCenter.default.removeObserver(self)
    }
}

extension HomeViewController: UISearchBarDelegate {
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        submitSearch(searchBar.text)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty, coordinator?.searchText != nil { submitSearch(nil) }
    }
}

extension HomeViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        coordinator?.videos.count ?? 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: HomeVideoCardCell.reuseIdentifier, for: indexPath) as! HomeVideoCardCell
        if let rows = coordinator?.videos, rows.indices.contains(indexPath.item) {
            cell.configure(rows[indexPath.item], compact: gridMode == .compact && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let available = max(1, collectionView.bounds.width - collectionView.adjustedContentInset.left - collectionView.adjustedContentInset.right - 24)
        let accessibility = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let columns: CGFloat
        if accessibility || gridMode == .large { columns = available >= 800 && !accessibility ? 2 : 1 }
        else if gridMode == .compact { columns = available >= 520 ? 3 : 2 }
        else { columns = available >= 750 ? 3 : 2 }
        let width = floor((available - (columns - 1) * 10) / columns)
        return CGSize(width: width, height: HomeVideoCardCell.height(for: width, compact: gridMode == .compact && !accessibility))
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let coordinator = coordinator, view.window != nil, !loadingData, !failed, !coordinator.ended, !coordinator.fromCache,
              indexPath.item >= max(0, coordinator.videos.count - 4) else { return }
        beginLoad(initial: false)
        coordinator.loadData()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let rows = coordinator?.videos, rows.indices.contains(indexPath.item), !ContentFilter.current.hides(rows[indexPath.item]) else { return }
        VideoPreviewViewController.present(fromView: self, video: rows[indexPath.item], delegate: tabDelegate)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let rows = coordinator?.videos, rows.indices.contains(indexPath.item) else { return nil }
        let video = rows[indexPath.item]
        guard let id = video.videoID, !id.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let saved = UserBookmakrs.shared.checkVideoBookmarksCointain(video)
            let action = UIAction(title: (saved ? "Remove bookmark" : "Add bookmark").localized, image: UIImage(systemName: saved ? "bookmark.slash" : "bookmark")) { _ in
                guard !ContentFilter.current.hides(video) else { return }
                if UserBookmakrs.shared.checkVideoBookmarksCointain(video) {
                    UserBookmakrs.shared.removeVideoBookmark(video: video)
                } else {
                    UserBookmakrs.shared.saveVideoToBookmark(video: video)
                }
            }
            let later = UIAction(title: "Watch later".localized, image: UIImage(systemName: "clock")) { [weak self] _ in
                guard let self = self, !ContentFilter.current.hides(video) else { return }
                do {
                    try LibraryStore.shared.addWatchLater([video])
                    LibraryUI.feedback("Saved".localized, on: self)
                } catch { LibraryUI.report(error, on: self) }
            }
            let folder = UIAction(title: "Add to collection".localized, image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
                guard let self = self, !ContentFilter.current.hides(video) else { return }
                LibraryUI.chooseCollection(on: self, videos: [video])
            }
            return UIMenu(children: [action, later, folder])
        }
    }
}

extension HomeViewController: HomeViewDelegate {
    func reloadView() {
        collectionView.refreshControl?.endRefreshing()
        loadingData = false
        failed = false
        updateStatus()
        collectionView.reloadData()
    }

    func showError(message: String) {
        collectionView.refreshControl?.endRefreshing()
        loadingData = false
        failed = true
        failureMessage = message
        updateStatus()
        collectionView.reloadData()
    }
}

extension HomeViewController: UICollectionViewDataSourcePrefetching {
    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled, view.window != nil, let coordinator = coordinator else { return }
        for path in indexPaths where prefetchTokens.count < 8 && prefetchTokens[path] == nil {
            guard coordinator.videos.indices.contains(path.item),
                  let thumb = coordinator.videos[path.item].thumb ?? coordinator.videos[path.item].defaultThumb,
                  let url = URL(string: thumb) else { continue }
            let generation = prefetchGeneration
            let id = UUID()
            if let token = imagePrefetcher.prefetchURLs([url], progress: nil, completed: { [weak self] _, _ in
                guard let self = self, self.prefetchGeneration == generation,
                      self.prefetchTokens[path]?.id == id else { return }
                self.prefetchTokens.removeValue(forKey: path)
            }) { prefetchTokens[path] = (id, token) }
        }
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for path in indexPaths { prefetchTokens.removeValue(forKey: path)?.token.cancel() }
    }
}
