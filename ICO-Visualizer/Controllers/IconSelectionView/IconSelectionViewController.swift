import UIKit

final class IconSelectionViewController: UITableViewController {
    private struct Icon {
        let id: String?
        let title: String
        let image: String
    }

    private static let candidates = [
        Icon(id: nil, title: "Default Icon", image: "AppIconBase"),
        Icon(id: "AlternateAppIconDuet", title: "Duet", image: "AppIconDuet"),
        Icon(id: "AlternateAppIconSphere", title: "Sphere", image: "AppIconSphere"),
        Icon(id: "AlternateAppIconArmony", title: "Armony", image: "AppIconArmony"),
        Icon(id: "AlternateAppIconBase2", title: "Base 2", image: "AppIconBase2"),
        Icon(id: "AlternateAppIconBase3", title: "Base 3", image: "AppIconBase3"),
        Icon(id: "AlternateAppIconBase4", title: "Base 4", image: "AppIconBase4"),
        Icon(id: "AlternateAppIconDevelop", title: "Develop", image: "AppIconDevelop"),
        Icon(id: "AlternateAppIconDevelopPremium", title: "Develop Premium", image: "AppIconDevelopPremium"),
        Icon(id: "AlternateAppIconSport", title: "Sport", image: "AppIconSport")
    ]

    private var icons: [Icon] = []
    private var changing = false

    static var currentTitle: String {
        candidates.first { $0.id == UIApplication.shared.alternateIconName }?.title.localized ?? "Default Icon".localized
    }

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Programmatic icon picker") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Select App Icon".localized
        tableView.backgroundColor = ColorLayout.default_background
        tableView.rowHeight = UITableView.automaticDimension
        let info = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let declared = info?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
        icons = Self.candidates.filter { $0.id.map { declared[$0] != nil } ?? true }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { icons.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        UIApplication.shared.supportsAlternateIcons ? nil : "Alternate icons are unavailable on this device.".localized
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "icon") ?? UITableViewCell(style: .default, reuseIdentifier: "icon")
        let icon = icons[indexPath.row]
        let selected = UIApplication.shared.alternateIconName == icon.id
        var config = cell.defaultContentConfiguration()
        config.text = icon.title.localized
        config.textProperties.font = .preferredFont(forTextStyle: .body)
        config.textProperties.numberOfLines = 0
        config.image = UIImage(named: icon.image) ?? UIImage(systemName: "app")
        config.imageProperties.maximumSize = CGSize(width: 52, height: 52)
        config.imageProperties.cornerRadius = 11
        cell.contentConfiguration = config
        cell.accessoryType = selected ? .checkmark : .none
        cell.accessibilityTraits = selected ? [.button, .selected] : .button
        cell.selectionStyle = UIApplication.shared.supportsAlternateIcons ? .default : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let icon = icons[indexPath.row]
        guard UIApplication.shared.supportsAlternateIcons, !changing, UIApplication.shared.alternateIconName != icon.id else { return }
        changing = true
        UIApplication.shared.setAlternateIconName(icon.id) { [weak self] error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.changing = false
                self.tableView.reloadData()
                if let error = error {
                    let alert = UIAlertController(title: "Could not change icon".localized, message: error.localizedDescription, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }
}
