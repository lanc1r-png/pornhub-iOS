//
//  ChannelViewController.swift
//  ICO-visualizer
//
//  Uploader (channel / model / user) page: header, sorting and an endless two-column video grid.
//

import UIKit
import SDWebImage
import SafariServices

private final class OwnerVideoCell: UICollectionViewCell {
    static let reuseId = "OwnerVideoCell"

    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let viewsLabel = UILabel()
    private let durationLabel = UILabel()
    private let durationBadge = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.applyCardStyle(cornerRadius: 16)
        contentView.backgroundColor = DesignTokens.card

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = 14
        imageView.backgroundColor = DesignTokens.placeholder

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .preferredFont(forTextStyle: .subheadline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2

        viewsLabel.translatesAutoresizingMaskIntoConstraints = false
        viewsLabel.font = .preferredFont(forTextStyle: .caption1)
        viewsLabel.adjustsFontForContentSizeCategory = true
        viewsLabel.textColor = UIColor.white.withAlphaComponent(0.6)

        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        durationLabel.textColor = .white

        contentView.addSubview(imageView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(viewsLabel)
        contentView.addSubview(durationLabel)
        durationBadge.translatesAutoresizingMaskIntoConstraints = false
        durationBadge.backgroundColor = UIColor.black.withAlphaComponent(0.82)
        durationBadge.layer.cornerRadius = 6
        durationBadge.isUserInteractionEnabled = false
        contentView.insertSubview(durationBadge, belowSubview: durationLabel)
        NSLayoutConstraint.activate([
            durationBadge.topAnchor.constraint(equalTo: durationLabel.topAnchor, constant: -3),
            durationBadge.bottomAnchor.constraint(equalTo: durationLabel.bottomAnchor, constant: 3),
            durationBadge.leadingAnchor.constraint(equalTo: durationLabel.leadingAnchor, constant: -5),
            durationBadge.trailingAnchor.constraint(equalTo: durationLabel.trailingAnchor, constant: 5)
        ])
        isAccessibilityElement = true
        accessibilityTraits = [.button]

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: 9.0 / 16.0),
            durationLabel.trailingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: -14),
            durationLabel.bottomAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -10),
            titleLabel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            viewsLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            viewsLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            viewsLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func rowHeight(for traits: UITraitCollection) -> CGFloat {
        6 + 8 + ceil(UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).lineHeight * 2)
            + 4 + ceil(UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: traits).lineHeight) + 10
    }

    func configure(_ video: OwnerVideo) {
        titleLabel.text = video.title
        viewsLabel.text = video.views.isEmpty ? "" : "\(video.views) " + "Views".localized
        durationLabel.text = video.duration
        durationBadge.isHidden = video.duration.isEmpty
        durationLabel.isHidden = video.duration.isEmpty
        accessibilityLabel = video.title
        accessibilityValue = [video.views, video.duration].filter { !$0.isEmpty }.joined(separator: ", ")
        imageView.sd_cancelCurrentImageLoad()
        imageView.image = nil
        if let thumb = video.thumb {
            imageView.sd_setImage(with: thumb, placeholderImage: nil, options: [.retryFailed, .scaleDownLargeImages], completed: nil)
        } else {
            imageView.sd_cancelCurrentImageLoad()
            imageView.image = nil
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.sd_cancelCurrentImageLoad()
        imageView.image = nil
        titleLabel.text = nil
        viewsLabel.text = nil
        durationLabel.text = nil
        accessibilityLabel = nil
        accessibilityValue = nil
    }

    override var isHighlighted: Bool {
        didSet {
            guard !UIAccessibility.isReduceMotionEnabled else { alpha = isHighlighted ? 0.75 : 1; return }
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }
}

final class ChannelViewController: UIViewController {

    private let owner: VideoOwner
    private var listRequest: RequestHandle?
    private var itemRequest: RequestHandle?
    private weak var tabDelegate: TabBarViewControllerDelegate?

    private var items: [OwnerVideo] = []
    private var sort: OwnerSort = .popular
    private var page = 1
    private var loading = false
    private var ended = false
    private var generation = 0
    private var opening = false
    private var pageFailed = false
    private var previousWidth: CGFloat = 0
    private let retryButton = UIButton(type: .system)
    private let statusRow = UIStackView()
    private var collapsedStatusHeight: NSLayoutConstraint?

    private weak var profileHeader: UIStackView?
    private let segmented = UISegmentedControl(items: OwnerSort.allCases.map { $0.title })
    private let spinner = UIActivityIndicatorView(style: .large)
    private let emptyLabel = UILabel()
    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 4, left: 16, bottom: 40, right: 16)
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.showsVerticalScrollIndicator = false
        view.translatesAutoresizingMaskIntoConstraints = false
        view.register(OwnerVideoCell.self, forCellWithReuseIdentifier: OwnerVideoCell.reuseId)
        view.dataSource = self
        view.delegate = self
        return view
    }()

    init(owner: VideoOwner, delegate: TabBarViewControllerDelegate?) {
        self.owner = owner
        self.tabDelegate = delegate
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func present(from presenter: UIViewController, owner: VideoOwner, delegate: TabBarViewControllerDelegate?) {
        let controller = ChannelViewController(owner: owner, delegate: delegate)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.navigationBar.tintColor = ColorLayout.default_orange
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            if #available(iOS 16.0, *) { sheet.preferredCornerRadius = 32 }
        }
        presenter.present(navigation, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = ColorLayout.default_background
        title = "Channel".localized
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
        buildLayout()
        NotificationCenter.default.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        let refresh = UIRefreshControl()
        refresh.tintColor = .white
        refresh.addTarget(self, action: #selector(retryCatalog), for: .valueChanged)
        collectionView.refreshControl = refresh
        collectionView.alwaysBounceVertical = true
        load(reset: true)
    }

    private func buildLayout() {
        // Avatar
        let avatar = UIView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.backgroundColor = ColorLayout.default_orange.withAlphaComponent(0.2)
        avatar.layer.cornerRadius = 32
        avatar.layer.borderWidth = 2
        avatar.layer.borderColor = ColorLayout.default_orange.cgColor
        let initial = UILabel()
        initial.translatesAutoresizingMaskIntoConstraints = false
        initial.text = String(owner.name.prefix(1)).uppercased()
        initial.font = UIFont.systemFont(ofSize: 28, weight: .bold)
        initial.textColor = ColorLayout.default_orange
        avatar.addSubview(initial)
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 64),
            avatar.heightAnchor.constraint(equalToConstant: 64),
            initial.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            initial.centerYAnchor.constraint(equalTo: avatar.centerYAnchor)
        ])

        // Name + counters
        let name = UILabel()
        name.text = owner.name
        name.numberOfLines = 0
        name.font = .preferredFont(forTextStyle: .title2)
        name.adjustsFontForContentSizeCategory = true
        name.textColor = .white
        let caption = UILabel()
        caption.text = [owner.subscribers, owner.videosCount].compactMap { $0 }.joined(separator: " · ")
        caption.font = .preferredFont(forTextStyle: .subheadline)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = UIColor.white.withAlphaComponent(0.6)
        caption.numberOfLines = 0
        caption.isHidden = (caption.text ?? "").isEmpty
        let text = UIStackView(arrangedSubviews: [name, caption])
        text.axis = .vertical
        text.spacing = 4

        // Open on site
        let siteButton = UIButton(type: .system)
        var config = Glass.buttonConfiguration()
        config.image = UIImage(systemName: "safari", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        siteButton.configuration = config
        siteButton.addAction(UIAction { [weak self] _ in
            guard let self = self, let url = self.owner.siteURL else { return }
            self.present(SFSafariViewController(url: url), animated: true)
        }, for: .touchUpInside)
        siteButton.setContentHuggingPriority(.required, for: .horizontal)
        siteButton.accessibilityLabel = "Open on Site".localized
        siteButton.isEnabled = owner.siteURL != nil
        siteButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        siteButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let header = UIStackView(arrangedSubviews: [avatar, text, siteButton])
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        header.axis = accessible ? .vertical : .horizontal
        header.spacing = 14
        header.alignment = accessible ? .leading : .center
        profileHeader = header
        header.translatesAutoresizingMaskIntoConstraints = false

        // Sort
        segmented.selectedSegmentIndex = 0
        segmented.selectedSegmentTintColor = ColorLayout.default_orange
        segmented.setTitleTextAttributes([.foregroundColor: UIColor.white.withAlphaComponent(0.65), .font: UIFont.systemFont(ofSize: 14, weight: .semibold)], for: .normal)
        segmented.setTitleTextAttributes([.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 14, weight: .bold)], for: .selected)
        segmented.addTarget(self, action: #selector(onSortChange), for: .valueChanged)
        segmented.translatesAutoresizingMaskIntoConstraints = false

        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.text = "No data found".localized
        emptyLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        retryButton.setTitle("Retry loading".localized, for: .normal)
        retryButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        retryButton.titleLabel?.adjustsFontForContentSizeCategory = true
        let retryHeight = retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        retryHeight.priority = .defaultHigh
        retryHeight.isActive = true
        retryButton.addTarget(self, action: #selector(retryPage), for: .touchUpInside)
        statusRow.axis = .vertical
        statusRow.alignment = .center
        statusRow.spacing = 4
        statusRow.translatesAutoresizingMaskIntoConstraints = false
        statusRow.addArrangedSubview(emptyLabel)
        statusRow.addArrangedSubview(retryButton)
        statusRow.isHidden = true
        retryButton.isHidden = true
        collapsedStatusHeight = statusRow.heightAnchor.constraint(equalToConstant: 0)
        collapsedStatusHeight?.isActive = true

        view.addSubview(header)
        view.addSubview(segmented)
        view.addSubview(collectionView)
        view.addSubview(spinner)
        view.addSubview(statusRow)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            segmented.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            segmented.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            segmented.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            segmented.heightAnchor.constraint(equalToConstant: 38),
            statusRow.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 8),
            statusRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            statusRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: statusRow.widthAnchor),
            collectionView.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: 4),
            collectionView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            spinner.centerXAnchor.constraint(equalTo: collectionView.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: collectionView.topAnchor, constant: 40)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = collectionView.bounds.width
        if abs(width - previousWidth) > 1 {
            previousWidth = width
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            collectionView.collectionViewLayout.invalidateLayout()
            let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            profileHeader?.axis = accessible ? .vertical : .horizontal
            profileHeader?.alignment = accessible ? .leading : .center
        }
    }

    private func showStatus(_ message: String?, retry: Bool = false) {
        emptyLabel.text = message
        emptyLabel.isHidden = message == nil
        retryButton.isHidden = !retry
        let hidden = message == nil && !retry
        statusRow.isHidden = hidden
        collapsedStatusHeight?.isActive = hidden
    }

    @objc private func close() {
        generation += 1
        listRequest?.cancel()
        itemRequest?.cancel()
        dismiss(animated: true)
    }

    @objc private func filtersChanged() {
        load(reset: true)
    }

    @objc private func retryPage() {
        guard !loading else { return }
        pageFailed = false
        load(reset: false)
    }

    deinit {
        listRequest?.cancel()
        itemRequest?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func retryCatalog() {
        guard !loading else { collectionView.refreshControl?.endRefreshing(); return }
        load(reset: true)
    }

    // MARK: Loading

    @objc private func onSortChange() {
        sort = OwnerSort(rawValue: segmented.selectedSegmentIndex) ?? .popular
        load(reset: true)
    }

    private func load(reset: Bool, skips: Int = 0) {
        if reset {
            listRequest?.cancel()
            itemRequest?.cancel()
            opening = false
            generation += 1
            items = []
            page = 1
            ended = false
            loading = false
            pageFailed = false
            collectionView.reloadData()
            collectionView.setContentOffset(.zero, animated: false)
        }
        guard !loading, !ended, !pageFailed else { return }
        loading = true
        showStatus(nil)
        if items.isEmpty { spinner.startAnimating() }
        let gen = generation
        listRequest = VideoScraper.loadOwnerVideos(owner: owner, sort: sort, page: page) { [weak self] result in
            guard let self = self, gen == self.generation else { return }
            self.loading = false
            self.spinner.stopAnimating()
            self.collectionView.refreshControl?.endRefreshing()
            self.listRequest = nil
            let videos: [OwnerVideo]
            switch result {
            case .success(let value): videos = value
            case .failure(let error):
                self.pageFailed = true
                self.showStatus(error.localizedDescription, retry: true)
                return
            }
            var known = Set(self.items.map { $0.key })
            let filter = ContentFilter.current
            let candidates = videos.filter { known.insert($0.key).inserted }
            let fresh = candidates.filter { !filter.hides($0.title) && !filter.hides($0.labels) }
            if fresh.isEmpty && !candidates.isEmpty && skips < 3 {
                self.page += 1
                self.load(reset: false, skips: skips + 1)
                return
            }
            if fresh.isEmpty {
                self.ended = true
                self.showStatus(self.items.isEmpty ? "No data found".localized : nil)
                return
            }
            let start = self.items.count
            self.items.append(contentsOf: fresh)
            self.page += 1
            if start == 0 {
                self.collectionView.reloadData()
            } else {
                let paths = (start..<self.items.count).map { IndexPath(item: $0, section: 0) }
                self.collectionView.insertItems(at: paths)
            }
        }
    }
}

extension ChannelViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: OwnerVideoCell.reuseId, for: indexPath) as! OwnerVideoCell
        cell.configure(items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let inset: CGFloat = 16
        let columns: CGFloat = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1 : (collectionView.bounds.width >= 700 ? 3 : 2)
        let width = max(1, floor((collectionView.bounds.width - inset * 2 - 10 * (columns - 1)) / columns))
        let imageWidth = max(1, width - 12)
        return CGSize(width: width, height: ceil(imageWidth * 9.0 / 16.0) + OwnerVideoCell.rowHeight(for: traitCollection))
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if indexPath.item >= items.count - 4, !pageFailed, view.window != nil { load(reset: false) }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard !opening, items.indices.contains(indexPath.item) else { return }
        let item = items[indexPath.item]
        guard !ContentFilter.current.hides(item.title), !ContentFilter.current.hides(item.labels) else { return }
        opening = true
        let gen = generation
        itemRequest = APIService.shared.getVideoById(id: item.key) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, self.generation == gen else { return }
                self.opening = false
                self.itemRequest = nil
                guard self.view.window != nil else { return }
                let video: Video?
                switch result {
                case .success(let full): video = full
                case .failure:
                    let filter = ContentFilter.current
                    guard !filter.hideGay && !filter.hideTrans else {
                        self.showStatus("Could not verify video metadata".localized, retry: self.pageFailed)
                        return
                    }
                    video = item.asVideo
                }
                guard let video = video else { return }
                if ContentFilter.current.hides(video) {
                    if let position = self.items.firstIndex(where: { $0.key == item.key }) {
                        self.items.remove(at: position)
                        self.collectionView.reloadData()
                    }
                    return
                }
                VideoDetailViewController.present(from: self, video: video, delegate: self.tabDelegate)
            }
        }
    }
}
