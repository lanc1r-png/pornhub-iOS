import UIKit
import AVFoundation
import SDWebImage

/// Reusable rendering surface. Playback belongs exclusively to ReelsPlaybackController.
final class ReelCollectionViewCell: UICollectionViewCell {
    static let reuseID = "ReelCollectionViewCell"
    private let playerHost = UIView()
    private let renderingLayer = AVPlayerLayer()
    private let poster = UIImageView()
    private let overlay = ReelOverlayView()
    private var readinessObservation: NSKeyValueObservation?
    private(set) var representedID: String?
    var onPlay: (() -> Void)?
    var onHold: ((Bool) -> Void)?
    /// true = force a save (double tap); false = toggle. Return actual saved state.
    var onLike: ((Bool) -> Bool)?
    var onMute: (() -> Void)?
    var onShare: (() -> Void)?
    var onProfile: (() -> Void)?
    var onRetry: (() -> Void)?
    var onSeekStart: (() -> Void)?
    var onSeekEnd: ((Double?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .black
        playerHost.backgroundColor = .black
        playerHost.translatesAutoresizingMaskIntoConstraints = false
        playerHost.clipsToBounds = true
        contentView.addSubview(playerHost)
        playerHost.layer.addSublayer(renderingLayer)
        poster.translatesAutoresizingMaskIntoConstraints = false
        poster.clipsToBounds = true
        poster.isUserInteractionEnabled = false
        poster.backgroundColor = .black
        playerHost.addSubview(poster)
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
        readinessObservation?.invalidate()
        readinessObservation = nil
        poster.isHidden = false
        renderingLayer.player = player
        guard let player = player else { return }
        readinessObservation = renderingLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak player] _, _ in
            DispatchQueue.main.async {
                guard let self = self, let player = player, self.renderingLayer.player === player else { return }
                self.poster.isHidden = self.renderingLayer.isReadyForDisplay
            }
        }
    }

    func detachPlayer() {
        attachPlayer(nil)
        overlay.setState(.inactive)
    }

    func setState(_ state: ReelsPlaybackController.State) { overlay.setState(state) }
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

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderingLayer.frame = playerHost.bounds
        CATransaction.commit()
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
        onSeekStart = nil
        onSeekEnd = nil
    }

    deinit { readinessObservation?.invalidate() }
}
