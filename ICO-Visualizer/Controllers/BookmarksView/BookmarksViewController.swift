import UIKit
import SDWebImage

/// Shared, non-destructive library actions for the catalog and video detail.
enum LibraryUI {
    static func report(_ error: Error, on presenter: UIViewController) {
        let alert = UIAlertController(title: "Library".localized, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
        presenter.present(alert, animated: true)
    }

    static func feedback(_ message: String, on presenter: UIViewController) {
        let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
        presenter.present(alert, animated: true)
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "—" }
        let value = Int(seconds)
        if value >= 3600 { return String(value / 3600) + ":" + String(format: "%02d:%02d", (value / 60) % 60, value % 60) }
        return String(value / 60) + ":" + String(format: "%02d", value % 60)
    }

    static func askName(on presenter: UIViewController, existing: String? = nil, completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: (existing == nil ? "New collection" : "Rename collection").localized,
                                      message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Collection name".localized
            field.text = existing
            field.autocapitalizationType = .sentences
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        alert.addAction(UIAlertAction(title: "Save".localized, style: .default) { [weak alert] _ in
            completion(alert?.textFields?.first?.text ?? "")
        })
        presenter.present(alert, animated: true)
    }

    static func chooseCollection(on presenter: UIViewController, videos: [Video], completion: (() -> Void)? = nil) {
        guard !videos.isEmpty else { return }
        do {
            let collections = try LibraryStore.shared.snapshot().collections
            let chooser = UIAlertController(title: "Add to collection".localized, message: nil, preferredStyle: .alert)
            for collection in collections {
                chooser.addAction(UIAlertAction(title: collection.name, style: .default) { [weak presenter] _ in
                    guard let presenter = presenter else { return }
                    do { try LibraryStore.shared.add(videos, to: collection.id); completion?() }
                    catch { report(error, on: presenter) }
                })
            }
            chooser.addAction(UIAlertAction(title: "New collection".localized, style: .default) { [weak presenter] _ in
                guard let presenter = presenter else { return }
                askName(on: presenter) { [weak presenter] title in
                    guard let presenter = presenter else { return }
                    do { try LibraryStore.shared.createCollection(name: title, videos: videos); completion?() }
                    catch { report(error, on: presenter) }
                }
            })
            chooser.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
            presenter.present(chooser, animated: true)
        } catch { report(error, on: presenter) }
    }
}

final class LibraryRowCell: UITableViewCell {
    static let reuseID = "LibraryRowCell"
    private let thumbnail = UIImageView()
    private let name = UILabel()
    private let caption = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        thumbnail.contentMode = .scaleAspectFit
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 9
        thumbnail.backgroundColor = .tertiarySystemFill
        thumbnail.tintColor = .secondaryLabel
        thumbnail.isAccessibilityElement = false
        thumbnail.translatesAutoresizingMaskIntoConstraints = false
        name.font = .preferredFont(forTextStyle: .body)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 0
        name.textColor = .label
        caption.font = .preferredFont(forTextStyle: .caption1)
        caption.adjustsFontForContentSizeCategory = true
        caption.numberOfLines = 0
        caption.textColor = .secondaryLabel
        let text = UIStackView(arrangedSubviews: [name, caption])
        text.axis = .vertical
        text.spacing = 4
        let stack = UIStackView(arrangedSubviews: [thumbnail, text])
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            thumbnail.widthAnchor.constraint(equalToConstant: 72),
            thumbnail.heightAnchor.constraint(equalToConstant: 54),
            stack.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor)
        ])
        accessoryType = .disclosureIndicator
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("Programmatic cell") }

    func configure(title: String, subtitle: String?, image: String?, symbol: String) {
        thumbnail.sd_cancelCurrentImageLoad()
        let placeholder = UIImage(systemName: symbol)
        thumbnail.image = placeholder
        thumbnail.contentMode = .scaleAspectFit
        if let url = ReelPlaybackPolicy.validURL(image) {
            thumbnail.contentMode = .scaleAspectFill
            thumbnail.sd_setImage(with: url, placeholderImage: placeholder, options: [.scaleDownLargeImages], completed: nil)
        }
        name.text = title
        caption.text = subtitle
        caption.isHidden = subtitle?.isEmpty != false
        accessibilityLabel = title
        accessibilityValue = subtitle
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumbnail.sd_cancelCurrentImageLoad()
        thumbnail.image = nil
        accessibilityLabel = nil
        accessibilityValue = nil
    }
}

final class BookmarksViewController: UITableViewController, UISearchResultsUpdating {
    weak var tabDelegate: TabBarViewControllerDelegate?

    private enum Mode: Equatable {
        case bookmarks, watchLater, collections, collection(UUID), history, continuing, moments, performers
        var title: String {
            switch self {
            case .bookmarks: return "Bookmarks"
            case .watchLater: return "Watch later"
            case .collections, .collection: return "Collections"
            case .history: return "Viewing history"
            case .continuing: return "Continue watching"
            case .moments: return "Saved moments"
            case .performers: return "Pornstars"
            }
        }
        var symbol: String {
            switch self {
            case .bookmarks: return "bookmark"
            case .watchLater: return "clock"
            case .collections, .collection: return "folder"
            case .history: return "clock.arrow.circlepath"
            case .continuing: return "play.circle"
            case .moments: return "flag"
            case .performers: return "person.2"
            }
        }
    }

    private enum Row {
        case video(Video), collection(VideoCollection), history(ViewingEntry), moment(VideoMoment), star(Star)
        var video: Video? {
            switch self {
            case .video(let item): return item
            case .history(let item): return item.video
            case .moment(let item): return item.video
            default: return nil
            }
        }
        var star: Star? { if case .star(let item) = self { return item }; return nil }
        var title: String {
            if let video = video { return video.title ?? "Video".localized }
            switch self {
            case .collection(let item): return item.name
            case .star(let item): return item.starName ?? "Pornstars".localized
            default: return ""
            }
        }
        func matches(_ query: String) -> Bool {
            guard !query.isEmpty else { return true }
            var terms = [title]
            if let video = video {
                terms += (video.pornstars ?? []).compactMap { $0.pornstarName }
                terms += (video.tags ?? []).compactMap { $0.tagName }
                terms += (video.categories ?? []).compactMap { $0.category }
            }
            return terms.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    private let modes: [Mode] = [.bookmarks, .watchLater, .collections, .continuing, .history, .moments, .performers]
    private var mode: Mode = .bookmarks
    private var rows: [Row] = []
    private var collectionName: String?
    private var loadError: String?
    private var query = ""
    private let search = UISearchController(searchResultsController: nil)
    private var settingsItem: UIBarButtonItem?

    func setSettingsItem(_ item: UIBarButtonItem) {
        settingsItem = item
        if isViewLoaded { updateNavigation() }
    }

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Programmatic library") }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = ColorLayout.default_background
        tableView.register(LibraryRowCell.self, forCellReuseIdentifier: LibraryRowCell.reuseID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 82
        tableView.allowsMultipleSelectionDuringEditing = true
        tableView.keyboardDismissMode = .onDrag
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search library".localized
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = true
        definesPresentationContext = true
        settingsItem = settingsItem ?? navigationItem.rightBarButtonItem
        let center = NotificationCenter.default
        for name in [Notification.Name.didUpdateBookmarks, .libraryDidChange, .viewingHistoryDidChange] {
            center.addObserver(self, selector: #selector(dataChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func dataChanged(_ notification: Notification) {
        guard viewIfLoaded?.window != nil, !isEditing,
              navigationController?.topViewController === self else { return }
        if notification.name == .viewingHistoryDidChange && mode != .history && mode != .continuing { return }
        refresh()
    }

    @objc private func filtersChanged() {
        if isEditing { setEditing(false, animated: false) }
        refresh()
    }

    private func selectMode(_ next: Mode) {
        if isEditing { setEditing(false, animated: false) }
        mode = next
        query = ""
        search.searchBar.text = nil
        search.isActive = false
        refresh()
        tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let value = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard value != query else { return }
        if isEditing { setEditing(false, animated: false) }
        query = value
        refresh()
    }

    private func refresh() {
        let filter = ContentFilter.current
        let store = LibraryStore.shared
        collectionName = nil
        loadError = nil
        var source: [Row] = []
        do {
            switch mode {
            case .bookmarks:
                guard UserBookmakrs.shared.videoDataReadable else { throw LibraryStore.StoreError.unavailable }
                source = UserBookmakrs.shared.getVideosBookmarks().reversed().filter { !filter.hides($0) }.map(Row.video)
            case .performers:
                guard UserBookmakrs.shared.starDataReadable else { throw LibraryStore.StoreError.unavailable }
                source = UserBookmakrs.shared.getStarsBookmarks().reversed().map(Row.star)
            case .watchLater:
                source = try store.snapshot().watchLater.filter { !filter.hides($0) }.map(Row.video)
            case .collections:
                source = try store.snapshot().collections.map(Row.collection)
            case .collection(let id):
                guard let saved = try store.snapshot().collections.first(where: { $0.id == id }) else {
                    mode = .collections
                    refresh()
                    return
                }
                collectionName = saved.name
                source = saved.videos.filter { !filter.hides($0) }.map(Row.video)
            case .history, .continuing:
                source = try store.historySnapshot().filter {
                    !filter.hides($0.video) && (mode != .continuing || (!$0.completed && $0.position != nil))
                }.map(Row.history)
            case .moments:
                source = try store.snapshot().moments.filter { !filter.hides($0.video) }.map(Row.moment)
            }
        } catch { loadError = "Could not read or save library".localized }
        rows = source.filter { $0.matches(query) }
        title = collectionName ?? mode.title.localized
        updateNavigation()
        updateEmptyState()
        tableView.reloadData()
    }

    private func updateEmptyState() {
        if !rows.isEmpty { tableView.backgroundView = nil; return }
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        if let error = loadError { label.text = error }
        else if !query.isEmpty { label.text = "No matching items".localized }
        else if (mode == .history || mode == .continuing) && !PlaybackPreferences.current.historyEnabled {
            label.text = "Viewing history is disabled. Enable it in Settings.".localized
        } else { label.text = "No saved items".localized }
        let container = UIView()
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24)
        ])
        tableView.backgroundView = container
    }

    private func updateNavigation() {
        let modeMenu = UIMenu(children: modes.map { item in
            UIAction(title: item.title.localized, image: UIImage(systemName: item.symbol),
                     state: mode == item || (item == .collections && collectionName != nil) ? .on : .off) { [weak self] _ in
                self?.selectMode(item)
            }
        } + [UIAction(title: "New collection".localized, image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
            self?.newCollection()
        }])
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: nil, image: UIImage(systemName: "line.3.horizontal.decrease.circle"),
                                                           primaryAction: nil, menu: modeMenu)
        navigationItem.leftBarButtonItem?.accessibilityLabel = "Library sections".localized
        navigationItem.leftBarButtonItem?.isEnabled = !isEditing
        var right: [UIBarButtonItem] = []
        if isEditing {
            right.append(UIBarButtonItem(title: "Done".localized, style: .done, target: self, action: #selector(toggleEditing)))
            right.append(UIBarButtonItem(title: "Actions".localized, image: nil, primaryAction: nil, menu: selectionMenu()))
            right.last?.isEnabled = !(tableView.indexPathsForSelectedRows ?? []).isEmpty
        } else {
            if let item = settingsItem { right.append(item) }
            if mode != .collections && !rows.isEmpty {
                right.append(UIBarButtonItem(title: "Select".localized, style: .plain, target: self, action: #selector(toggleEditing)))
            } else if mode == .collections {
                right.append(UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(newCollection)))
            }
        }
        navigationItem.rightBarButtonItems = right
    }

    @objc private func newCollection() {
        LibraryUI.askName(on: self) { [weak self] name in
            guard let self = self else { return }
            do { let id = try LibraryStore.shared.createCollection(name: name); self.selectMode(.collection(id)) }
            catch { LibraryUI.report(error, on: self) }
        }
    }

    @objc private func toggleEditing() {
        if !isEditing { search.searchBar.resignFirstResponder() }
        setEditing(!isEditing, animated: !UIAccessibility.isReduceMotionEnabled)
        if !isEditing { refresh() } else { updateNavigation() }
    }

    private func selectedRows() -> [Row] {
        (tableView.indexPathsForSelectedRows ?? []).compactMap { rows.indices.contains($0.row) ? rows[$0.row] : nil }
    }

    private func selectionMenu() -> UIMenu {
        let selected = selectedRows()
        var items: [UIAction] = []
        let videos = selected.compactMap { $0.video }
        if !videos.isEmpty {
            items.append(UIAction(title: "Watch later".localized, image: UIImage(systemName: "clock")) { [weak self] _ in
                self?.addLater(videos)
            })
            items.append(UIAction(title: "Add to collection".localized, image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
                guard let self = self else { return }
                LibraryUI.chooseCollection(on: self, videos: videos) { [weak self] in self?.endSelection() }
            })
        }
        items.append(UIAction(title: "Remove selected".localized, image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.confirmRemoval(selected)
        })
        return UIMenu(children: items)
    }

    private func endSelection() {
        if isEditing { setEditing(false, animated: false) }
        refresh()
    }

    private func addLater(_ videos: [Video]) {
        do { try LibraryStore.shared.addWatchLater(videos); endSelection() }
        catch { LibraryUI.report(error, on: self) }
    }

    private func confirmRemoval(_ selected: [Row]) {
        guard !selected.isEmpty else { return }
        let alert = UIAlertController(title: "Remove selected".localized,
                                      message: "Only items in the current section will be removed.".localized, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        alert.addAction(UIAlertAction(title: "Remove".localized, style: .destructive) { [weak self] _ in
            self?.remove(selected)
        })
        present(alert, animated: true)
    }

    private func remove(_ selected: [Row]) {
        let ids = Set(selected.compactMap { $0.video }.compactMap(LibraryStore.videoID))
        do {
            switch mode {
            case .bookmarks: try UserBookmakrs.shared.removeVideoBookmarks(ids: ids)
            case .performers: try UserBookmakrs.shared.removeStarBookmarks(names: Set(selected.compactMap { $0.star?.starName }))
            case .watchLater: try LibraryStore.shared.removeWatchLater(ids)
            case .collection(let id): try LibraryStore.shared.remove(ids, from: id)
            case .history, .continuing: try LibraryStore.shared.removeHistory(ids)
            case .moments:
                try LibraryStore.shared.removeMoments(Set(selected.compactMap { row -> UUID? in
                    if case .moment(let item) = row { return item.id }; return nil
                }))
            case .collections: break
            }
            endSelection()
        } catch { LibraryUI.report(error, on: self) }
    }

    private func collectionMenu(_ item: VideoCollection) -> UIMenu {
        let rename = UIAction(title: "Rename collection".localized, image: UIImage(systemName: "pencil")) { [weak self] _ in
            guard let self = self else { return }
            LibraryUI.askName(on: self, existing: item.name) { [weak self] name in
                guard let self = self else { return }
                do { try LibraryStore.shared.renameCollection(item.id, name: name); self.refresh() }
                catch { LibraryUI.report(error, on: self) }
            }
        }
        let remove = UIAction(title: "Delete collection".localized, image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            guard let self = self else { return }
            let alert = UIAlertController(title: "Delete collection".localized, message: "Other saved items will not be removed.".localized, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
            alert.addAction(UIAlertAction(title: "Delete".localized, style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                do { try LibraryStore.shared.deleteCollection(item.id); self.refresh() }
                catch { LibraryUI.report(error, on: self) }
            })
            self.present(alert, animated: true)
        }
        return UIMenu(children: [rename, remove])
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: LibraryRowCell.reuseID, for: indexPath) as! LibraryRowCell
        let row = rows[indexPath.row]
        if let video = row.video {
            var subtitle = video.duration
            if case .moment(let item) = row { subtitle = LibraryUI.duration(item.seconds) }
            if case .history(let item) = row {
                let position = item.position.map(LibraryUI.duration) ?? (item.completed ? "Finished".localized : "—")
                subtitle = position + " · " + DateFormatter.localizedString(from: item.date, dateStyle: .medium, timeStyle: .short)
            }
            cell.configure(title: row.title, subtitle: subtitle, image: video.thumb ?? video.defaultThumb, symbol: "play.rectangle")
        } else if case .star(let item) = row {
            cell.configure(title: row.title, subtitle: item.videosCountAll, image: item.starThumb, symbol: "person.crop.circle")
        } else if case .collection(let item) = row {
            let count = item.videos.filter { !ContentFilter.current.hides($0) }.count
            cell.configure(title: item.name, subtitle: String(format: "%d saved items".localized, count), image: nil, symbol: "folder")
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard rows.indices.contains(indexPath.row) else { return }
        if isEditing { updateNavigation(); return }
        tableView.deselectRow(at: indexPath, animated: true)
        let row = rows[indexPath.row]
        if let video = row.video, !ContentFilter.current.hides(video) {
            var position: Double?
            if case .moment(let moment) = row { position = moment.seconds }
            if case .history(let history) = row { position = history.position ?? (history.completed ? 0 : nil) }
            if search.isActive {
                search.isActive = false
                if let transition = search.transitionCoordinator ?? transitionCoordinator,
                   transition.animate(alongsideTransition: nil, completion: { [weak self] _ in
                       guard let self = self else { return }
                       VideoDetailViewController.present(from: self, video: video, delegate: self.tabDelegate, resumeAt: position)
                   }) { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    guard let self = self else { return }
                    VideoDetailViewController.present(from: self, video: video, delegate: self.tabDelegate, resumeAt: position)
                }
            } else {
                VideoDetailViewController.present(from: self, video: video, delegate: tabDelegate, resumeAt: position)
            }
        } else if case .collection(let item) = row {
            selectMode(.collection(item.id))
        } else if case .star(let item) = row, item.starName != nil {
            search.isActive = false
            let controller = StarViewController()
            controller.star = item
            controller.tabDelegate = tabDelegate
            navigationController?.pushViewController(controller, animated: true)
        }
    }

    override func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
        if isEditing { updateNavigation() }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        mode != .collections
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .none
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }

    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath,
                            point: CGPoint) -> UIContextMenuConfiguration? {
        guard !isEditing, rows.indices.contains(indexPath.row) else { return nil }
        let row = rows[indexPath.row]
        if case .collection(let item) = row {
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.collectionMenu(item) }
        }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            var actions: [UIAction] = []
            if let video = row.video {
                actions.append(UIAction(title: "Watch later".localized, image: UIImage(systemName: "clock")) { [weak self] _ in
                    self?.addLater([video])
                })
                actions.append(UIAction(title: "Add to collection".localized, image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
                    guard let self = self else { return }
                    LibraryUI.chooseCollection(on: self, videos: [video])
                })
            }
            actions.append(UIAction(title: "Remove".localized, image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.confirmRemoval([row]) })
            return UIMenu(children: actions)
        }
    }
}
