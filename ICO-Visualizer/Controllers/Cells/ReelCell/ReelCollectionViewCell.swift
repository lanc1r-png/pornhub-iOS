import UIKit
import AVFoundation
import SDWebImage

/// Let UIKit size the AVPlayerLayer itself, rather than a cell layout pass
/// trying to predict the final bounds of its Auto Layout children.
private final class ReelPlayerSurface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Reusable rendering surface. Playback belongs exclusively to ReelsPlaybackController.
final class ReelCollectionViewCell: UICollectionViewCell {
    static let reuseID = "ReelCollectionViewCell"
    private let playerHost = ReelPlayerSurface()
    private var renderingLayer: AVPlayerLayer { playerHost.playerLayer }
    private let poster = UIImageView()
    private let overlay = ReelOverlayView()
    private var readinessObservation: NSKeyValueObservation?
    private var playbackState: ReelsPlaybackController.State = .inactive
    private var displayTimeout: DispatchWorkItem?
    private var displayTimeoutID: UUID?
    private(set) var representedID: String?
    var onPlay: (() -> Void)?
    var onHold: ((Bool) -> Void)?
    /// true = force a save (double tap); false = toggle. Return actual saved state.
    var onLike: ((Bool) -> Bool)?
    var onMute: (() -> Void)?
    var onShare: (() -> Void)?
    var onProfile: (() -> Void)?
    var onRetry: (() -> Void)?
    var onDisplayTimeout: ((AVPlayer) -> Void)?
    var onSeekStart: (() -> Void)?
    var onSeekEnd: ((Double?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .black
        playerHost.backgroundColor = .black
        playerHost.translatesAutoresizingMaskIntoConstraints = false
        playerHost.clipsToBounds = true
        contentView.addSubview(playerHost)
        poster.translatesAutoresizingMaskIntoConstraints = false
        poster.clipsToBounds = true
        poster.isUserInteractionEnabled = false
        poster.backgroundColor = .black
        contentView.addSubview(poster)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(overlay)
        for subview in [playerHost, overlay] {
            NSLayoutConstraint.activate([
                subview.topAnchor.constraint(equalTo: contentView.topAnchor),
                subview.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
                subview.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                subview.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
            ])
        }
        NSLayoutConstraint.activate([
            poster.topAnchor.constraint(equalTo: playerHost.topAnchor),
            poster.bottomAnchor.constraint(equalTo: playerHost.bottomAnchor),
            poster.leadingAnchor.constraint(equalTo: playerHost.leadingAnchor),
            poster.trailingAnchor.constraint(equalTo: playerHost.trailingAnchor)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        tap.require(toFail: double)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        playerHost.addGestureRecognizer(tap)
        playerHost.addGestureRecognizer(double)
        playerHost.addGestureRecognizer(hold)
        overlay.onPlay = { [weak self] in self?.onPlay?() }
        overlay.onLike = { [weak self] in
            guard let self = self, let liked = self.onLike?(false) else { return }
            self.overlay.setLiked(liked)
        }
        overlay.onMute = { [weak self] in self?.onMute?() }
        overlay.onShare = { [weak self] in self?.onShare?() }
        overlay.onProfile = { [weak self] in self?.onProfile?() }
        overlay.onRetry = { [weak self] in self?.onRetry?() }
        overlay.onSeekStart = { [weak self] in self?.onSeekStart?() }
        overlay.onSeekEnd = { [weak self] fraction in self?.onSeekEnd?(fraction) }
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Play or pause".localized, target: self, selector: #selector(accessibilityToggle))
        ]
    }

    required init?(coder: NSCoder) { fatalError("Programmatic cell") }

    func configure(item: ReelElement, liked: Bool, audioOn: Bool) {
        detachPlayer()
        representedID = item.identifier
        let portrait = (item.width ?? 0) > 0 && (item.height ?? 0) > (item.width ?? 0)
        renderingLayer.videoGravity = portrait ? .resizeAspectFill : .resizeAspect
        poster.contentMode = portrait ? .scaleAspectFill : .scaleAspectFit
        poster.sd_cancelCurrentImageLoad()
        poster.image = nil
        poster.isHidden = false
        if let url = ReelPlaybackPolicy.validURL(item.posterURL) {
            poster.sd_setImage(with: url, placeholderImage: nil, options: [.scaleDownLargeImages], completed: nil)
        }
        overlay.configure(item: item, liked: liked, audioOn: audioOn)
    }

    func attachPlayer(_ player: AVPlayer?) {
        guard renderingLayer.player !== player else { return }
        cancelDisplayTimeout()
        readinessObservation?.invalidate()
        readinessObservation = nil
        poster.isHidden = false
        renderingLayer.player = player
        guard let player = player else { return }
        readinessObservation = renderingLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak player] _, _ in
            DispatchQueue.main.async {
                guard let self = self, let player = player, self.renderingLayer.player === player else { return }
                self.updateDisplayState()
            }
        }
        updateDisplayState()
    }

    func detachPlayer() {
        playbackState = .inactive
        cancelDisplayTimeout()
        attachPlayer(nil)
        poster.isHidden = false
        overlay.setState(.inactive)
    }

    func setState(_ state: ReelsPlaybackController.State) {
        playbackState = state
        updateDisplayState()
    }

    private func updateDisplayState() {
        guard let player = renderingLayer.player else {
            cancelDisplayTimeout()
            poster.isHidden = false
            overlay.setState(playbackState)
            return
        }
        let ready = renderingLayer.isReadyForDisplay
        poster.isHidden = ready
        // A running timebase does not guarantee that a video frame is visible.
        if playbackState == .playing && !ready {
            overlay.setState(.buffering)
            guard displayTimeout == nil else { return }
            let id = UUID()
            displayTimeoutID = id
            let work = DispatchWorkItem { [weak self, weak player] in
                guard let self = self, let player = player, self.displayTimeoutID == id,
                      self.renderingLayer.player === player, self.playbackState == .playing,
                      !self.renderingLayer.isReadyForDisplay else { return }
                self.cancelDisplayTimeout()
                self.onDisplayTimeout?(player)
            }
            displayTimeout = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: work)
        } else {
            cancelDisplayTimeout()
            overlay.setState(playbackState)
        }
    }

    private func cancelDisplayTimeout() {
        displayTimeout?.cancel()
        displayTimeout = nil
        displayTimeoutID = nil
    }
    func updateProgress(elapsed: Double, duration: Double?) { overlay.updateProgress(elapsed: elapsed, duration: duration) }
    func updateAudio(_ enabled: Bool) { overlay.updateAudio(enabled) }
    func updateLiked(_ liked: Bool) { overlay.setLiked(liked) }

    @objc private func tapped() { onPlay?() }
    @objc private func accessibilityToggle() -> Bool { onPlay?(); return onPlay != nil }
    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        if onLike?(true) == true { overlay.showHeart(at: recognizer.location(in: overlay)) }
    }
    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: onHold?(true)
        case .ended, .cancelled, .failed: onHold?(false)
        default: break
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        detachPlayer()
        representedID = nil
        poster.sd_cancelCurrentImageLoad()
        poster.image = nil
        overlay.clear()
        onPlay = nil
        onHold = nil
        onLike = nil
        onMute = nil
        onShare = nil
        onProfile = nil
        onRetry = nil
        onDisplayTimeout = nil
        onSeekStart = nil
        onSeekEnd = nil
    }

    deinit { readinessObservation?.invalidate(); displayTimeout?.cancel() }
}
