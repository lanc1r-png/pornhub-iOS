import UIKit
import WebKit
import AVKit
import SafariServices

/// Coordinates the page and native system player. The engine owns AVPlayer, item
/// observations, buffering, quality changes and local resume positions.
final class VideoDetailViewController: UIViewController {
    static func present(from presenter: UIViewController, video: Video, delegate: TabBarViewControllerDelegate?, resumeAt: Double? = nil) {
        guard !ContentFilter.current.hides(video), presenter.presentedViewController == nil else { return }
        let controller = VideoDetailViewController(video: video, delegate: delegate, resumeAt: resumeAt)
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            if #available(iOS 16.0, *) { sheet.preferredCornerRadius = 28 }
        }
        controller.presentationController?.delegate = controller
        presenter.present(controller, animated: true)
    }

    private var video: Video
    private let initialResume: Double?
    private weak var tabDelegate: TabBarViewControllerDelegate?
    private let engine = PlayerEngine()
    private var playerController: AVPlayerViewController?
    private var webView: WKWebView?
    private var webTimeout: DispatchWorkItem?
    private let webAudioOwner = UUID()
    private var showingWeb = false
    private var pictureInPicture = false
    private var fullscreen = false
    private var appeared = false
    private var closed = false
    private var generation = 0

    private let scrollView = UIScrollView()
    private let content = UIStackView()
    private let playerContainer = UIView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let playerStatus = UILabel()
    private let playerStatusRow = UIStackView()
    private let playbackControls = UIStackView()
    private let qualityButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let backButton = UIButton(type: .system)
    private let forwardButton = UIButton(type: .system)
    private let retryButton = UIButton(type: .system)
    private let webButton = UIButton(type: .system)

    private let titleLabel = UILabel()
    private let actions = UIStackView()
    private let statsStack = UIStackView()
    private let bookmarkButton = UIButton(type: .system)
    private let libraryButton = UIButton(type: .system)
    private let ownerStack = UIStackView()
    private var currentOwner: VideoOwner?
    private let segmented = UISegmentedControl(items: ["Details".localized, "Related".localized])
    private let detailsStack = UIStackView()
    private let metadataStack = UIStackView()
    private let relatedStack = UIStackView()
    private var metadataExpanded = false
    private var relatedRequest: RequestHandle?
    private var ownerRequest: RequestHandle?
    private var relatedLoaded = false
    private var relatedItems: [Video] = []
    private var revealedRelated = 6
    private var relatedCached = false
    private var previousGridWidth: CGFloat = 0

    init(video: Video, delegate: TabBarViewControllerDelegate?, resumeAt: Double? = nil) {
        self.video = video
        self.initialResume = resumeAt
        self.tabDelegate = delegate
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = ColorLayout.default_background
        buildLayout()
        engine.onState = { [weak self] state in self?.renderPlayer(state) }
        engine.onOptions = { [weak self] in self?.refreshQualityMenu() }
        engine.onPlaybackProgress = { [weak self] seconds, completed in
            guard let self = self, !ContentFilter.current.hides(self.video) else { return }
            LibraryStore.shared.recordHistory(video: self.video, position: seconds, completed: completed)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(enteredBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(filtersChanged), name: .contentFilterChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(bookmarksChanged), name: .didUpdateBookmarks, object: nil)
        configureVideo()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        presentationController?.delegate = self
        guard !appeared else { return }
        appeared = true
        loadPlayer(resume: initialResume)
        loadOwner()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || isMovingFromParent { finish() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = content.bounds.width
        if abs(width - previousGridWidth) > 1 {
            previousGridWidth = width
            if relatedLoaded && !relatedItems.isEmpty { renderRelated() }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory, isViewLoaded {
            updateAxes()
            buildDetails()
            if relatedLoaded && !relatedItems.isEmpty { renderRelated() }
        }
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        generation += 1
        relatedRequest?.cancel()
        ownerRequest?.cancel()
        engine.onState = nil
        engine.onOptions = nil
        engine.stop()
        removeNativeController()
        removeWebPlayer()
    }

    deinit {
        relatedRequest?.cancel()
        ownerRequest?.cancel()
        webTimeout?.cancel()
        PlaybackAudioSession.shared.end(owner: webAudioOwner)
        if !closed { engine.savePosition() }
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Layout

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = true
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        content.axis = .vertical
        content.spacing = 12
        content.isLayoutMarginsRelativeArrangement = true
        content.layoutMargins = UIEdgeInsets(top: 18, left: 16, bottom: 32, right: 16)
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        ])

        let close = UIButton(type: .system)
        configureButton(close, title: nil, symbol: "xmark", action: #selector(closePage), accessibility: "Close".localized)
        let top = UIStackView(arrangedSubviews: [UIView(), close])
        top.axis = .horizontal
        top.alignment = .center
        close.widthAnchor.constraint(equalToConstant: 44).isActive = true
        content.addArrangedSubview(top)

        playerContainer.backgroundColor = .black
        playerContainer.layer.cornerRadius = 16
        playerContainer.layer.cornerCurve = .continuous
        playerContainer.clipsToBounds = true
        playerContainer.heightAnchor.constraint(equalTo: playerContainer.widthAnchor, multiplier: 9.0 / 16.0).isActive = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.isUserInteractionEnabled = false
        playerContainer.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: playerContainer.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: playerContainer.centerYAnchor)
        ])
        content.addArrangedSubview(playerContainer)

        let interval = PlaybackPreferences.current.seekInterval
        configureButton(backButton, title: nil, symbol: "gobackward.\(interval)", action: #selector(skipBack), accessibility: String(format: "Back %d seconds".localized, interval))
        configureButton(playButton, title: nil, symbol: "play.fill", action: #selector(togglePlayback), accessibility: "Play".localized)
        configureButton(forwardButton, title: nil, symbol: "goforward.\(interval)", action: #selector(skipForward), accessibility: String(format: "Forward %d seconds".localized, interval))
        configureButton(qualityButton, title: "Quality".localized, symbol: "chevron.down", action: nil, accessibility: "Quality".localized)
        qualityButton.showsMenuAsPrimaryAction = true
        playbackControls.axis = .horizontal
        playbackControls.spacing = 8
        playbackControls.alignment = .fill
        playbackControls.distribution = .fillEqually
        [backButton, playButton, forwardButton, qualityButton].forEach { playbackControls.addArrangedSubview($0) }
        content.addArrangedSubview(playbackControls)

        playerStatus.font = .preferredFont(forTextStyle: .footnote)
        playerStatus.adjustsFontForContentSizeCategory = true
        playerStatus.textColor = .secondaryLabel
        playerStatus.numberOfLines = 0
        configureButton(retryButton, title: "Retry native player".localized, symbol: "arrow.clockwise", action: #selector(retryNative))
        configureButton(webButton, title: "Web player".localized, symbol: "globe", action: #selector(onWebPlayer))
        playerStatusRow.axis = .vertical
        playerStatusRow.spacing = 6
        [playerStatus, retryButton, webButton].forEach { playerStatusRow.addArrangedSubview($0) }
        content.addArrangedSubview(playerStatusRow)

        titleLabel.numberOfLines = 0
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.accessibilityTraits.insert(.header)
        content.addArrangedSubview(titleLabel)

        ownerStack.axis = .vertical
        ownerStack.spacing = 6
        content.addArrangedSubview(ownerStack)

        actions.axis = .horizontal
        actions.spacing = 8
        actions.distribution = .fillEqually
        configureButton(bookmarkButton, title: "Bookmark".localized, symbol: "bookmark", action: #selector(onBookmark))
        let share = UIButton(type: .system)
        configureButton(share, title: "Share".localized, symbol: "square.and.arrow.up", action: #selector(onShare(_:)))
        let site = UIButton(type: .system)
        configureButton(site, title: "Open on Site".localized, symbol: "safari", action: #selector(onOpenSite))
        [bookmarkButton, share, site].forEach { actions.addArrangedSubview($0) }
        content.addArrangedSubview(actions)
        configureButton(libraryButton, title: "Add to library".localized, symbol: "folder.badge.plus", action: #selector(openLibraryActions))
        content.addArrangedSubview(libraryButton)

        statsStack.axis = .horizontal
        statsStack.spacing = 8
        statsStack.distribution = .fillEqually
        content.addArrangedSubview(statsStack)

        let comments = UIButton(type: .system)
        configureButton(comments, title: "Comments".localized, symbol: "text.bubble", action: #selector(openComments))
        content.addArrangedSubview(comments)

        segmented.selectedSegmentIndex = 0
        segmented.addTarget(self, action: #selector(changeTab), for: .valueChanged)
        segmented.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        content.addArrangedSubview(segmented)
        for stack in [detailsStack, relatedStack] {
            stack.axis = .vertical
            stack.spacing = 10
            content.addArrangedSubview(stack)
        }
        updateAxes()
        showTab(0)
        renderPlayer(.loading)
    }

    private func configureButton(_ button: UIButton, title: String?, symbol: String, action: Selector?, accessibility: String? = nil) {
        var config = Glass.buttonConfiguration()
        config.title = title
        config.image = UIImage(systemName: symbol)
        config.baseForegroundColor = .label
        config.cornerStyle = .capsule
        config.imagePadding = 5
        config.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 8, bottom: 9, trailing: 8)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return attributes
        }
        button.configuration = config
        let minimum = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minimum.priority = .defaultHigh
        minimum.isActive = true
        button.accessibilityLabel = accessibility ?? title
        if let action = action { button.addTarget(self, action: action, for: .touchUpInside) }
    }

    private func updateAxes() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        actions.axis = accessible ? .vertical : .horizontal
        statsStack.axis = accessible ? .vertical : .horizontal
        playbackControls.axis = accessible ? .vertical : .horizontal
        for button in actions.arrangedSubviews.compactMap({ $0 as? UIButton }) {
            var configuration = button.configuration
            configuration?.imagePlacement = accessible ? .leading : .top
            button.configuration = configuration
        }
    }

    // MARK: Player UI

    private func installNativeController() {
        guard playerController == nil else { return }
        let controller = AVPlayerViewController()
        controller.player = engine.player
        controller.delegate = self
        controller.allowsPictureInPicturePlayback = PlaybackPreferences.current.pictureInPicture
        // Explicit PiP via AVKit controls only; no automatic playback on the home screen.
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.view.backgroundColor = .black
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(controller)
        playerContainer.insertSubview(controller.view, at: 0)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: playerContainer.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: playerContainer.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: playerContainer.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: playerContainer.trailingAnchor)
        ])
        controller.didMove(toParent: self)
        playerController = controller
    }

    private func removeNativeController() {
        guard let controller = playerController else { return }
        controller.delegate = nil
        controller.player = nil
        controller.willMove(toParent: nil)
        controller.view.removeFromSuperview()
        controller.removeFromParent()
        playerController = nil
    }

    private func loadPlayer(resume: Double? = nil) {
        guard !closed, !pictureInPicture else { return }
        guard let id = video.videoID, !id.isEmpty else {
            renderPlayer(.failed(message: "Native player unavailable".localized, canUseWeb: false))
            return
        }
        removeWebPlayer()
        showingWeb = false
        installNativeController()
        engine.load(identifier: id, resume: resume, autoplay: PlaybackPreferences.current.autoplay && UIApplication.shared.applicationState == .active)
    }

    private func renderPlayer(_ state: PlayerEngine.State) {
        guard !closed, !showingWeb else { return }
        var message: String?
        var loading = false
        var failed = false
        var ready = false
        var isPlaying = false
        switch state {
        case .idle: break
        case .loading: loading = true; message = "Loading…".localized
        case .switching: loading = true; message = "Changing quality…".localized
        case .buffering: loading = true; ready = true; isPlaying = true; message = "Buffering…".localized
        case .playing: ready = true; isPlaying = true
        case .paused, .ended: ready = true
        case .failed(let reason, let canUseWeb):
            if canUseWeb && engine.currentOption == nil && !pictureInPicture && !fullscreen && UIApplication.shared.applicationState == .active, view.window != nil {
                startWebPlayer()
                return
            }
            message = reason
            failed = true
        }
        if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
        playerStatus.text = message
        playerStatus.isHidden = message == nil
        retryButton.isHidden = !failed
        retryButton.isEnabled = !pictureInPicture
        webButton.isHidden = !failed || video.videoID == nil
        webButton.isEnabled = !pictureInPicture
        playerStatusRow.isHidden = message == nil && !failed
        playbackControls.isHidden = false
        backButton.isEnabled = ready
        forwardButton.isEnabled = ready
        playButton.isEnabled = ready
        var config = playButton.configuration
        config?.image = UIImage(systemName: isPlaying ? "pause.fill" : "play.fill")
        playButton.configuration = config
        playButton.accessibilityLabel = (isPlaying ? "Pause" : "Play").localized
        refreshQualityMenu()
    }

    private func refreshQualityMenu() {
        var config = qualityButton.configuration
        config?.title = engine.currentOption?.label ?? "Quality".localized
        qualityButton.configuration = config
        qualityButton.accessibilityValue = engine.currentOption?.label
        qualityButton.isEnabled = !engine.options.isEmpty && !showingWeb
        qualityButton.menu = UIMenu(title: "Quality".localized, children: engine.options.map { option in
            UIAction(title: option.label, state: option == engine.currentOption ? .on : .off) { [weak self] _ in
                self?.engine.select(option)
            }
        })
    }

    @objc private func togglePlayback() { engine.togglePlayback() }
    @objc private func skipBack() { engine.seek(by: -Double(PlaybackPreferences.current.seekInterval)) }
    @objc private func skipForward() { engine.seek(by: Double(PlaybackPreferences.current.seekInterval)) }
    @objc private func retryNative() { loadPlayer(resume: showingWeb ? nil : engine.resumePosition) }
    @objc private func onWebPlayer() { startWebPlayer() }

    private func startWebPlayer() {
        guard !closed, !pictureInPicture, !fullscreen, let key = video.videoID,
              !key.isEmpty else { return }
        showingWeb = true
        engine.stop()
        removeNativeController()
        removeWebPlayer()
        playbackControls.isHidden = true
        playerStatusRow.isHidden = false
        playerStatus.isHidden = false
        playerStatus.text = "Web player".localized + " · " + "Loading…".localized
        retryButton.isHidden = false
        retryButton.isEnabled = true
        webButton.isHidden = true
        spinner.startAnimating()

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.translatesAutoresizingMaskIntoConstraints = false
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.navigationDelegate = self
        web.alpha = 0
        playerContainer.insertSubview(web, at: 0)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: playerContainer.topAnchor),
            web.bottomAnchor.constraint(equalTo: playerContainer.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: playerContainer.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: playerContainer.trailingAnchor)
        ])
        webView = web
        // Web content controls its own media; hold the session only while the fallback is open.
        PlaybackAudioSession.shared.begin(owner: webAudioOwner)
        // Use the existing embed path; the identifier is a single encoded path component.
        guard let encoded = key.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))) else {
            webFailed(); return
        }
        let html = """
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1"></head>
        <body style="margin:0;background:#000;overflow:hidden">
        <iframe src="https://www.pornhub.com/embed/\(encoded)" frameborder="0" scrolling="no" allowfullscreen allow="autoplay; fullscreen; picture-in-picture" style="position:absolute;top:0;left:0;width:100%;height:100%;border:0"></iframe>
        </body></html>
        """
        let timeout = DispatchWorkItem { [weak self, weak web] in
            guard let self = self, let web = web, self.webView === web else { return }
            self.webFailed()
        }
        webTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: timeout)
        PlayerAdBlock.install(on: web) { [weak self, weak web] in
            guard let self = self, let web = web, self.webView === web, !self.closed else { return }
            web.loadHTMLString(html, baseURL: URL(string: "https://www.pornhub.com"))
        }
    }

    private func removeWebPlayer() {
        PlaybackAudioSession.shared.end(owner: webAudioOwner)
        webTimeout?.cancel()
        webTimeout = nil
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
    }

    private func webFailed() {
        PlaybackAudioSession.shared.end(owner: webAudioOwner)
        webTimeout?.cancel()
        webTimeout = nil
        spinner.stopAnimating()
        webView?.alpha = 1
        playerStatus.text = "Web player unavailable".localized
        webButton.isHidden = false
        webButton.isEnabled = true
    }

    @objc private func enteredBackground() {
        engine.savePosition()
        if !pictureInPicture && !engine.player.isExternalPlaybackActive {
            engine.pause()
            // Web embeds have no reliable native play/pause contract.
            if showingWeb {
                removeWebPlayer()
                spinner.stopAnimating()
                playerStatus.text = "Playback paused".localized
                webButton.isHidden = false
            }
        }
    }

    // MARK: Video information

    private func configureVideo() {
        generation += 1
        relatedRequest?.cancel()
        ownerRequest?.cancel()
        relatedRequest = nil
        ownerRequest = nil
        relatedLoaded = false
        relatedItems = []
        relatedCached = false
        revealedRelated = 6
        currentOwner = nil
        ownerStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        ownerStack.isHidden = true
        relatedStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        titleLabel.text = video.title
        refreshBookmark()
        statsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let views = video.views.map { Double($0).shortStringRepresentation } ?? "—"
        let rating = video.rating.flatMap { Double($0.ratingString) }.map { String(format: "%.0f%%", $0) } ?? "—"
        statsStack.addArrangedSubview(StatTile(value: views, caption: "Views".localized))
        statsStack.addArrangedSubview(StatTile(value: rating, caption: "Rating".localized))
        statsStack.addArrangedSubview(StatTile(value: video.duration ?? "—", caption: "Duration".localized))
        metadataExpanded = false
        buildDetails()
    }

    private func buildDetails() {
        detailsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        metadataStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        metadataStack.axis = .vertical
        metadataStack.spacing = 8
        if let date = video.publishDate?.toDate() {
            let formatter = DateFormatter()
            formatter.dateStyle = .long
            formatter.timeStyle = .none
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textColor = .secondaryLabel
            var text = String(format: "Published %@".localized, formatter.string(from: date))
            if let votes = video.ratings { text += " · " + String(format: "%d votes".localized, votes) }
            label.text = text
            detailsStack.addArrangedSubview(label)
        }
        let stars = (video.pornstars ?? []).compactMap { $0.pornstarName }
        if !stars.isEmpty {
            detailsStack.addArrangedSubview(makeSectionLabel("Pornstars".localized))
            let wrap = WrapView()
            for name in stars {
                let chip = makeChip(name, highlighted: true)
                chip.accessibilityTraits = [.button]
                chip.addAction(UIAction { [weak self] _ in self?.openStar(name) }, for: .touchUpInside)
                wrap.addSubview(chip)
            }
            detailsStack.addArrangedSubview(wrap)
        }
        let filter = ContentFilter.current
        let categories = (video.categories ?? []).compactMap { $0.category }.filter { !filter.hides($0) }
        let tags = (video.tags ?? []).compactMap { $0.tagName }.filter { !filter.hides($0) }
        if !categories.isEmpty {
            metadataStack.addArrangedSubview(makeSectionLabel("Categories".localized))
            let wrap = WrapView()
            categories.forEach { wrap.addSubview(makeChip($0.replacingOccurrences(of: "-", with: " "))) }
            metadataStack.addArrangedSubview(wrap)
        }
        if !tags.isEmpty {
            metadataStack.addArrangedSubview(makeSectionLabel("Tags".localized))
            let wrap = WrapView()
            tags.prefix(30).forEach { wrap.addSubview(makeChip("#" + $0.replacingOccurrences(of: " ", with: ""))) }
            metadataStack.addArrangedSubview(wrap)
        }
        if !metadataStack.arrangedSubviews.isEmpty {
            let button = UIButton(type: .system)
            configureButton(button, title: (metadataExpanded ? "Hide categories and tags" : "Show categories and tags").localized, symbol: metadataExpanded ? "chevron.up" : "chevron.down", action: #selector(toggleMetadata(_:)))
            detailsStack.addArrangedSubview(button)
            detailsStack.addArrangedSubview(metadataStack)
            metadataStack.isHidden = !metadataExpanded
        }
    }

    @objc private func toggleMetadata(_ sender: UIButton) {
        metadataExpanded.toggle()
        metadataStack.isHidden = !metadataExpanded
        var config = sender.configuration
        config?.title = (metadataExpanded ? "Hide categories and tags" : "Show categories and tags").localized
        config?.image = UIImage(systemName: metadataExpanded ? "chevron.up" : "chevron.down")
        sender.configuration = config
        sender.accessibilityLabel = config?.title
    }

    // MARK: Independent blocks

    private func showTab(_ index: Int) {
        detailsStack.isHidden = index != 0
        relatedStack.isHidden = index != 1
    }

    @objc private func changeTab() {
        let index = segmented.selectedSegmentIndex
        showTab(index)
        if index == 1 && !relatedLoaded && relatedRequest == nil { loadRelated() }
    }

    private func statusLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        return label
    }

    @objc private func loadRelated() {
        relatedRequest?.cancel()
        relatedStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        relatedStack.addArrangedSubview(statusLabel("Loading…".localized))
        let filter = ContentFilter.current
        let query = [video.pornstars?.first?.pornstarName, video.tags?.first?.tagName, video.categories?.first?.category]
            .compactMap { $0 }.first { !filter.hides($0) }
        let token = generation
        let currentID = video.videoID
        relatedCached = false
        relatedRequest = APIService.shared.sendSearchRequest(searchText: query, category: nil, page: 1, ordering: "mostviewed", period: nil,
            onCached: { [weak self] in if self?.generation == token { self?.relatedCached = true } }) { [weak self] result in
            guard let self = self, self.generation == token, !self.closed else { return }
            self.relatedRequest = nil
            self.relatedStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            switch result {
            case .success(let response):
                self.relatedLoaded = true
                var seen = Set<String>()
                self.relatedItems = Array(response.videos.filter { item in
                    guard let id = item.videoID, id != currentID, !ContentFilter.current.hides(item) else { return false }
                    return seen.insert(id).inserted
                }.prefix(12))
                self.renderRelated()
            case .failure(let error):
                self.relatedLoaded = false
                self.relatedStack.addArrangedSubview(self.statusLabel(error.localizedDescription))
                let retry = UIButton(type: .system)
                self.configureButton(retry, title: "Retry loading".localized, symbol: "arrow.clockwise", action: #selector(self.loadRelated))
                self.relatedStack.addArrangedSubview(retry)
            }
        }
    }

    private func renderRelated() {
        relatedStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if relatedCached { relatedStack.addArrangedSubview(statusLabel("Cached catalog".localized)) }
        let items = relatedItems.prefix(revealedRelated)
        guard !items.isEmpty else { relatedStack.addArrangedSubview(statusLabel("No data found".localized)); return }
        let columns = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1 : (content.bounds.width >= 700 ? 3 : 2)
        var row: UIStackView?
        for (index, item) in items.enumerated() {
            if index % columns == 0 {
                let newRow = UIStackView()
                newRow.axis = .horizontal
                newRow.spacing = 10
                newRow.distribution = .fillEqually
                newRow.alignment = .top
                relatedStack.addArrangedSubview(newRow)
                row = newRow
            }
            let card = RelatedCard(video: item)
            card.onTap = { [weak self] in self?.openVideo(item) }
            row?.addArrangedSubview(card)
        }
        let remainder = items.count % columns
        if remainder != 0 {
            for _ in remainder..<columns { row?.addArrangedSubview(UIView()) }
        }
        if revealedRelated < relatedItems.count {
            let more = UIButton(type: .system)
            configureButton(more, title: "Load more".localized, symbol: "chevron.down", action: #selector(revealRelated))
            relatedStack.addArrangedSubview(more)
        }
    }

    @objc private func revealRelated() { revealedRelated += 6; renderRelated() }

    private func openVideo(_ newVideo: Video) {
        guard !pictureInPicture, !fullscreen, !ContentFilter.current.hides(newVideo), newVideo.videoID != video.videoID else { return }
        engine.stop()
        removeWebPlayer()
        showingWeb = false
        video = newVideo
        segmented.selectedSegmentIndex = 0
        showTab(0)
        configureVideo()
        scrollView.setContentOffset(CGPoint(x: 0, y: -scrollView.adjustedContentInset.top), animated: !UIAccessibility.isReduceMotionEnabled)
        loadPlayer()
        loadOwner()
    }

    @objc private func loadOwner() {
        guard let id = video.videoID else { return }
        ownerRequest?.cancel()
        let token = generation
        ownerRequest = VideoScraper.loadOwner(viewKey: id) { [weak self] owner in
            guard let self = self, self.generation == token, !self.closed else { return }
            self.ownerRequest = nil
            self.ownerStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            self.ownerStack.isHidden = false
            self.currentOwner = owner
            if let owner = owner {
                let chip = OwnerChip(owner: owner)
                chip.onTap = { [weak self] in self?.openOwner() }
                self.ownerStack.addArrangedSubview(chip)
            } else {
                let retry = UIButton(type: .system)
                self.configureButton(retry, title: "Author unavailable · Retry".localized, symbol: "arrow.clockwise", action: #selector(self.loadOwner))
                self.ownerStack.addArrangedSubview(retry)
            }
        }
    }

    private func openOwner() {
        guard let owner = currentOwner, !pictureInPicture else { return }
        pauseForNavigation()
        ChannelViewController.present(from: self, owner: owner, delegate: tabDelegate)
    }

    @objc private func openComments() {
        guard let key = video.videoID, !pictureInPicture else { return }
        CommentsSheetController.present(from: self, viewKey: key)
    }

    private func pauseForNavigation() {
        engine.pause()
        if showingWeb {
            removeWebPlayer()
            webButton.isHidden = false
            playerStatus.text = "Playback paused".localized
            spinner.stopAnimating()
        }
    }

    // MARK: Actions

    private func refreshBookmark() {
        let saved = UserBookmakrs.shared.checkVideoBookmarksCointain(video)
        var config = bookmarkButton.configuration
        config?.image = UIImage(systemName: saved ? "bookmark.fill" : "bookmark")
        config?.baseForegroundColor = saved ? ColorLayout.default_orange : .label
        bookmarkButton.configuration = config
        bookmarkButton.accessibilityValue = saved ? "Saved".localized : nil
    }

    @objc private func bookmarksChanged() { refreshBookmark() }

    @objc private func onBookmark() {
        guard video.videoID != nil else { return }
        if UserBookmakrs.shared.checkVideoBookmarksCointain(video) {
            UserBookmakrs.shared.removeVideoBookmark(video: video)
        } else {
            UserBookmakrs.shared.saveVideoToBookmark(video: video)
        }
        refreshBookmark()
    }

    @objc private func openLibraryActions() {
        guard LibraryStore.videoID(video) != nil, !ContentFilter.current.hides(video), !pictureInPicture else { return }
        let current = video
        let position = showingWeb ? nil : engine.momentPosition
        let dialog = UIAlertController(title: "Add to library".localized, message: nil, preferredStyle: .alert)
        let isLater = (try? LibraryStore.shared.snapshot().watchLater.contains(where: { $0.videoID == current.videoID })) == true
        dialog.addAction(UIAlertAction(title: (isLater ? "Remove from watch later" : "Watch later").localized, style: .default) { [weak self] _ in
            guard let self = self else { return }
            do {
                if isLater, let id = current.videoID { try LibraryStore.shared.removeWatchLater([id]) }
                else { try LibraryStore.shared.addWatchLater([current]) }
                LibraryUI.feedback((isLater ? "Removed" : "Saved").localized, on: self)
            } catch { LibraryUI.report(error, on: self) }
        })
        dialog.addAction(UIAlertAction(title: "Add to collection".localized, style: .default) { [weak self] _ in
            guard let self = self else { return }
            LibraryUI.chooseCollection(on: self, videos: [current]) { [weak self] in
                if let self = self { LibraryUI.feedback("Saved".localized, on: self) }
            }
        })
        let saveMoment = UIAlertAction(title: position.map { "Save moment".localized + " · " + LibraryUI.duration($0) } ?? "Save moment".localized, style: .default) { [weak self] _ in
            guard let self = self, let seconds = position else { return }
            do {
                try LibraryStore.shared.addMoment(video: current, seconds: seconds)
                LibraryUI.feedback("Saved".localized, on: self)
            } catch { LibraryUI.report(error, on: self) }
        }
        saveMoment.isEnabled = position != nil
        dialog.addAction(saveMoment)
        dialog.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        present(dialog, animated: true)
    }

    private var siteURL: URL? {
        guard let key = video.videoID else { return nil }
        return NetworkClient.makeRequest("https://www.pornhub.com/view_video.php", query: ["viewkey": key])?.url
    }

    @objc private func onShare(_ sender: UIButton) {
        guard let url = siteURL else { return }
        let controller = UIActivityViewController(activityItems: [video.title ?? "", url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = sender
        present(controller, animated: true)
    }

    @objc private func onOpenSite() {
        guard let url = siteURL, !pictureInPicture else { return }
        pauseForNavigation()
        present(SFSafariViewController(url: url), animated: true)
    }

    private func openStar(_ name: String) {
        guard !pictureInPicture else { return }
        let delegate = tabDelegate
        finish()
        dismiss(animated: true) {
            UserPreferences.shared.starToFind = name
            delegate?.setPage(index: 2)
        }
    }

    @objc private func filtersChanged() {
        if ContentFilter.current.hides(video) { closePage(); return }
        relatedRequest?.cancel()
        relatedRequest = nil
        relatedLoaded = false
        relatedItems = []
        relatedStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if segmented.selectedSegmentIndex == 1 { loadRelated() }
        buildDetails()
    }

    @objc private func closePage() {
        finish()
        dismiss(animated: true)
    }
}

extension VideoDetailViewController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish() }
}

extension VideoDetailViewController: AVPlayerViewControllerDelegate {
    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        pictureInPicture = true
    }
    func playerViewController(_ playerViewController: AVPlayerViewController, failedToStartPictureInPictureWithError error: Error) {
        pictureInPicture = false
    }
    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        pictureInPicture = false
        if UIApplication.shared.applicationState != .active { engine.pause() }
        if case .failed = engine.state { renderPlayer(engine.state) }
    }
    func playerViewController(_ playerViewController: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // The detail stays presented while PiP runs; never present a duplicate player.
        completionHandler(!closed && view.window != nil)
    }
    func playerViewController(_ playerViewController: AVPlayerViewController, willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
        fullscreen = true
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            if context.isCancelled { self?.fullscreen = false }
        }
    }
    func playerViewController(_ playerViewController: AVPlayerViewController, willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard let self = self, !context.isCancelled else { return }
            self.fullscreen = false
            if case .failed = self.engine.state { self.renderPlayer(self.engine.state) }
        }
    }
}

extension VideoDetailViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard self.webView === webView else { return }
        webTimeout?.cancel()
        webTimeout = nil
        spinner.stopAnimating()
        playerStatus.text = "Web player".localized
        webView.alpha = 1
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard self.webView === webView else { return }
        webFailed()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard self.webView === webView else { return }
        webFailed()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard self.webView === webView else { return }
        webFailed()
    }
}
