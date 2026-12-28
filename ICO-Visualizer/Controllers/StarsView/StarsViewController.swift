import UIKit

final class StarsViewController: UITableViewController, UISearchResultsUpdating {
    weak var tabDelegate: TabBarViewControllerDelegate?
    private var coordinator: StarsViewCoordinator!
    private let search = UISearchController(searchResultsController: nil)
    private var onlySaved = false
    private var rows: [Star] = []
    private var failure: String?
    private var isLoading = true

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Programmatic performer catalog") }

    override func viewDidLoad() {
        super.viewDidLoad()
        coordinator = StarsViewCoordinator(self)
        tableView.backgroundColor = ColorLayout.default_background
        tableView.register(LibraryRowCell.self, forCellReuseIdentifier: LibraryRowCell.reuseID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 82
        tableView.keyboardDismissMode = .onDrag
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search...".localized
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = true
        definesPresentationContext = true
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(reloadCatalog), for: .valueChanged)
        refreshControl = refresh
        NotificationCenter.default.addObserver(self, selector: #selector(bookmarksChanged), name: .didUpdateBookmarks, object: nil)
        updateMenu()
        reloadCatalog()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshRows()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        searchForStar()
    }

    func viewDidSet() { searchForStar() }

    private func searchForStar() {
        guard isViewLoaded, navigationController?.topViewController === self, view.window != nil,
              let name = UserPreferences.shared.starToFind else { return }
        if let match = coordinator.findStar(named: name) ?? UserBookmakrs.shared.getStarsBookmarks().first(where: {
            $0.starName?.caseInsensitiveCompare(name) == .orderedSame
        }) {
            UserPreferences.shared.starToFind = nil
            showProfile(match)
        } else if !isLoading && failure == nil {
            UserPreferences.shared.starToFind = nil
            onlySaved = false
            search.searchBar.text = name
            coordinator.filterStars(filter: name)
            updateMenu()
        }
    }

    private func updateMenu() {
        let options = [
            UIAction(title: "All performers".localized, image: UIImage(systemName: "person.2"), state: onlySaved ? .off : .on) { [weak self] _ in
                self?.onlySaved = false
                self?.updateMenu()
                self?.refreshRows()
            },
            UIAction(title: "Saved performers".localized, image: UIImage(systemName: "bookmark"), state: onlySaved ? .on : .off) { [weak self] _ in
                self?.onlySaved = true
                self?.updateMenu()
                self?.refreshRows()
            }
        ]
        let menu = UIMenu(children: options)
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: nil, image: UIImage(systemName: onlySaved ? "bookmark.fill" : "line.3.horizontal.decrease.circle"),
                                                           primaryAction: nil, menu: menu)
        navigationItem.leftBarButtonItem?.accessibilityLabel = "Performer filter".localized
    }

    func updateSearchResults(for searchController: UISearchController) {
        coordinator?.filterStars(filter: searchController.searchBar.text ?? "")
    }

    @objc private func reloadCatalog() {
        isLoading = true
        failure = nil
        refreshControl?.beginRefreshing()
        coordinator.loadData()
        refreshRows()
    }

    @objc private func bookmarksChanged() { refreshRows() }

    private func refreshRows() {
        let query = (search.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if onlySaved {
            rows = UserBookmakrs.shared.getStarsBookmarks().reversed().filter {
                query.isEmpty || $0.starName?.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        } else {
            rows = coordinator.stars.compactMap { $0.star }
        }
        let status: String?
        if rows.isEmpty {
            if onlySaved && !UserBookmakrs.shared.starDataReadable { status = "Could not read or save library".localized }
            else if let failure = failure, !onlySaved { status = failure + "\n" + "Pull down to retry".localized }
            else if isLoading && !onlySaved { status = "Loading…".localized }
            else { status = "No matching items".localized }
        } else { status = nil }
        if let status = status {
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .secondaryLabel
            label.text = status
            tableView.backgroundView = label
        } else { tableView.backgroundView = nil }
        tableView.reloadData()
    }

    private func showProfile(_ star: Star) {
        guard star.starName != nil else { return }
        search.isActive = false
        let controller = StarViewController()
        controller.star = star
        controller.tabDelegate = tabDelegate
        navigationController?.pushViewController(controller, animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if onlySaved { return "Saved performers".localized }
        if let _ = failure, !rows.isEmpty { return "Pull down to retry".localized }
        return coordinator?.fromCache == true ? "Cached catalog".localized : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: LibraryRowCell.reuseID, for: indexPath) as! LibraryRowCell
        let item = rows[indexPath.row]
        var caption = item.videosCountAll.map { $0 + " " + "Videos".localized } ?? ""
        if UserBookmakrs.shared.checkStarBookmarksCointain(item) {
            caption += (caption.isEmpty ? "" : " · ") + "Saved".localized
        }
        cell.configure(title: item.starName ?? "", subtitle: caption, image: item.starThumb, symbol: "person.crop.circle")
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard rows.indices.contains(indexPath.row) else { return }
        showProfile(rows[indexPath.row])
    }

    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath,
                            point: CGPoint) -> UIContextMenuConfiguration? {
        guard rows.indices.contains(indexPath.row) else { return nil }
        let item = rows[indexPath.row]
        let saved = UserBookmakrs.shared.checkStarBookmarksCointain(item)
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: (saved ? "Remove bookmark" : "Bookmark").localized, image: UIImage(systemName: saved ? "bookmark.slash" : "bookmark")) { _ in
                    if saved { UserBookmakrs.shared.removeStarBookmark(star: item) }
                    else { UserBookmakrs.shared.saveStarToBookmark(star: item) }
                }
            ])
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
}

extension StarsViewController: StarsViewControllerDelegate {
    func reloadView() {
        if !coordinator.isLoading {
            isLoading = false
            refreshControl?.endRefreshing()
        }
        refreshRows()
        searchForStar()
    }

    func onError(error: Error) {
        isLoading = false
        failure = error.localizedDescription
        refreshControl?.endRefreshing()
        refreshRows()
    }
}
