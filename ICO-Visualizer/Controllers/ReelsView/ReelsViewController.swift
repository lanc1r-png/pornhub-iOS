import UIKit
import AVFoundation
import SafariServices

final class ReelsViewController: BaseViewController {
    private enum Mode: Equatable { case feed, liked }
    private var mode: Mode = .feed
    private var coordinator: ReelsViewCoordinator!
    private let playback = ReelsPlaybackController()
    private let likesStore = ReelLikesStore.shared
    private var likedItems: [ReelElement] = []
    private var currentPage = 0
    private var feedPage = 0
    private var likedPage = 0
    private var visibleScreen = false
    private var paging = false
    private var modalOpen = false
    private var feedFailed = false
    private var storeFailed = false
    private var previousSize = CGSize.zero
    private var displayedQuality: ReelQuality?

    private let refresh = UIRefreshControl()
    private let initialSpinner = UIActivityIndicatorView(style: .large)
    private let sourceButton = UIButton(type: .system)
    private let qualityButton = UIButton(type: .system)
    private let likedButton = UIButton(type: .system)
    private let header = UIStackView()
    private let statusLabel = UILabel()
    private let statusButton = UIButton(type: .system)
    private let statusBox = UIStackView()

    override var bottomContentInset: CGFloat { 0 }
    private var items: [ReelElement] { mode == .feed ? coordinator.videos : likedItems }
    private var currentItem: ReelElement? { items.indices.contains(currentPage) ? items[currentPage] : nil }
    private var currentCell: ReelCollectionViewCell? {
        guard let item = currentItem,
              let cell = collectionView.cellForItem(at: IndexPath(item: currentPage, section: 0)) as? ReelCollectionViewCell,
              cell.representedID == item.identifier else { return nil }
        return cell
    }

    private var canPlay: Bool {
        guard visibleScreen, !modalOpen, !paging, viewIfLoaded?.window != nil,
              UIApplication.shared.applicationState == .active, presentedViewController == nil,
              navigationController?.presentedViewController == nil else { return false }
        if let tab = tabBarController, tab.selectedViewController !== navigationController { return false }
        return true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        coordinator = ReelsViewCoordinator(self)
        view.backgroundColor = .black
        collectionView.backgroundColor = .black
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.register(ReelCollectionViewCell.self, forCellWithReuseIdentifier: ReelCollectionViewCell.reuseID)
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.isPagingEnabled = true
        collectionView.isPrefetchingEnabled = false
        collectionView.showsVerticalScrollIndicator = false
        collectionView.delaysContentTouches = false
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .onDrag
        collectionTopConstraint?.isActive = false
        collectionBottomConstraint?.isActive = false
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.estimatedItemSize = .zero
            layout.sectionInset = .zero
            layout.minimumLineSpacing = 0
            layout.minimumInteritemSpacing = 0
        }

        refresh.tintColor = .white
        refresh.addTarget(self, action: #selector(refreshFeed), for: .valueChanged)
        collectionView.refreshControl = refresh
        initialSpinner.translatesAutoresizingMaskIntoConstraints = false
        initialSpinner.color = .white
        initialSpinner.hidesWhenStopped = true
        view.addSubview(initialSpinner)
        NSLayoutConstraint.activate([
            initialSpinner.centerXAnchor.constraint(equalTo: collectionView.centerXAnchor),
            initialSpinner.centerYAnchor.constraint(equalTo: collectionView.centerYAnchor)
        ])
        buildHeader()
        bindPlayback()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(preferencesChanged), name: .contentFilterChanged, object: nil)
        center.addObserver(self, selector: #selector(preferencesChanged), name: .didChangeReelPreference, object: nil)
        center.addObserver(self, selector: #selector(reelPlaybackPreferencesChanged), name: .reelPlaybackPreferencesDidChange, object: nil)
        center.addObserver(self, selector: #selector(volumeUp), name: .didPressVolumeUp, object: nil)
        center.addObserver(self, selector: #selector(powerChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(powerChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(interruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        updateMenus()
    }

    private func buildHeader() {
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 8
        header.translatesAutoresizingMaskIntoConstraints = false
        sourceButton.showsMenuAsPrimaryAction = true
        qualityButton.showsMenuAsPrimaryAction = true
        likedButton.addTarget(self, action: #selector(toggleLikedMode), for: .touchUpInside)
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for button in [sourceButton, qualityButton, likedButton] {
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        likedButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        [sourceButton, spacer, qualityButton, likedButton].forEach { header.addArrangedSubview($0) }
        view.addSubview(header)

        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .white
        statusLabel.numberOfLines = 0
        statusButton.setTitle("Retry loading".localized, for: .normal)
        statusButton.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        statusButton.titleLabel?.adjustsFontForContentSizeCategory = true
        statusButton.tintColor = ColorLayout.default_orange
        let minHeight = statusButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minHeight.priority = .defaultHigh
        minHeight.isActive = true
        statusButton.addTarget(self, action: #selector(retryFeed), for: .touchUpInside)
        statusBox.axis = .vertical
        statusBox.spacing = 3
        statusBox.isLayoutMarginsRelativeArrangement = true
        statusBox.layoutMargins = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        statusBox.backgroundColor = UIColor.black.withAlphaComponent(0.86)
        statusBox.layer.cornerRadius = 12
        statusBox.layer.cornerCurve = .continuous
        statusBox.translatesAutoresizingMaskIntoConstraints = false
        statusBox.addArrangedSubview(statusLabel)
        statusBox.addArrangedSubview(statusButton)
        statusBox.isHidden = true
        view.addSubview(statusBox)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: collectionView.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: collectionView.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: collectionView.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            statusBox.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            statusBox.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            statusBox.trailingAnchor.constraint(equalTo: header.trailingAnchor)
        ])
    }

    private func configureHeaderButton(_ button: UIButton, title: String?, symbol: String, prominent: Bool = false) {
        var config = Glass.buttonConfiguration(prominent: prominent)
        config.title = title
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        config.imagePadding = 5
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
            var attributes = input
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1)
            return attributes
        }
        button.configuration = config
    }

    private func sourceTitle(_ source: APIService.ReelSource) -> String {
        switch source {
        case .redgifs: return "Redgifs".localized
        case .xxxtik: return "XXX Tik".localized
        case .tikporn: return "Tik Porn".localized
        }
    }

    private func updateMenus() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let selected = UserPreferences.shared.reelSource
        let label = mode == .liked ? "Liked reels".localized : sourceTitle(selected)
        configureHeaderButton(sourceButton, title: accessible ? nil : label, symbol: "chevron.down")
        sourceButton.accessibilityLabel = "Select Reels source".localized
        sourceButton.accessibilityValue = label
        let sources: [APIService.ReelSource] = [.redgifs, .xxxtik, .tikporn]
        var choices: [UIMenuElement] = sources.map { source in
            UIAction(title: sourceTitle(source), state: mode == .feed && source == selected ? .on : .off) { [weak self] _ in
                self?.changeSource(source)
            }
        }
        choices.append(UIAction(title: "Liked reels".localized, image: UIImage(systemName: "heart.fill"),
                                state: mode == .liked ? .on : .off) { [weak self] _ in self?.showLiked() })
        choices.append(UIAction(title: "Settings".localized, image: UIImage(systemName: "gearshape")) { [weak self] _ in
            self?.navigationController?.pushViewController(SettingsViewController(), animated: true)
        })
        sourceButton.menu = UIMenu(children: choices)

        let preferHD = UserPreferences.shared.preferHDReels
        let quality = displayedQuality?.rawValue.localized ?? (preferHD ? "HD" : "SD")
        configureHeaderButton(qualityButton, title: accessible ? nil : quality, symbol: "slider.horizontal.3")
        qualityButton.accessibilityLabel = "Quality".localized
        qualityButton.accessibilityValue = quality
        qualityButton.menu = UIMenu(title: "Quality".localized, children: [
            UIAction(title: "Prefer HD".localized, state: preferHD ? .on : .off) { [weak self] _ in self?.changeQuality(true) },
            UIAction(title: "Prefer SD".localized, state: preferHD ? .off : .on) { [weak self] _ in self?.changeQuality(false) }
        ])

        configureHeaderButton(likedButton, title: nil, symbol: mode == .liked ? "heart.fill" : "heart", prominent: mode == .liked)
        likedButton.accessibilityLabel = (mode == .liked ? "Back to feed" : "Liked reels").localized
    }

    private func bindPlayback() {
        playback.onPlayer = { [weak self] player, quality in
            guard let self = self else { return }
            self.displayedQuality = quality
            self.updateMenus()
            self.attachCurrentPlayer(player)
        }
        playback.onState = { [weak self] state in self?.currentCell?.setState(state) }
        playback.onProgress = { [weak self] elapsed, duration in
            self?.currentCell?.updateProgress(elapsed: elapsed, duration: duration)
        }
        playback.setAudio(UserPreferences.shared.isAudioOn)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visibleScreen = true
        modalOpen = presentedViewController != nil
        if mode == .feed {
            if items.isEmpty, !coordinator.ended, !feedFailed { requestMore() }
            else if items.isEmpty && coordinator.ended { showEmpty("No data found".localized) }
        } else if items.isEmpty && !storeFailed { loadLiked() }
        resumeIfVisible()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        visibleScreen = false
        paging = false
        playback.suspend()
        coordinator.cancelLoad()
        refresh.endRefreshing()
        initialSpinner.stopAnimating()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = collectionView.bounds.size
        guard size.width > 0, size.height > 0, size != previousSize else { return }
        previousSize = size
        collectionView.collectionViewLayout.invalidateLayout()
        if !items.isEmpty {
            collectionView.layoutIfNeeded()
            collectionView.setContentOffset(CGPoint(x: 0, y: CGFloat(currentPage) * size.height), animated: false)
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isViewLoaded, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            updateMenus()
        }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        playback.restrictMemory()
    }

    func pauseVideoIfNeeded() {
        playback.suspend()
        if isViewLoaded {
            coordinator.cancelLoad()
            initialSpinner.stopAnimating()
            refresh.endRefreshing()
        }
    }

    func playVideoIfNeeded() {
        guard isViewLoaded else { return }
        resumeIfVisible()
        if canPlay, mode == .feed, items.isEmpty, !coordinator.ended, !feedFailed { requestMore() }
    }

    private func resumeIfVisible() {
        guard canPlay else { return }
        activateCurrent()
        maybeLoadMore()
    }

    private func activateCurrent() {
        guard canPlay, let item = currentItem, item.isAllowed(by: .current),
              let request = item.playbackRequest(preferHD: UserPreferences.shared.preferHDReels) else {
            if items.isEmpty { playback.reset() }
            return
        }
        let nextIndex = currentPage + 1
        let next = items.indices.contains(nextIndex)
            ? items[nextIndex].playbackRequest(preferHD: UserPreferences.shared.preferHDReels) : nil
        playback.setAudio(UserPreferences.shared.isAudioOn)
        playback.select(request, next: next)
        attachCurrentPlayer(playback.player)
        playback.resume()
        currentCell?.setState(playback.state)
    }

    private func attachCurrentPlayer(_ player: AVPlayer?) {
        let target = currentCell
        // Detach the old rendering surface before binding the new one. During
        // reloads two visible cells can briefly represent the same identifier.
        for case let cell as ReelCollectionViewCell in collectionView.visibleCells where cell !== target {
            cell.detachPlayer()
        }
        guard let cell = target else { return }
        guard let player = player, playback.identifier == cell.representedID else {
            cell.detachPlayer()
            return
        }
        cell.attachPlayer(player)
        cell.setState(playback.state)
    }

    private func clearPlayback() {
        for case let cell as ReelCollectionViewCell in collectionView.visibleCells { cell.detachPlayer() }
        playback.reset()
        displayedQuality = nil
    }

    private func scrollToPage() {
        currentPage = items.isEmpty ? 0 : min(max(0, currentPage), items.count - 1)
        collectionView.layoutIfNeeded()
        collectionView.setContentOffset(CGPoint(x: 0, y: CGFloat(currentPage) * collectionView.bounds.height), animated: false)
    }

    private func settlePage() {
        paging = false
        let height = collectionView.bounds.height
        guard height > 0 else { return }
        guard !items.isEmpty else {
            if mode == .feed && !coordinator.ended && !feedFailed { requestMore() }
            return
        }
        let page = min(items.count - 1, max(0, Int((collectionView.contentOffset.y / height).rounded())))
        currentPage = page
        if mode == .feed { feedPage = page } else { likedPage = page }
        resumeIfVisible()
    }

    // MARK: Catalog and modes

    @objc private func refreshFeed() {
        paging = false
        hideStatus()
        if mode == .liked {
            loadLiked()
            refresh.endRefreshing()
            return
        }
        feedFailed = false
        feedPage = 0
        currentPage = 0
        clearPlayback()
        coordinator.reset()
        requestMore()
    }

    private func requestMore() {
        guard mode == .feed, canPlay, !coordinator.isLoading, !coordinator.ended, !feedFailed else {
            refresh.endRefreshing()
            return
        }
        if items.isEmpty {
            errorTextLabel.isHidden = true
            initialSpinner.startAnimating()
        }
        coordinator.loadMore()
    }

    private func maybeLoadMore() {
        guard mode == .feed, canPlay, currentPage >= max(0, items.count - 4), !feedFailed else { return }
        requestMore()
    }

    @objc private func retryFeed() {
        hideStatus()
        if mode == .liked { loadLiked(); return }
        feedFailed = false
        if coordinator.ended { refreshFeed() } else { requestMore() }
    }

    @objc private func toggleLikedMode() {
        if mode == .liked { showFeed() } else { showLiked() }
    }

    private func showLiked() {
        guard mode != .liked else { return }
        feedPage = currentPage
        coordinator.cancelLoad()
        initialSpinner.stopAnimating()
        refresh.endRefreshing()
        clearPlayback()
        mode = .liked
        currentPage = likedPage
        loadLiked()
    }

    private func showFeed() {
        guard mode != .feed else { return }
        likedPage = currentPage
        clearPlayback()
        mode = .feed
        currentPage = feedPage
        hideStatus()
        errorTextLabel.isHidden = true
        collectionView.reloadData()
        scrollToPage()
        updateMenus()
        if items.isEmpty && coordinator.ended { showEmpty("No data found".localized) }
        if feedFailed { showStatus("Retry loading".localized, retry: true) }
        resumeIfVisible()
    }

    private func loadLiked() {
        guard mode == .liked else { return }
        hideStatus()
        errorTextLabel.isHidden = true
        let oldID = currentItem?.identifier
        do {
            likedItems = try likesStore.items(filter: .current)
            storeFailed = false
            if let oldID = oldID, let index = likedItems.firstIndex(where: { $0.identifier == oldID }) { currentPage = index }
            else { currentPage = min(currentPage, max(0, likedItems.count - 1)) }
            likedPage = currentPage
            clearPlayback()
            collectionView.reloadData()
            scrollToPage()
            if likedItems.isEmpty { showEmpty("No liked reels yet".localized) }
            resumeIfVisible()
        } catch {
            storeFailed = true
            likedItems.removeAll()
            clearPlayback()
            collectionView.reloadData()
            showEmpty("Could not load liked reels".localized)
            showStatus(error.localizedDescription, retry: true)
        }
        updateMenus()
    }

    private func changeSource(_ source: APIService.ReelSource) {
        if source == UserPreferences.shared.reelSource { showFeed(); return }
        if mode == .liked {
            likedPage = currentPage
            mode = .feed
        }
        UserPreferences.shared.reelSource = source
        NotificationCenter.default.post(name: .didChangeReelPreference, object: nil)
    }

    private func changeQuality(_ preferHD: Bool) {
        guard UserPreferences.shared.preferHDReels != preferHD else { return }
        UserPreferences.shared.preferHDReels = preferHD
        displayedQuality = playback.quality
        updateMenus()
        // The manager preserves time and manual pause state when only quality changes.
        resumeIfVisible()
    }

    @objc private func preferencesChanged() {
        paging = false
        feedFailed = false
        feedPage = 0
        coordinator.reset()
        if mode == .liked {
            loadLiked()
        } else {
            currentPage = 0
            clearPlayback()
            hideStatus()
            errorTextLabel.isHidden = true
            collectionView.reloadData()
            scrollToPage()
            if canPlay { requestMore() }
        }
        updateMenus()
    }

    private func setLiked(item: ReelElement, force: Bool) -> Bool {
        guard canPlay, currentItem?.identifier == item.identifier, item.isAllowed(by: .current) else {
            return likesStore.contains(item.identifier)
        }
        let previous = likesStore.contains(item.identifier)
        do {
            let liked = try likesStore.setLiked(force || !previous, item: item)
            currentCell?.updateLiked(liked)
            if liked != previous && !UIAccessibility.isReduceMotionEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            if mode == .liked && !liked {
                DispatchQueue.main.async { [weak self] in self?.loadLiked() }
            }
            return liked
        } catch {
            showStatus(error.localizedDescription, retry: false)
            return previous
        }
    }

    // MARK: Audio, sharing and status

    @objc private func volumeUp() {
        guard canPlay, !UserPreferences.shared.isAudioOn else { return }
        toggleSound()
    }

    private func toggleSound() {
        guard canPlay else { return }
        let enabled = !UserPreferences.shared.isAudioOn
        UserPreferences.shared.isAudioOn = enabled
        playback.setAudio(enabled)
        for case let cell as ReelCollectionViewCell in collectionView.visibleCells { cell.updateAudio(enabled) }
    }

    @objc private func reelPlaybackPreferencesChanged() {
        playback.setAudio(UserPreferences.shared.isAudioOn)
        playback.refreshBudget()
        for case let cell as ReelCollectionViewCell in collectionView.visibleCells { cell.updateAudio(UserPreferences.shared.isAudioOn) }
        displayedQuality = playback.quality
        updateMenus()
        resumeIfVisible()
    }

    @objc private func powerChanged() { DispatchQueue.main.async { [weak self] in self?.playback.refreshBudget() } }

    @objc private func interruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.visibleScreen else { return }
            self.playback.pauseManually()
        }
    }

    @objc private func routeChanged(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.visibleScreen else { return }
            self.playback.pauseManually()
        }
    }

    private func openProfile(_ item: ReelElement) {
        guard canPlay, let url = ReelPlaybackPolicy.validURL(item.externalUrl) else { return }
        modalOpen = true
        playback.suspend()
        let browser = SFSafariViewController(url: url)
        browser.delegate = self
        browser.presentationController?.delegate = self
        present(browser, animated: true)
    }

    private func share(_ item: ReelElement, from cell: ReelCollectionViewCell) {
        guard canPlay, let url = ReelPlaybackPolicy.validURL(item.externalUrl ?? item.videoUrl) else { return }
        modalOpen = true
        playback.suspend()
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = cell
        controller.popoverPresentationController?.sourceRect = cell.bounds
        controller.presentationController?.delegate = self
        controller.completionWithItemsHandler = { [weak self] _, _, _, _ in
            DispatchQueue.main.async { self?.modalDismissed() }
        }
        present(controller, animated: true)
    }

    private func modalDismissed() {
        modalOpen = false
        let resume: () -> Void = { [weak self] in self?.resumeIfVisible() }
        if let transition = presentedViewController?.transitionCoordinator ?? transitionCoordinator,
           transition.animate(alongsideTransition: nil, completion: { _ in resume() }) { return }
        DispatchQueue.main.async(execute: resume)
        // Safari's Done delegate can arrive before UIKit begins its dismissal.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: resume)
    }

    private func showEmpty(_ message: String) {
        initialSpinner.stopAnimating()
        errorTextLabel.text = message
        errorTextLabel.isHidden = false
    }

    private func showStatus(_ message: String, retry: Bool) {
        statusLabel.text = message
        statusButton.isHidden = !retry
        statusBox.isHidden = false
    }

    private func hideStatus() { statusBox.isHidden = true; statusLabel.text = nil }

    deinit { NotificationCenter.default.removeObserver(self) }
}

extension ReelsViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        CGSize(width: max(1, collectionView.bounds.width), height: max(1, collectionView.bounds.height))
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ReelCollectionViewCell.reuseID, for: indexPath) as! ReelCollectionViewCell
        guard items.indices.contains(indexPath.item) else { return cell }
        let item = items[indexPath.item]
        cell.configure(item: item, liked: likesStore.contains(item.identifier), audioOn: UserPreferences.shared.isAudioOn)
        let isCurrent: () -> Bool = { [weak self] in
            guard let self = self else { return false }
            return self.canPlay && self.currentItem?.identifier == item.identifier
        }
        cell.onPlay = { [weak self] in if isCurrent() { self?.playback.togglePause() } }
        cell.onHold = { [weak self] held in if isCurrent() { self?.playback.setHeld(held) } }
        cell.onMute = { [weak self] in if isCurrent() { self?.toggleSound() } }
        cell.onLike = { [weak self] force in self?.setLiked(item: item, force: force) ?? false }
        cell.onRetry = { [weak self] in if isCurrent() { self?.playback.retry() } }
        cell.onDisplayTimeout = { [weak self, weak cell] player in
            guard let self = self, let cell = cell, self.currentCell === cell, isCurrent() else { return }
            self.playback.displayTimedOut(player: player)
        }
        cell.onProfile = { [weak self] in if isCurrent() { self?.openProfile(item) } }
        cell.onShare = { [weak self, weak cell] in
            if isCurrent(), let cell = cell { self?.share(item, from: cell) }
        }
        cell.onSeekStart = { [weak self] in if isCurrent() { self?.playback.beginScrubbing() } }
        cell.onSeekEnd = { [weak self] fraction in if isCurrent() { self?.playback.endScrubbing(fraction: fraction) } }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let cell = cell as? ReelCollectionViewCell, indexPath.item == currentPage,
              cell.representedID == currentItem?.identifier else { return }
        if cell.representedID == playback.identifier, let player = playback.player {
            for case let other as ReelCollectionViewCell in collectionView.visibleCells where other !== cell {
                other.detachPlayer()
            }
            cell.attachPlayer(player)
            cell.setState(playback.state)
        }
        // Reload/rotation can display the first cell after activateCurrent
        // already ran, so reconcile the actual visible cell on the next pass.
        DispatchQueue.main.async { [weak self, weak cell] in
            guard let self = self, let cell = cell, self.currentCell === cell, self.canPlay else { return }
            if self.playback.identifier == cell.representedID {
                self.attachCurrentPlayer(self.playback.player)
            } else {
                self.activateCurrent()
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let cell = cell as? ReelCollectionViewCell else { return }
        if !cell.isDescendant(of: collectionView) || cell !== currentCell { cell.detachPlayer() }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        paging = true
        playback.suspendForPaging()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settlePage() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settlePage() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settlePage() }
}

extension ReelsViewController: ReelsViewControllerDelegate {
    func showReelsError(_ message: String) {
        feedFailed = true
        refresh.endRefreshing()
        initialSpinner.stopAnimating()
        if mode == .feed {
            // A failed request is not an empty catalog. Show its specific error
            // and one retry control instead of conflicting empty-state text.
            if items.isEmpty { errorTextLabel.isHidden = true }
            showStatus(message, retry: true)
        }
    }

    func reloadCollection() {
        guard mode == .feed else { return }
        clearPlayback()
        collectionView.reloadData()
    }

    func reloadView(newIndexs: [IndexPath]) {
        feedFailed = false
        refresh.endRefreshing()
        initialSpinner.stopAnimating()
        guard mode == .feed else { return }
        if !newIndexs.isEmpty {
            if newIndexs.first?.item == 0 || collectionView.numberOfItems(inSection: 0) + newIndexs.count != items.count {
                collectionView.reloadData()
                scrollToPage()
            } else {
                collectionView.insertItems(at: newIndexs)
            }
        }
        if items.isEmpty && coordinator.ended {
            showEmpty("No data found".localized)
            showStatus("Pull down to retry".localized, retry: true)
        } else {
            errorTextLabel.isHidden = true
            hideStatus()
        }
        resumeIfVisible()
    }
}

extension ReelsViewController: SFSafariViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    func safariViewControllerDidFinish(_ controller: SFSafariViewController) { modalDismissed() }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { modalDismissed() }
}
