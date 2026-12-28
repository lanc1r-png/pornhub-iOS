import UIKit
import SDWebImage

/// Only the compact controls are interactive; the remaining view passes touches
/// through to the video. Translucent solid controls avoid a blur per scrolling cell.
final class ReelOverlayView: UIView {
    var onProfile: (() -> Void)?
    var onShare: (() -> Void)?
    var onMute: (() -> Void)?
    var onLike: (() -> Void)?
    var onPlay: (() -> Void)?
    var onRetry: (() -> Void)?
    var onSeekStart: (() -> Void)?
    var onSeekEnd: ((Double?) -> Void)?

    private let topGradient = CAGradientLayer()
    private let bottomGradient = CAGradientLayer()
    private let avatar = UIButton(type: .custom)
    private let avatarImage = UIImageView()
    private let profile = UIButton(type: .system)
    private let verified = UIImageView(image: UIImage(systemName: "checkmark.seal.fill"))
    private let tags = UILabel()
    private let source = UILabel()
    private let rail = UIStackView()
    private let heart = UIButton(type: .system)
    private let likes = UILabel()
    private let views = UILabel()
    private let share = UIButton(type: .system)
    private let sound = UIButton(type: .system)
    private let play = UIButton(type: .system)
    private let retry = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let slider = UISlider()
    private let timeText = UILabel()
    private var scrubbing = false
    private var duration: Double?
    private var playbackState: ReelsPlaybackController.State = .inactive
    private var isLiked = false
    private weak var heartBurst: UIImageView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { fatalError("Programmatic overlay") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        // Labels/stack whitespace must not prevent a tap or vertical swipe on the video.
        var candidate: UIView? = hit
        while let current = candidate, current !== self {
            if current is UIControl { return hit }
            candidate = current.superview
        }
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bottom = min(bounds.height * 0.58, 380)
        bottomGradient.frame = CGRect(x: 0, y: bounds.height - bottom, width: bounds.width, height: bottom)
        topGradient.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(120, bounds.height * 0.2))
    }

    private func build() {
        backgroundColor = .clear
        isAccessibilityElement = false
        topGradient.colors = [UIColor.black.withAlphaComponent(0.52).cgColor, UIColor.clear.cgColor]
        bottomGradient.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.9).cgColor]
        layer.addSublayer(topGradient)
        layer.addSublayer(bottomGradient)

        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.layer.cornerRadius = 22
        avatar.clipsToBounds = true
        avatar.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        avatar.isAccessibilityElement = false
        avatarImage.translatesAutoresizingMaskIntoConstraints = false
        avatarImage.contentMode = .scaleAspectFill
        avatarImage.tintColor = .white
        avatarImage.isUserInteractionEnabled = false
        avatar.addSubview(avatarImage)
        avatar.addTarget(self, action: #selector(profileTapped), for: .touchUpInside)
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 44),
            avatar.heightAnchor.constraint(equalToConstant: 44),
            avatarImage.topAnchor.constraint(equalTo: avatar.topAnchor),
            avatarImage.bottomAnchor.constraint(equalTo: avatar.bottomAnchor),
            avatarImage.leadingAnchor.constraint(equalTo: avatar.leadingAnchor),
            avatarImage.trailingAnchor.constraint(equalTo: avatar.trailingAnchor)
        ])

        var profileConfig = UIButton.Configuration.plain()
        profileConfig.baseForegroundColor = .white
        profileConfig.contentInsets = .zero
        profileConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
            var attributes = input
            attributes.font = UIFont.preferredFont(forTextStyle: .headline)
            return attributes
        }
        profile.configuration = profileConfig
        profile.contentHorizontalAlignment = .leading
        profile.titleLabel?.numberOfLines = 2
        profile.addTarget(self, action: #selector(profileTapped), for: .touchUpInside)
        let profileHeight = profile.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        profileHeight.priority = .defaultHigh
        profileHeight.isActive = true
        verified.tintColor = ColorLayout.default_orange
        verified.contentMode = .scaleAspectFit
        verified.widthAnchor.constraint(equalToConstant: 16).isActive = true
        verified.heightAnchor.constraint(equalToConstant: 16).isActive = true
        verified.setContentHuggingPriority(.required, for: .horizontal)
        let nameRow = UIStackView(arrangedSubviews: [avatar, profile, verified])
        nameRow.axis = .horizontal
        nameRow.alignment = .center
        nameRow.spacing = 6

        for label in [tags, source, likes, views, timeText] {
            label.font = .preferredFont(forTextStyle: .caption1)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .white
        }
        tags.numberOfLines = 2
        source.textColor = UIColor.white.withAlphaComponent(0.75)
        for label in [likes, views] {
            label.textAlignment = .center
            label.numberOfLines = 1
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.65
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        profile.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tags.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        timeText.textAlignment = .right
        timeText.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let info = UIStackView(arrangedSubviews: [source, nameRow, tags])
        info.axis = .vertical
        info.spacing = 4
        info.translatesAutoresizingMaskIntoConstraints = false
        addSubview(info)

        style(heart, symbol: "heart", title: "Like".localized, target: #selector(likeTapped))
        style(share, symbol: "square.and.arrow.up", title: "Share".localized, target: #selector(shareTapped))
        style(sound, symbol: "speaker.slash.fill", title: "Sound".localized, target: #selector(muteTapped))
        let count = UIStackView(arrangedSubviews: [heart, likes])
        count.axis = .vertical
        count.alignment = .center
        count.spacing = 3
        rail.axis = .vertical
        rail.alignment = .center
        rail.spacing = 9
        rail.translatesAutoresizingMaskIntoConstraints = false
        rail.addArrangedSubview(count)
        rail.addArrangedSubview(views)
        rail.addArrangedSubview(share)
        rail.addArrangedSubview(sound)
        addSubview(rail)
        // The rail has a stable width regardless of counters and text length.
        // The collection view itself already sits inside the screen safe area.
        NSLayoutConstraint.activate([
            rail.widthAnchor.constraint(equalToConstant: 68),
            count.widthAnchor.constraint(equalTo: rail.widthAnchor),
            likes.widthAnchor.constraint(equalTo: count.widthAnchor),
            views.widthAnchor.constraint(equalTo: rail.widthAnchor)
        ])

        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.minimumTrackTintColor = .white
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.28)
        slider.accessibilityLabel = "Playback position".localized
        slider.isContinuous = true
        slider.setThumbImage(UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))?.withTintColor(.white, renderingMode: .alwaysOriginal), for: .normal)
        slider.addTarget(self, action: #selector(seekStarted), for: .touchDown)
        slider.addTarget(self, action: #selector(seekChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(seekEnded), for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(self, action: #selector(seekCancelled), for: .touchCancel)
        let progress = UIStackView(arrangedSubviews: [slider, timeText])
        progress.axis = .horizontal
        progress.alignment = .center
        progress.spacing = 8
        progress.translatesAutoresizingMaskIntoConstraints = false
        timeText.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(progress)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.isUserInteractionEnabled = false
        addSubview(spinner)
        style(play, symbol: "play.fill", title: "Play".localized, target: #selector(playTapped), size: 64)
        style(retry, symbol: "arrow.clockwise", title: "Retry loading".localized, target: #selector(retryTapped), size: 64)
        addSubview(play)
        addSubview(retry)

        NSLayoutConstraint.activate([
            progress.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            progress.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            progress.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            slider.heightAnchor.constraint(equalToConstant: 44),
            info.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            info.trailingAnchor.constraint(equalTo: rail.leadingAnchor, constant: -10),
            info.bottomAnchor.constraint(equalTo: progress.topAnchor, constant: -8),
            rail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            rail.bottomAnchor.constraint(equalTo: progress.topAnchor, constant: -10),
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            play.centerXAnchor.constraint(equalTo: centerXAnchor),
            play.centerYAnchor.constraint(equalTo: centerYAnchor),
            retry.centerXAnchor.constraint(equalTo: centerXAnchor),
            retry.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        setState(.inactive)
        updateProgress(elapsed: 0, duration: nil)
    }

    private func style(_ button: UIButton, symbol: String, title: String, target: Selector, size: CGFloat = 44) {
        button.translatesAutoresizingMaskIntoConstraints = false
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size == 44 ? 20 : 26, weight: .semibold))
        config.baseForegroundColor = .white
        config.baseBackgroundColor = UIColor.black.withAlphaComponent(UIAccessibility.isReduceTransparencyEnabled ? 1 : 0.66)
        config.cornerStyle = .capsule
        config.contentInsets = .zero
        button.configuration = config
        button.widthAnchor.constraint(equalToConstant: size).isActive = true
        button.heightAnchor.constraint(equalToConstant: size).isActive = true
        button.accessibilityLabel = title
        button.addTarget(self, action: target, for: .touchUpInside)
    }

    func configure(item: ReelElement, liked: Bool, audioOn: Bool) {
        avatarImage.sd_cancelCurrentImageLoad()
        let placeholder = UIImage(systemName: "person.crop.circle.fill")
        avatarImage.image = placeholder
        if let url = ReelPlaybackPolicy.validURL(item.avatarUrl) {
            avatarImage.sd_setImage(with: url, placeholderImage: placeholder, options: [.scaleDownLargeImages], completed: nil)
        }
        var config = profile.configuration
        config?.title = item.username ?? item.sourceTitle
        profile.configuration = config
        profile.accessibilityLabel = item.username ?? item.sourceTitle
        profile.isEnabled = ReelPlaybackPolicy.validURL(item.externalUrl) != nil
        avatar.isEnabled = profile.isEnabled
        verified.isHidden = item.verified != true
        source.text = item.sourceTitle.localized
        let text = (item.tags ?? []).prefix(6).map { "#" + $0 }.joined(separator: "  ")
        tags.text = text
        tags.isHidden = text.isEmpty
        // Reserve the same two lines even when the provider omits a counter.
        // Hidden values remain invisible and are excluded from accessibility.
        likes.text = item.likes.map { Double($0).shortStringRepresentation } ?? "—"
        likes.alpha = item.likes == nil ? 0 : 1
        likes.isAccessibilityElement = item.likes != nil
        views.text = item.views.map { "◉ " + Double($0).shortStringRepresentation } ?? "—"
        views.alpha = item.views == nil ? 0 : 1
        views.isAccessibilityElement = item.views != nil
        views.accessibilityLabel = item.views.map { String(format: "%@ Views".localized, Double($0).shortStringRepresentation) }
        setLiked(liked)
        updateAudio(audioOn)
        setState(.inactive)
        updateProgress(elapsed: 0, duration: nil)
    }

    func setLiked(_ value: Bool) {
        isLiked = value
        var config = heart.configuration
        config?.image = UIImage(systemName: value ? "heart.fill" : "heart", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold))
        config?.baseForegroundColor = value ? .systemPink : .white
        heart.configuration = config
        heart.accessibilityLabel = (value ? "Remove liked reel" : "Like").localized
        heart.accessibilityValue = value ? "Saved".localized : nil
        // Provider counts remain unmodified. Saving locally is not a network reaction.
    }

    func updateAudio(_ enabled: Bool) {
        var config = sound.configuration
        config?.image = UIImage(systemName: enabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
        sound.configuration = config
        sound.accessibilityLabel = (enabled ? "Mute" : "Unmute").localized
    }

    func setState(_ state: ReelsPlaybackController.State) {
        playbackState = state
        if state == .loading || state == .buffering { spinner.startAnimating() } else { spinner.stopAnimating() }
        play.isHidden = state != .paused || scrubbing
        retry.isHidden = state != .failed
        slider.isEnabled = duration != nil && state != .inactive && state != .failed
    }

    func updateProgress(elapsed: Double, duration: Double?) {
        guard !scrubbing else { return }
        self.duration = duration
        if let duration = duration, let fraction = ReelPlaybackPolicy.fraction(elapsed: elapsed, duration: duration) {
            slider.value = Float(fraction)
            slider.isEnabled = playbackState != .inactive && playbackState != .failed
            timeText.text = format(elapsed) + " / " + format(duration)
            slider.accessibilityValue = format(elapsed) + " / " + format(duration)
        } else {
            slider.value = 0
            slider.isEnabled = false
            timeText.text = "—"
            slider.accessibilityValue = nil
        }
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "—" }
        let value = Int(seconds)
        return String(value / 60) + ":" + String(format: "%02d", value % 60)
    }

    @objc private func profileTapped() { onProfile?() }
    @objc private func likeTapped() { onLike?() }
    @objc private func shareTapped() { onShare?() }
    @objc private func muteTapped() { onMute?() }
    @objc private func playTapped() { onPlay?() }
    @objc private func retryTapped() { onRetry?() }

    @objc private func seekStarted() {
        scrubbing = true
        onSeekStart?()
    }

    @objc private func seekChanged() {
        guard let duration = duration else { return }
        timeText.text = format(Double(slider.value) * duration) + " / " + format(duration)
        // VoiceOver adjusts the slider without delivering a touch-down/up pair.
        if !scrubbing {
            onSeekStart?()
            onSeekEnd?(Double(slider.value))
        }
    }

    @objc private func seekEnded() {
        guard scrubbing else { return }
        scrubbing = false
        onSeekEnd?(Double(slider.value))
    }

    @objc private func seekCancelled() {
        guard scrubbing else { return }
        scrubbing = false
        onSeekEnd?(nil)
    }

    func showHeart(at point: CGPoint) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        heartBurst?.removeFromSuperview()
        let image = UIImageView(image: UIImage(systemName: "heart.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 74, weight: .bold)))
        image.tintColor = .systemPink
        image.sizeToFit()
        image.center = point
        image.isUserInteractionEnabled = false
        image.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        image.alpha = 0
        heartBurst = image
        addSubview(image)
        UIView.animate(withDuration: 0.25, animations: {
            image.alpha = 1
            image.transform = .identity
        }, completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 0.15, options: [], animations: { image.alpha = 0 }, completion: { _ in image.removeFromSuperview() })
        })
    }

    func clear() {
        avatarImage.sd_cancelCurrentImageLoad()
        avatarImage.image = nil
        heartBurst?.removeFromSuperview()
        scrubbing = false
        duration = nil
        setState(.inactive)
        updateProgress(elapsed: 0, duration: nil)
    }
}
