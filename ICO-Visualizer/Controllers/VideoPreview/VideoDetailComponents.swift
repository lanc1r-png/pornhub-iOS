import UIKit
import SDWebImage

// MARK: - Wrapping chips layout

final class WrapView: UIView {
    var spacing: CGFloat = 8
    private var heightConstraint: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: 0)
        heightConstraint?.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let maxWidth = bounds.width
        guard maxWidth > 0 else { return }
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(CGSize(width: maxWidth, height: CGFloat.greatestFiniteMagnitude))
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.frame = CGRect(x: x, y: y, width: min(size.width, maxWidth), height: size.height)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        let total = y + rowHeight
        if heightConstraint?.constant != total {
            heightConstraint?.constant = total
        }
    }
}

// MARK: - Small building blocks

final class ChipControl: UIControl {
    private let label = UILabel()

    init(text: String, highlighted: Bool) {
        super.init(frame: .zero)
        layer.cornerCurve = .continuous
        layer.cornerRadius = 15
        backgroundColor = highlighted ? ColorLayout.default_orange.withAlphaComponent(0.18) : UIColor.white.withAlphaComponent(0.08)
        label.text = text
        label.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        label.textColor = highlighted ? ColorLayout.default_orange : UIColor.white.withAlphaComponent(0.85)
        label.isUserInteractionEnabled = false
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fitted = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        return CGSize(width: ceil(fitted.width) + 28, height: ceil(fitted.height) + 14)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 14, dy: 7)
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }
}

func makeChip(_ text: String, highlighted: Bool = false) -> ChipControl {
    return ChipControl(text: text, highlighted: highlighted)
}

func makeSectionLabel(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
    label.textColor = UIColor.white.withAlphaComponent(0.5)
    return label
}

final class StatTile: UIView {
    init(value: String, caption: String) {
        super.init(frame: .zero)
        applyCardStyle(cornerRadius: 18)
        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 17, weight: .bold)
        valueLabel.textColor = .white
        valueLabel.textAlignment = .center
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.7
        let captionLabel = UILabel()
        captionLabel.text = caption
        captionLabel.font = UIFont.systemFont(ofSize: 11, weight: .medium)
        captionLabel.textColor = UIColor.white.withAlphaComponent(0.5)
        captionLabel.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [valueLabel, captionLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

final class RelatedCard: UIControl {
    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let durationLabel = UILabel()
    var onTap: (() -> Void)?

    init(video: Video) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        applyCardStyle(cornerRadius: 20)

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = 14
        imageView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        imageView.isUserInteractionEnabled = false
        if let thumb = video.thumb, let url = URL(string: thumb) { imageView.sd_setImage(with: url, completed: nil) }

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = video.title
        titleLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        titleLabel.isUserInteractionEnabled = false

        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        durationLabel.text = video.duration
        durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        durationLabel.textColor = .white
        durationLabel.isUserInteractionEnabled = false

        addSubview(imageView)
        addSubview(titleLabel)
        addSubview(durationLabel)
        let badge = Glass.attachBadge(behind: durationLabel, in: self, insets: UIEdgeInsets(top: 3, left: 7, bottom: 3, right: 7))
        badge.isUserInteractionEnabled = false

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: 9.0 / 16.0),
            durationLabel.trailingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: -14),
            durationLabel.bottomAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -10),
            titleLabel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10)
        ])
        // Keep the titles a uniform height
        titleLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: ceil(UIFont.systemFont(ofSize: 13, weight: .semibold).lineHeight * 2)).isActive = true
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tapped() { onTap?() }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }
}

final class CommentView: UIView {
    init(comment: VideoComment) {
        super.init(frame: .zero)
        applyCardStyle(cornerRadius: 20)

        let avatar = UIImageView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.layer.cornerRadius = 18
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        avatar.image = UIImage(systemName: "person.fill")
        avatar.tintColor = UIColor.white.withAlphaComponent(0.3)
        if let url = comment.avatarURL {
            avatar.sd_setImage(with: url, placeholderImage: UIImage(systemName: "person.fill"), options: [], completed: nil)
        }

        let name = UILabel()
        name.text = comment.user
        name.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        name.textColor = ColorLayout.default_orange

        let date = UILabel()
        date.text = comment.date
        date.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        date.textColor = UIColor.white.withAlphaComponent(0.45)

        let header = UIStackView(arrangedSubviews: [name, UIView(), date])
        header.axis = .horizontal
        header.alignment = .center

        let text = UILabel()
        text.text = comment.text
        text.numberOfLines = 0
        text.font = UIFont.systemFont(ofSize: 15, weight: .regular)
        text.textColor = UIColor.white.withAlphaComponent(0.92)

        let column = UIStackView(arrangedSubviews: [header, text])
        column.axis = .vertical
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false

        addSubview(avatar)
        addSubview(column)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            avatar.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            avatar.widthAnchor.constraint(equalToConstant: 36),
            avatar.heightAnchor.constraint(equalToConstant: 36),
            column.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 10),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            column.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

// MARK: - Screen

final class OwnerChip: UIControl {
    var onTap: (() -> Void)?

    init(owner: VideoOwner) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        applyCardStyle(cornerRadius: 24)

        let avatar = UIView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.backgroundColor = ColorLayout.default_orange.withAlphaComponent(0.2)
        avatar.layer.cornerRadius = 20
        avatar.layer.borderWidth = 1.5
        avatar.layer.borderColor = ColorLayout.default_orange.cgColor
        avatar.isUserInteractionEnabled = false
        let initial = UILabel()
        initial.translatesAutoresizingMaskIntoConstraints = false
        initial.text = String(owner.name.prefix(1)).uppercased()
        initial.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        initial.textColor = ColorLayout.default_orange
        avatar.addSubview(initial)

        let name = UILabel()
        name.text = owner.name
        name.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        name.textColor = .white
        let caption = UILabel()
        let info = [owner.subscribers, owner.videosCount].compactMap { $0 }.joined(separator: " · ")
        caption.text = info.isEmpty ? "Channel".localized : info
        caption.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        caption.textColor = UIColor.white.withAlphaComponent(0.6)
        let texts = UIStackView(arrangedSubviews: [name, caption])
        texts.axis = .vertical
        texts.spacing = 2
        texts.translatesAutoresizingMaskIntoConstraints = false
        texts.isUserInteractionEnabled = false

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        chevron.tintColor = UIColor.white.withAlphaComponent(0.5)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.isUserInteractionEnabled = false

        addSubview(avatar)
        addSubview(texts)
        addSubview(chevron)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            avatar.centerYAnchor.constraint(equalTo: centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 40),
            avatar.heightAnchor.constraint(equalToConstant: 40),
            initial.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            initial.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
            texts.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            texts.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -8),
            texts.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 64)
        ])
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tapped() { onTap?() }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            }
        }
    }
}
