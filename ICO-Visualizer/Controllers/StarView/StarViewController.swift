import UIKit
import SDWebImage
import SafariServices

private final class ProfilePhotoCell: UICollectionViewCell {
    static let reuseID = "ProfilePhotoCell"
    private let image = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        image.translatesAutoresizingMaskIntoConstraints = false
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        image.layer.cornerRadius = 12
        image.backgroundColor = DesignTokens.placeholder
        contentView.addSubview(image)
        NSLayoutConstraint.activate([
            image.topAnchor.constraint(equalTo: contentView.topAnchor),
            image.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            image.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            image.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("Programmatic photo") }

    func configure(_ url: String, index: Int) {
        image.sd_cancelCurrentImageLoad()
        image.image = nil
        if let source = ReelPlaybackPolicy.validURL(url) {
            image.sd_setImage(with: source, placeholderImage: nil, options: [.scaleDownLargeImages], completed: nil)
        }
        accessibilityLabel = String(format: "Photo %d".localized, index + 1)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        image.sd_cancelCurrentImageLoad()
        image.image = nil
    }
}

/// One full-size photo at a time; the gallery never builds gesture recognizers
/// or preloads an entire album for every reusable thumbnail.
private final class ProfileGalleryController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let urls: [String]
    private var index: Int
    private let scroll = UIScrollView()
    private let image = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let retry = UIButton(type: .system)
    private var generation = UUID()
    private lazy var previousPhotoButton = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), style: .plain, target: self, action: #selector(previousPhoto))
    private lazy var nextPhotoButton = UIBarButtonItem(image: UIImage(systemName: "chevron.right"), style: .plain, target: self, action: #selector(nextPhoto))

    init(urls: [String], index: Int) {
        self.urls = urls
        self.index = min(max(0, index), max(0, urls.count - 1))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic gallery") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
        navigationItem.rightBarButtonItems = [nextPhotoButton, previousPhotoButton]
        previousPhotoButton.accessibilityLabel = "Previous photo".localized
        nextPhotoButton.accessibilityLabel = "Next photo".localized

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.delegate = self
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        image.translatesAutoresizingMaskIntoConstraints = false
        image.contentMode = .scaleAspectFit
        image.isAccessibilityElement = true
        scroll.addSubview(image)
        view.addSubview(scroll)
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        retry.setTitle("Retry loading".localized, for: .normal)
        retry.titleLabel?.font = .preferredFont(forTextStyle: .body)
        retry.titleLabel?.adjustsFontForContentSizeCategory = true
        retry.addTarget(self, action: #selector(loadPhoto), for: .touchUpInside)
        retry.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(retry)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            image.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            image.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            image.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            image.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            image.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            image.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            spinner.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            retry.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            retry.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            retry.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.delegate = self
            scroll.addGestureRecognizer(swipe)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        loadPhoto()
    }

    @objc private func loadPhoto() {
        guard urls.indices.contains(index), let url = ReelPlaybackPolicy.validURL(urls[index]) else { return }
        image.sd_cancelCurrentImageLoad()
        scroll.setZoomScale(1, animated: false)
        image.image = nil
        generation = UUID()
        let id = generation
        retry.isHidden = true
        spinner.startAnimating()
        title = "\(index + 1) / \(urls.count)"
        image.accessibilityLabel = String(format: "Photo %d".localized, index + 1)
        previousPhotoButton.isEnabled = index > 0
        nextPhotoButton.isEnabled = index + 1 < urls.count
        // Render the URL actually provided by the source, without additional resizing.
        image.sd_setImage(with: url, placeholderImage: nil, options: [.retryFailed, .avoidAutoSetImage], completed: { [weak self] value, _, _, _ in
            guard let self = self, self.generation == id else { return }
            self.spinner.stopAnimating()
            self.image.image = value
            self.retry.isHidden = value != nil
        })
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { scroll.zoomScale <= 1.01 }
    @objc private func previousPhoto() { guard index > 0 else { return }; index -= 1; loadPhoto() }
    @objc private func nextPhoto() { guard index + 1 < urls.count else { return }; index += 1; loadPhoto() }
    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        if gesture.direction == .left { nextPhoto() } else { previousPhoto() }
    }
    @objc private func close() { dismiss(animated: true) }
    @objc private func filtersChanged() { image.sd_cancelCurrentImageLoad(); dismiss(animated: false) }
    deinit { image.sd_cancelCurrentImageLoad(); NotificationCenter.default.removeObserver(self) }
}

final class StarViewController: BaseViewController {
    var star: Star!
    var videosCompleted = false
    private var coordinator: StarViewCoordinator!
    private let avatar = UIImageView()
    private let label = UILabel()
    private let count = UILabel()
    private let header = UIStackView()
    private let segmented = UISegmentedControl(items: ["Videos".localized, "Photos".localized])
    private let statusLabel = UILabel()
    private let retry = UIButton(type: .system)
    private let status = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var videoLoading = false
    private var photoLoading = false
    private var videoError: String?
    private var photoError: String?
    private var photosRequested = false
    private var previousWidth: CGFloat = 0

    private var showingPhotos: Bool { segmented.selectedSegmentIndex == 1 }
    private var videos: [Video] { coordinator.star.starVideos ?? [] }

    override func viewDidLoad() {
        super.viewDidLoad()
        coordinator = StarViewCoordinator(self)
        title = star.starName ?? "Pornstars".localized
        collectionView.register(HomeVideoCardCell.self, forCellWithReuseIdentifier: HomeVideoCardCell.reuseIdentifier)
        collectionView.register(ProfilePhotoCell.self, forCellWithReuseIdentifier: ProfilePhotoCell.reuseID)
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.alwaysBounceVertical = true
        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.estimatedItemSize = .zero
            layout.sectionInset = UIEdgeInsets(top: 8, left: 12, bottom: 12, right: 12)
            layout.minimumLineSpacing = 10
            layout.minimumInteritemSpacing = 8
        }
        buildHeader()
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(refreshCurrent), for: .valueChanged)
        collectionView.refreshControl = refresh
        NotificationCenter.default.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(bookmarksChanged), name: .didUpdateBookmarks, object: nil)
        updateBookmark()
        loadCurrent()
    }

    private func buildHeader() {
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.contentMode = .scaleAspectFill
        avatar.clipsToBounds = true
        avatar.layer.cornerRadius = 38
        avatar.backgroundColor = DesignTokens.placeholder
        avatar.tintColor = .secondaryLabel
        avatar.image = UIImage(systemName: "person.crop.circle")
        if let url = ReelPlaybackPolicy.validURL(star.starThumb) {
            avatar.sd_setImage(with: url, placeholderImage: avatar.image, options: [.scaleDownLargeImages], completed: nil)
            avatar.isUserInteractionEnabled = true
            avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openAvatar)))
            avatar.isAccessibilityElement = true
            avatar.accessibilityLabel = "Profile photo".localized
            avatar.accessibilityTraits = [.image, .button]
            avatar.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Open photo".localized, target: self, selector: #selector(accessibilityOpenAvatar))]
        }
        label.font = .preferredFont(forTextStyle: .title2)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.numberOfLines = 0
        label.text = star.starName
        label.accessibilityTraits.insert(.header)
        count.font = .preferredFont(forTextStyle: .subheadline)
        count.adjustsFontForContentSizeCategory = true
        count.textColor = .secondaryLabel
        count.numberOfLines = 0
        count.text = star.videosCountAll.map { $0 + " " + "Videos".localized }
        count.isHidden = count.text == nil
        let details = UIStackView(arrangedSubviews: [label, count])
        details.axis = .vertical
        details.spacing = 4
        header.addArrangedSubview(avatar)
        header.addArrangedSubview(details)
        header.spacing = 12
        header.alignment = .center
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 76),
            avatar.heightAnchor.constraint(equalToConstant: 76)
        ])

        segmented.selectedSegmentIndex = 0
        segmented.addTarget(self, action: #selector(changeMode), for: .valueChanged)
        segmented.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        retry.setTitle("Retry loading".localized, for: .normal)
        retry.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        retry.titleLabel?.adjustsFontForContentSizeCategory = true
        retry.addTarget(self, action: #selector(retryCurrent), for: .touchUpInside)
        let height = retry.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        height.priority = .defaultHigh
        height.isActive = true
        spinner.hidesWhenStopped = true
        status.axis = .vertical
        status.spacing = 4
        [statusLabel, retry, spinner].forEach { status.addArrangedSubview($0) }
        status.isHidden = true
        let controls = UIStackView(arrangedSubviews: [header, segmented, status])
        controls.axis = .vertical
        controls.spacing = 10
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        collectionTopConstraint?.isActive = false
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            controls.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            controls.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            collectionView.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: 4)
        ])
        updateHeaderAxis()
    }

    private func updateHeaderAxis() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        header.axis = accessible ? .vertical : .horizontal
        header.alignment = accessible ? .leading : .center
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isViewLoaded, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            updateHeaderAxis()
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if abs(collectionView.bounds.width - previousWidth) > 1 {
            previousWidth = collectionView.bounds.width
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    private func updateBookmark() {
        let saved = UserBookmakrs.shared.checkStarBookmarksCointain(star)
        let bookmark = UIBarButtonItem(image: UIImage(systemName: saved ? "bookmark.fill" : "bookmark"), style: .plain, target: self, action: #selector(toggleBookmark))
        bookmark.accessibilityLabel = "Bookmark".localized
        bookmark.accessibilityValue = saved ? "Saved".localized : nil
        let website = UIBarButtonItem(image: UIImage(systemName: "safari"), style: .plain, target: self, action: #selector(openSite))
        website.accessibilityLabel = "Open on Site".localized
        website.isEnabled = ReelPlaybackPolicy.validURL(star.starURL) != nil
        navigationItem.rightBarButtonItems = [bookmark, website]
    }

    @objc private func toggleBookmark() {
        if UserBookmakrs.shared.checkStarBookmarksCointain(star) { UserBookmakrs.shared.removeStarBookmark(star: star) }
        else { UserBookmakrs.shared.saveStarToBookmark(star: star) }
        updateBookmark()
    }

    @objc private func bookmarksChanged() {
        updateBookmark()
        if !showingPhotos { collectionView.reloadData() }
    }

    @objc private func openSite() {
        if let url = ReelPlaybackPolicy.validURL(star.starURL) { present(SFSafariViewController(url: url), animated: true) }
    }

    @objc private func openAvatar() {
        if let url = star.starThumb, ReelPlaybackPolicy.validURL(url) != nil { openGallery([url], index: 0) }
    }

    @objc private func accessibilityOpenAvatar() -> Bool {
        guard ReelPlaybackPolicy.validURL(star.starThumb) != nil else { return false }
        openAvatar()
        return true
    }

    private func openGallery(_ photos: [String], index: Int) {
        guard photos.indices.contains(index) else { return }
        let controller = ProfileGalleryController(urls: photos, index: index)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .fullScreen
        navigation.overrideUserInterfaceStyle = .dark
        present(navigation, animated: true)
    }

    @objc private func changeMode() {
        collectionView.reloadData()
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        if showingPhotos, !photosRequested { loadCurrent() }
        else { updateStatus() }
    }

    @objc private func refreshCurrent() {
        if showingPhotos {
            photoLoading = true
            photoError = nil
            photosRequested = true
            coordinator.resetImages(load: true)
        } else {
            videoLoading = true
            videoError = nil
            coordinator.resetVideos(load: true)
        }
        collectionView.reloadData()
        updateStatus()
    }

    @objc private func filtersChanged() {
        videoError = nil
        photoError = nil
        videoLoading = !showingPhotos
        photoLoading = showingPhotos
        photosRequested = showingPhotos
        coordinator.resetVideos(load: !showingPhotos)
        coordinator.resetImages(load: showingPhotos)
        collectionView.reloadData()
        updateStatus()
    }

    @objc private func retryCurrent() {
        if showingPhotos { photoError = nil } else { videoError = nil }
        loadCurrent()
    }

    private func loadCurrent() {
        if showingPhotos {
            guard !photoLoading, !coordinator.imagesEnded else { return }
            photosRequested = true
            photoLoading = true
            coordinator.loadImages()
        } else {
            guard !videoLoading, !videosCompleted else { return }
            videoLoading = true
            coordinator.loadVideos()
        }
        updateStatus()
    }

    private func updateStatus() {
        let loading = showingPhotos ? photoLoading : videoLoading
        let problem = showingPhotos ? photoError : videoError
        let empty = showingPhotos ? coordinator.images.isEmpty : videos.isEmpty
        let ended = showingPhotos ? coordinator.imagesEnded : videosCompleted
        statusLabel.text = problem ?? (empty && ended ? "No data found".localized : nil)
        statusLabel.isHidden = statusLabel.text == nil
        retry.isHidden = problem == nil
        if loading && empty { spinner.startAnimating() } else { spinner.stopAnimating() }
        status.isHidden = statusLabel.isHidden && retry.isHidden && !spinner.isAnimating
    }

    deinit {
        avatar.sd_cancelCurrentImageLoad()
        NotificationCenter.default.removeObserver(self)
    }
}

extension StarViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        showingPhotos ? coordinator.images.count : videos.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if showingPhotos {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ProfilePhotoCell.reuseID, for: indexPath) as! ProfilePhotoCell
            cell.configure(coordinator.images[indexPath.item], index: indexPath.item)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: HomeVideoCardCell.reuseIdentifier, for: indexPath) as! HomeVideoCardCell
        cell.configure(videos[indexPath.item], compact: false)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let columns: CGFloat = accessible ? 1 : (collectionView.bounds.width > 700 ? 3 : 2)
        let width = max(1, floor((collectionView.bounds.width - 24 - (columns - 1) * 8) / columns))
        return CGSize(width: width, height: showingPhotos ? width : HomeVideoCardCell.height(for: width, compact: false))
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if showingPhotos {
            openGallery(coordinator.images, index: indexPath.item)
        } else if videos.indices.contains(indexPath.item) {
            VideoDetailViewController.present(from: self, video: videos[indexPath.item], delegate: tabDelegate)
        }
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        let count = showingPhotos ? coordinator.images.count : videos.count
        if count > 0, indexPath.item >= count - 4, (showingPhotos ? photoError : videoError) == nil {
            loadCurrent()
        }
    }
}

extension StarViewController: StarViewControllerDelegate {
    func getStar() -> Star { star }
    func setupErrorMessage(message: String) { reloadView(message) }

    func reloadView(_ message: String?) {
        videoLoading = false
        videoError = videosCompleted && videos.isEmpty ? nil : message
        if !showingPhotos {
            collectionView.refreshControl?.endRefreshing()
            collectionView.reloadData()
            updateStatus()
        }
    }

    func reloadImages(_ message: String?) {
        photoLoading = false
        photoError = coordinator.imagesEnded && coordinator.images.isEmpty ? nil : message
        if showingPhotos {
            collectionView.refreshControl?.endRefreshing()
            collectionView.reloadData()
            updateStatus()
        }
    }
}
