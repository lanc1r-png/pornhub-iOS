import UIKit

final class ReelSourceSelectionViewController: UITableViewController {
    private let sources: [APIService.ReelSource] = [.redgifs, .xxxtik, .tikporn]

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Programmatic source picker") }

    static func label(_ source: APIService.ReelSource) -> String {
        switch source {
        case .redgifs: return "Redgifs".localized
        case .xxxtik: return "XXX Tik".localized
        case .tikporn: return "Tik Porn".localized
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Select Reels source".localized
        tableView.backgroundColor = ColorLayout.default_background
        tableView.rowHeight = UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sources.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "source") ?? UITableViewCell(style: .default, reuseIdentifier: "source")
        let source = sources[indexPath.row]
        let selected = source == UserPreferences.shared.reelSource
        var config = cell.defaultContentConfiguration()
        config.text = Self.label(source)
        config.textProperties.numberOfLines = 0
        config.textProperties.font = .preferredFont(forTextStyle: .body)
        cell.contentConfiguration = config
        cell.accessoryType = selected ? .checkmark : .none
        cell.accessibilityTraits = selected ? [.button, .selected] : .button
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let source = sources[indexPath.row]
        guard source != UserPreferences.shared.reelSource else { return }
        UserPreferences.shared.reelSource = source
        NotificationCenter.default.post(name: .didChangeReelPreference, object: nil)
        tableView.reloadData()
    }
}
