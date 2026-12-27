//
//  VideoCollectionViewCell.swift
//  ICO-visualizer
//
//  Created by Anonymous on 03/11/21.
//  Copyright © 2021 Anonymous. All rights reserved.
//

import UIKit
import SDWebImage

class VideoCollectionViewCell: FullWidthCollectionViewCell {
    @IBOutlet weak var thumbImageView: UIImageView!
    @IBOutlet weak var titleLabel: UILabel!
    @IBOutlet weak var backgroundCellView: UIView!
    @IBOutlet weak var viewsLabel: UILabel!
    @IBOutlet weak var starLabel: UILabel!
    @IBOutlet weak var durationLabel: UILabel!
    
    @IBOutlet weak var gradientView: UIView!
    @IBOutlet weak var bookmarkIcon: UIImageView!
    
    private var representedURL: URL?

    let gradient: CAGradientLayer = {
        return CAGradientLayer()
    }()
    
    override func awakeFromNib() {
        super.awakeFromNib()
        backgroundCellView.applyCardStyle(cornerRadius: 24)
        // Compact margins so two cards fit per row
        for c in contentView.constraints { c.constant = 4 }
        for c in backgroundCellView.constraints where c.constant == 12 || c.constant == 11 { c.constant = 8 }
        titleLabel.numberOfLines = 2
        let twoLines = UIFont.systemFont(ofSize: 14, weight: .semibold).lineHeight * 2
        titleLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: ceil(twoLines)).isActive = true
        thumbImageView.contentMode = .scaleAspectFill
        thumbImageView.clipsToBounds = true
        thumbImageView.layer.cornerRadius = 16
        thumbImageView.layer.cornerCurve = .continuous
        gradientView.isHidden = true
        titleLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        starLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        starLabel.textColor = ColorLayout.default_orange
        viewsLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        viewsLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        durationLabel.textColor = .white
        Glass.attachBadge(behind: durationLabel, in: backgroundCellView)
    }

    override var isHighlighted: Bool {
        didSet {
            guard !UIAccessibility.isReduceMotionEnabled else { transform = .identity; return }
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedURL = nil
        thumbImageView.sd_cancelCurrentImageLoad()
        thumbImageView.image = nil
        transform = .identity
    }

    func setup(video: Video){
        thumbImageView.sd_cancelCurrentImageLoad()
        representedURL = nil
        thumbImageView.image = nil
        if let thumbUrl = video.thumb ?? video.defaultThumb, let url = URL(string: thumbUrl) {
            representedURL = url
            thumbImageView.sd_imageIndicator = nil
            thumbImageView.sd_setImage(with: url, placeholderImage: nil, options: [.retryFailed, .scaleDownLargeImages, .avoidAutoSetImage], completed: { [weak self] image, _, cacheType, _ in
                guard let self = self, self.representedURL == url, let image = image else { return }
                if cacheType == .none && !UIAccessibility.isReduceMotionEnabled {
                    UIView.transition(with: self.thumbImageView, duration: 0.2, options: .transitionCrossDissolve, animations: { self.thumbImageView.image = image })
                } else {
                    self.thumbImageView.image = image
                }
            })
        } else {
            thumbImageView.sd_cancelCurrentImageLoad()
            thumbImageView.image = nil
        }
        titleLabel.text = video.title
        viewsLabel.text = ""
        var viewsText = ""
        if let views = video.views {
            viewsText += "\(Double(views).shortStringRepresentation) Views"
        }
        if let rating = video.rating?.ratingString, let ratingDouble = Double(rating) {
            viewsText += " | \(String(format: "%.0f", ratingDouble))%"
        }
        self.viewsLabel.text = viewsText
        self.starLabel.text = video.pornstars?.first?.pornstarName ?? ""
        self.durationLabel.text = video.duration ?? ""
        bookmarkIcon.isHidden = !UserBookmakrs.shared.checkVideoBookmarksCointain(video)
    }
}

/// Lightweight catalog card: fixed thumbnail geometry, original image URL and no per-cell blur.
final class HomeVideoCardCell: UICollectionViewCell {
    static let reuseIdentifier = "HomeVideoCardCell"
    private let thumbnail = UIImageView()
    private let titleText = UILabel()
    private let authorText = UILabel()
    private let metadata = UILabel()
    private let duration = UILabel()
    private let durationBadge = UIView()
    private let bookmark = UIImageView(image: UIImage(systemName: "bookmark.fill"))
    private let bookmarkBadge = UIView()
    private var representedURL: URL?
    private var videoAccessibilityText = ""
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.applyCardStyle(cornerRadius: 16)
        contentView.backgroundColor = DesignTokens.card
        thumbnail.contentMode = .scaleAspectFill
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 11
        thumbnail.layer.cornerCurve = .continuous
        thumbnail.backgroundColor = DesignTokens.placeholder
        titleText.font = UIFont.preferredFont(forTextStyle: .subheadline)
        titleText.textColor = .label
        titleText.numberOfLines = 2
        authorText.font = UIFont.preferredFont(forTextStyle: .caption1)
        authorText.textColor = .secondaryLabel
        authorText.numberOfLines = 1
        metadata.font = UIFont.preferredFont(forTextStyle: .caption1)
        metadata.textColor = .secondaryLabel
        metadata.numberOfLines = 1
        for label in [titleText, authorText, metadata] {
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingTail
        }
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        for subview in [thumbnail, titleText, authorText, metadata] { stack.addArrangedSubview(subview) }
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -8),
            thumbnail.heightAnchor.constraint(equalTo: thumbnail.widthAnchor, multiplier: 9.0 / 16.0)
        ])
        for badge in [durationBadge, bookmarkBadge] {
            badge.translatesAutoresizingMaskIntoConstraints = false
            badge.backgroundColor = UIColor.black.withAlphaComponent(0.82)
            badge.layer.cornerRadius = 7
            badge.layer.cornerCurve = .continuous
            thumbnail.addSubview(badge)
        }
        duration.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        duration.textColor = .white
        duration.translatesAutoresizingMaskIntoConstraints = false
        durationBadge.addSubview(duration)
        bookmark.tintColor = .white
        bookmark.contentMode = .scaleAspectFit
        bookmark.translatesAutoresizingMaskIntoConstraints = false
        bookmarkBadge.addSubview(bookmark)
        NSLayoutConstraint.activate([
            durationBadge.trailingAnchor.constraint(equalTo: thumbnail.trailingAnchor, constant: -6),
            durationBadge.bottomAnchor.constraint(equalTo: thumbnail.bottomAnchor, constant: -6),
            duration.leadingAnchor.constraint(equalTo: durationBadge.leadingAnchor, constant: 6),
            duration.trailingAnchor.constraint(equalTo: durationBadge.trailingAnchor, constant: -6),
            duration.topAnchor.constraint(equalTo: durationBadge.topAnchor, constant: 4),
            duration.bottomAnchor.constraint(equalTo: durationBadge.bottomAnchor, constant: -4),
            bookmarkBadge.leadingAnchor.constraint(equalTo: thumbnail.leadingAnchor, constant: 6),
            bookmarkBadge.topAnchor.constraint(equalTo: thumbnail.topAnchor, constant: 6),
            bookmark.leadingAnchor.constraint(equalTo: bookmarkBadge.leadingAnchor, constant: 6),
            bookmark.trailingAnchor.constraint(equalTo: bookmarkBadge.trailingAnchor, constant: -6),
            bookmark.topAnchor.constraint(equalTo: bookmarkBadge.topAnchor, constant: 5),
            bookmark.bottomAnchor.constraint(equalTo: bookmarkBadge.bottomAnchor, constant: -5),
            bookmark.widthAnchor.constraint(equalToConstant: 12),
            bookmark.heightAnchor.constraint(equalToConstant: 16)
        ])
        isAccessibilityElement = true
        accessibilityTraits = [.button]
    }

    required init?(coder: NSCoder) { fatalError("Programmatic cell") }

    static func height(for width: CGFloat, compact: Bool) -> CGFloat {
        let title = ceil(UIFont.preferredFont(forTextStyle: .subheadline).lineHeight) * 2
        let caption = ceil(UIFont.preferredFont(forTextStyle: .caption1).lineHeight)
        let accessibility = UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory
        let lines: CGFloat = compact ? 1 : (accessibility ? 3 : 2)
        return ceil(max(1, width - 16) * 9 / 16 + title + caption * lines + (compact ? 10 : 15) + 18)
    }

    func configure(_ video: Video, compact: Bool) {
        thumbnail.sd_cancelCurrentImageLoad()
        representedURL = nil
        thumbnail.image = nil
        if let source = video.thumb ?? video.defaultThumb, let url = URL(string: source) {
            representedURL = url
            thumbnail.sd_setImage(with: url, placeholderImage: nil, options: [.retryFailed, .scaleDownLargeImages, .avoidAutoSetImage], completed: { [weak self] image, _, cacheType, _ in
                guard let self = self, self.representedURL == url, let image = image else { return }
                if cacheType == .none && !UIAccessibility.isReduceMotionEnabled {
                    UIView.transition(with: self.thumbnail, duration: 0.18, options: [.transitionCrossDissolve, .beginFromCurrentState], animations: { self.thumbnail.image = image })
                } else {
                    self.thumbnail.image = image
                }
            })
        }
        titleText.text = video.title
        let creator = video.pornstars?.first?.pornstarName ?? ""
        authorText.text = creator
        authorText.isHidden = compact || creator.isEmpty
        var stats: [String] = []
        if let views = video.views {
            stats.append(String(format: "%@ Views".localized, Double(views).shortStringRepresentation))
        }
        if let rating = video.rating?.ratingString, let number = Double(rating) {
            stats.append(String(format: "%.0f%%", number))
        }
        if compact && !creator.isEmpty { stats.insert(creator, at: 0) }
        metadata.text = stats.joined(separator: " · ")
        metadata.numberOfLines = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 2 : 1
        metadata.isHidden = stats.isEmpty
        duration.text = video.duration
        durationBadge.isHidden = video.duration?.isEmpty != false
        videoAccessibilityText = [video.title ?? "", creator, video.duration ?? "", stats.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: ", ")
        updateBookmark(video)
    }

    func updateBookmark(_ video: Video) {
        let saved = UserBookmakrs.shared.checkVideoBookmarksCointain(video)
        bookmarkBadge.isHidden = !saved
        accessibilityLabel = videoAccessibilityText
        accessibilityValue = saved ? "Bookmark".localized : nil
    }

    override var isHighlighted: Bool {
        didSet { contentView.alpha = isHighlighted ? 0.75 : 1 }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedURL = nil
        thumbnail.sd_cancelCurrentImageLoad()
        thumbnail.image = nil
        titleText.text = nil
        metadata.text = nil
        authorText.text = nil
        bookmarkBadge.isHidden = true
        durationBadge.isHidden = true
        contentView.alpha = 1
        accessibilityLabel = nil
        accessibilityValue = nil
    }
}
