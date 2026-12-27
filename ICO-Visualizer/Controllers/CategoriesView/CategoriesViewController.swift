import UIKit

/// A native, searchable category list. The coordinator remains the single source
/// of filtered results and continues using its offline catalog.
final class CategoriesViewController: BaseViewController {
    private var coordinator: CategoriesViewCoordinator!
    private let searchBar = UISearchBar()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let statusLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private var statusStack: UIStackView!
    private var lastError: String?
    private var loading = false
    var selectedCategory: String?
    private var restoredPosition = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Categories".localized
        // This screen uses a native list rather than the inherited collection.
        collectionView.isHidden = true
        errorTextLabel.isHidden = true
        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "Search...".localized
        searchBar.searchTextField.clearButtonMode = .always
        searchBar.searchTextField.adjustsFontForContentSizeCategory = true
        searchBar.delegate = self
        searchBar.translatesAutoresizingMaskIntoConstraints = false

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = ColorLayout.default_background
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        tableView.keyboardDismissMode = .onDrag
        tableView.delegate = self
        tableView.dataSource = self
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(reloadCatalog), for: .valueChanged)
        tableView.refreshControl = refresh

        statusLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        retryButton.setTitle("Retry loading".localized, for: .normal)
        retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        retryButton.addTarget(self, action: #selector(reloadCatalog), for: .touchUpInside)
        statusStack = UIStackView(arrangedSubviews: [statusLabel, retryButton])
        statusStack.spacing = 8
        statusStack.alignment = .center
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        statusStack.isLayoutMarginsRelativeArrangement = true
        statusStack.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        statusStack.isHidden = true

        let top = UIStackView(arrangedSubviews: [searchBar, statusStack])
        top.axis = .vertical
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            top.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: top.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        coordinator = CategoriesViewCoordinator(self)
        NotificationCenter.default.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        reloadCatalog()
    }

    @objc private func reloadCatalog() {
        lastError = nil
        loading = true
        updateStatus()
        coordinator.loadData()
    }

    @objc private func filtersChanged() {
        coordinator.filterCategories(filter: searchBar.text ?? "")
        reloadCatalog()
    }

    private func updateStatus() {
        retryButton.isHidden = lastError == nil
        if let message = lastError { statusLabel.text = message }
        else if loading && coordinator.categories.isEmpty { statusLabel.text = "Loading…".localized }
        else if coordinator.fromCache { statusLabel.text = "Cached catalog".localized }
        else if coordinator.categories.isEmpty { statusLabel.text = "No data found".localized }
        else { statusLabel.text = nil }
        statusStack.isHidden = statusLabel.text == nil && retryButton.isHidden
    }

    deinit { NotificationCenter.default.removeObserver(self) }
}

extension CategoriesViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        coordinator.filterCategories(filter: searchText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }
}

extension CategoriesViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        coordinator?.categories.count ?? 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let identifier = "category"
        let cell = tableView.dequeueReusableCell(withIdentifier: identifier) ?? UITableViewCell(style: .default, reuseIdentifier: identifier)
        let category = coordinator.categories[indexPath.row].category
        var configuration = cell.defaultContentConfiguration()
        configuration.text = category?.capitalizingFirstLetter().replacingOccurrences(of: "-", with: " ")
        configuration.textProperties.numberOfLines = 0
        configuration.textProperties.font = .preferredFont(forTextStyle: .body)
        configuration.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 16)
        cell.contentConfiguration = configuration
        cell.accessoryType = category == selectedCategory ? .checkmark : .disclosureIndicator
        cell.tintColor = ColorLayout.default_orange
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard coordinator.categories.indices.contains(indexPath.row),
              let category = coordinator.categories[indexPath.row].category,
              !ContentFilter.current.hides(category) else { return }
        selectedCategory = category
        searchBar.resignFirstResponder()
        tabDelegate?.searchForCategory(category: category)
        navigationController?.popViewController(animated: true)
    }
}

extension CategoriesViewController: CategoriesViewDelegate {
    func reloadView() {
        loading = false
        lastError = nil
        tableView.refreshControl?.endRefreshing()
        tableView.reloadData()
        updateStatus()
        if !restoredPosition, coordinator.filter.isEmpty,
           let selected = selectedCategory, let index = coordinator.categories.firstIndex(where: { $0.category == selected }) {
            restoredPosition = true
            tableView.layoutIfNeeded()
            tableView.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: false)
        }
    }

    func onError(message: Error) {
        loading = false
        lastError = message.localizedDescription
        tableView.refreshControl?.endRefreshing()
        tableView.reloadData()
        updateStatus()
    }
}
