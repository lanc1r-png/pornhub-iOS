import UIKit
import SDWebImage

/// Independent, cancellable comment pagination. The server may not expose a count;
/// stop when an empty page or a duplicate-only page is returned.
final class CommentsSheetController: UIViewController {
    private let viewKey: String
    private var numericID: String?
    private var cursor = PageCursor()
    private var comments: [VideoComment] = []
    private var request: RequestHandle?
    private let table = UITableView(frame: .zero, style: .plain)
    private let sort = UISegmentedControl(items: ["Popular".localized, "New".localized])
    private let status = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let more = UIButton(type: .system)
    private var loading = false
    private var failed = false

    init(viewKey: String) {
        self.viewKey = viewKey
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func present(from presenter: UIViewController, viewKey: String) {
        let controller = CommentsSheetController(viewKey: viewKey)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.navigationBar.tintColor = ColorLayout.default_orange
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        presenter.present(navigation, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = ColorLayout.default_background
        title = "Comments".localized
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
        sort.selectedSegmentIndex = 0
        sort.addTarget(self, action: #selector(changeSort), for: .valueChanged)
        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = .clear
        table.separatorInset = UIEdgeInsets(top: 0, left: 60, bottom: 0, right: 16)
        table.dataSource = self
        table.register(CommentRow.self, forCellReuseIdentifier: CommentRow.reuseID)
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 100
        table.keyboardDismissMode = .onDrag

        status.font = .preferredFont(forTextStyle: .footnote)
        status.adjustsFontForContentSizeCategory = true
        status.textColor = .secondaryLabel
        status.numberOfLines = 0
        status.textAlignment = .center
        spinner.hidesWhenStopped = true
        more.setTitle("Load more".localized, for: .normal)
        more.titleLabel?.font = .preferredFont(forTextStyle: .body)
        more.titleLabel?.adjustsFontForContentSizeCategory = true
        let minimum = more.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minimum.priority = .defaultHigh
        minimum.isActive = true
        more.addTarget(self, action: #selector(loadNext), for: .touchUpInside)
        let footer = UIStackView(arrangedSubviews: [spinner, status, more])
        footer.axis = .vertical
        footer.spacing = 4
        footer.alignment = .center
        footer.isLayoutMarginsRelativeArrangement = true
        footer.layoutMargins = UIEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
        status.widthAnchor.constraint(lessThanOrEqualTo: footer.layoutMarginsGuide.widthAnchor).isActive = true
        let stack = UIStackView(arrangedSubviews: [sort, table, footer])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        loadNext()
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func changeSort() {
        request?.cancel()
        cursor.reset()
        comments.removeAll()
        loading = false
        failed = false
        table.reloadData()
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
        loadNext()
    }

    @objc private func loadNext() {
        guard let token = cursor.begin() else { return }
        loading = true
        failed = false
        updateFooter()
        request = VideoExtras.loadCommentsPage(viewKey: viewKey, numericID: numericID, page: cursor.next,
                                               popular: sort.selectedSegmentIndex == 0) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let page):
                var known = Set(self.comments)
                let fresh = page.comments.filter { known.insert($0).inserted }
                guard self.cursor.finish(token, success: true, end: fresh.isEmpty) else { return }
                self.numericID = page.numericID
                let start = self.comments.count
                self.comments.append(contentsOf: fresh)
                if start == 0 { self.table.reloadData() }
                else if !fresh.isEmpty {
                    self.table.insertRows(at: (start..<self.comments.count).map { IndexPath(row: $0, section: 0) }, with: .none)
                }
            case .failure(let error):
                guard self.cursor.finish(token, success: false) else { return }
                self.failed = true
                self.status.text = error.localizedDescription
            }
            self.loading = false
            self.request = nil
            self.updateFooter()
        }
    }

    private func updateFooter() {
        if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
        more.isEnabled = !loading
        more.isHidden = loading || cursor.ended
        more.setTitle((failed ? "Retry loading" : "Load more").localized, for: .normal)
        if !failed {
            if loading { status.text = "Loading…".localized }
            else if comments.isEmpty && cursor.ended { status.text = "No comments yet".localized }
            else { status.text = nil }
        }
        status.isHidden = status.text == nil
    }

    deinit { request?.cancel() }
}

extension CommentsSheetController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { comments.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: CommentRow.reuseID, for: indexPath) as! CommentRow
        cell.configure(comments[indexPath.row])
        return cell
    }
}

private final class CommentRow: UITableViewCell {
    static let reuseID = "CommentRow"
    private let avatar = UIImageView()
    private let name = UILabel()
    private let date = UILabel()
    private let body = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        avatar.contentMode = .scaleAspectFill
        avatar.clipsToBounds = true
        avatar.layer.cornerRadius = 18
        avatar.backgroundColor = DesignTokens.placeholder
        avatar.tintColor = .secondaryLabel
        avatar.widthAnchor.constraint(equalToConstant: 36).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: 36).isActive = true
        name.font = .preferredFont(forTextStyle: .headline)
        date.font = .preferredFont(forTextStyle: .caption1)
        date.textColor = .secondaryLabel
        body.font = .preferredFont(forTextStyle: .body)
        for label in [name, date, body] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let text = UIStackView(arrangedSubviews: [name, date, body])
        text.axis = .vertical
        text.spacing = 3
        let row = UIStackView(arrangedSubviews: [avatar, text])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ comment: VideoComment) {
        name.text = comment.user
        date.text = comment.date
        body.text = comment.text
        avatar.sd_cancelCurrentImageLoad()
        avatar.image = UIImage(systemName: "person.crop.circle")
        if let url = comment.avatarURL {
            avatar.sd_setImage(with: url, placeholderImage: avatar.image,
                               options: [.scaleDownLargeImages], completed: nil)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.sd_cancelCurrentImageLoad()
        avatar.image = nil
        name.text = nil
        date.text = nil
        body.text = nil
    }
}
