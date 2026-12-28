import UIKit
import SDWebImage

final class SettingsViewController: UITableViewController {
    private struct Row {
        let title: String
        var subtitle: String? = nil
        let image: String
        var tint: UIColor = ColorLayout.default_orange
        var toggle: Bool? = nil
        var toggleAction: ((Bool) -> Void)? = nil
        var action: (() -> Void)? = nil
        var destructive = false
    }

    private struct Section {
        let title: String
        let footer: String?
        let rows: [Row]
    }

    private var sections: [Section] = []
    private var clearingCache = false
    private let prefs = PlaybackPreferences.current

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Programmatic settings") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings".localized
        tableView.backgroundColor = ColorLayout.default_background
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 56
        rebuild()
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: .contentFilterChanged, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func reelChanged() {
        NotificationCenter.default.post(name: .reelPlaybackPreferencesDidChange, object: nil)
    }

    private func route(_ controller: UIViewController, title: String) {
        controller.title = title.localized
        navigationController?.pushViewController(controller, animated: true)
    }

    @objc private func rebuild() {
        let filter = ContentFilter.current
        let user = UserPreferences.shared
        let quality = prefs.preferredQuality.flatMap { $0 > 0 ? "\($0)p" : nil } ?? "Auto".localized
        let source = ReelSourceSelectionViewController.label(user.reelSource)
        var result: [Section] = []
        result.append(Section(title: "Appearance".localized, footer: nil, rows: [
                Row(title: "Select App Icon".localized, subtitle: IconSelectionViewController.currentTitle, image: "app.badge", action: { [weak self] in
                    self?.route(IconSelectionViewController(), title: "Select App Icon")
                })
            ]))
        result.append(Section(title: "Video playback".localized, footer: "Native player settings apply to newly opened videos.".localized, rows: [
                Row(title: "Default quality".localized, subtitle: quality, image: "slider.horizontal.3", action: { [weak self] in self?.chooseQuality() }),
                Row(title: "Autoplay native player".localized, image: "play.circle", toggle: prefs.autoplay, toggleAction: { value in
                    PlaybackPreferences.current.autoplay = value
                }),
                Row(title: "Remember playback position".localized, image: "clock.arrow.circlepath", toggle: prefs.rememberPosition, toggleAction: { value in
                    PlaybackPreferences.current.rememberPosition = value
                }),
                Row(title: "Skip interval".localized, subtitle: String(format: "%d seconds".localized, prefs.seekInterval), image: "goforward.10", action: { [weak self] in self?.chooseInterval() }),
                Row(title: "Picture in Picture".localized, image: "pip", toggle: prefs.pictureInPicture, toggleAction: { value in
                    PlaybackPreferences.current.pictureInPicture = value
                })
            ]))
        result.append(Section(title: "Reels".localized, footer: "Preloading is also limited automatically by power, memory and temperature.".localized, rows: [
                Row(title: "Select Reels source".localized, subtitle: source, image: "rectangle.stack", action: { [weak self] in
                    self?.route(ReelSourceSelectionViewController(), title: "Select Reels source")
                }),
                Row(title: "Prefer HD".localized, image: "play.rectangle", toggle: user.preferHDReels, toggleAction: { [weak self] value in
                    UserPreferences.shared.preferHDReels = value
                    self?.reelChanged()
                }),
                Row(title: "Sound".localized, image: "speaker.wave.2", toggle: user.isAudioOn, toggleAction: { [weak self] value in
                    UserPreferences.shared.isAudioOn = value
                    self?.reelChanged()
                }),
                Row(title: "Preload next reel".localized, image: "arrow.down.circle", toggle: prefs.reelPreload, toggleAction: { [weak self] value in
                    PlaybackPreferences.current.reelPreload = value
                    self?.reelChanged()
                })
            ]))
        result.append(Section(title: "Content filters".localized, footer: "Filters use available content metadata and do not delete saved items.".localized, rows: [
                Row(title: "Hide gay videos".localized, image: "line.3.horizontal.decrease.circle", toggle: filter.hideGay, toggleAction: { value in
                    let current = ContentFilter.current
                    ContentFilter(hideGay: value, hideTrans: current.hideTrans).save()
                }),
                Row(title: "Hide trans videos".localized, image: "line.3.horizontal.decrease.circle", toggle: filter.hideTrans, toggleAction: { value in
                    let current = ContentFilter.current
                    ContentFilter(hideGay: current.hideGay, hideTrans: value).save()
                })
            ]))
        result.append(Section(title: "Library and history".localized, footer: "Optional local history keeps up to 200 native-playback entries for 30 days. Turning it off stops new entries; clear existing history separately.".localized, rows: [
                Row(title: "Record viewing history".localized, image: "clock", toggle: prefs.historyEnabled, toggleAction: { value in
                    PlaybackPreferences.current.historyEnabled = value
                }),
                Row(title: "Clear viewing history".localized, image: "trash", tint: .systemRed, action: { [weak self] in self?.clearHistory() }, destructive: true),
                Row(title: "Clear resume positions".localized, image: "arrow.counterclockwise", tint: .systemRed, action: { [weak self] in self?.clearResume() }, destructive: true)
            ]))
        result.append(Section(title: "Storage".localized, footer: "Clearing cached catalogs and images does not remove bookmarks, collections, moments or liked reels.".localized, rows: [
                Row(title: "Clear image and catalog cache".localized, subtitle: clearingCache ? "Clearing…".localized : nil, image: "externaldrive", action: { [weak self] in self?.clearCaches() })
            ]))
        result.append(Section(title: "Privacy".localized, footer: "Existing PIN and Face ID behavior is unchanged.".localized, rows: [
                Row(title: "Face ID".localized, image: "faceid", toggle: user.faceIdEnabled, toggleAction: { value in
                    UserPreferences.shared.faceIdEnabled = value
                }),
                Row(title: "Setup a fake PIN".localized, image: "lock", action: { [weak self] in
                    let controller = PinSetupViewController()
                    controller.pinType = .fakePin
                    self?.route(controller, title: "Setup a fake PIN")
                })
            ]))
        result.append(Section(title: "Accessibility and language".localized, footer: "The app follows the system language, Dynamic Type, Reduce Motion and Reduce Transparency settings.".localized, rows: [
                Row(title: "App system settings".localized, image: "accessibility", action: {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                })
            ]))
        result.append(Section(title: "About".localized, footer: nil, rows: [
                Row(title: "Version".localized, subtitle: version, image: "info.circle")
            ]))
        sections = result
        tableView.reloadData()
    }

    private var version: String {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return version + " (" + build + ")"
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].title }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = sections[indexPath.section].rows[indexPath.row]
        let reuse = "settings-row"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuse) ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuse)
        var config = cell.defaultContentConfiguration()
        config.text = item.title
        config.textProperties.font = .preferredFont(forTextStyle: .body)
        config.textProperties.numberOfLines = 0
        config.textProperties.color = item.destructive ? .systemRed : .label
        config.secondaryText = item.subtitle
        config.secondaryTextProperties.font = .preferredFont(forTextStyle: .caption1)
        config.secondaryTextProperties.numberOfLines = 0
        config.image = UIImage(systemName: item.image)
        config.imageProperties.tintColor = item.tint
        config.imageProperties.reservedLayoutSize = CGSize(width: 25, height: 25)
        cell.contentConfiguration = config
        cell.accessoryView = nil
        cell.accessoryType = item.action == nil ? .none : .disclosureIndicator
        cell.selectionStyle = item.action == nil ? .none : .default
        if let value = item.toggle {
            let control = UISwitch()
            control.isOn = value
            control.accessibilityLabel = item.title
            control.addAction(UIAction { [weak control] _ in
                guard let control = control else { return }
                item.toggleAction?(control.isOn)
            }, for: .valueChanged)
            cell.accessoryView = control
            cell.accessoryType = .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].rows[indexPath.row].action?()
    }

    private func chooseQuality() {
        let options: [(String, Int?)] = [("Auto".localized, nil), ("240p", 240), ("360p", 360), ("480p", 480), ("720p", 720), ("1080p", 1080), ("1440p", 1440), ("2160p", 2160)]
        let dialog = UIAlertController(title: "Default quality".localized, message: "Only qualities supplied by the source are used.".localized, preferredStyle: .alert)
        for (title, value) in options {
            let selected = prefs.preferredQuality == value || (value == nil && prefs.preferredQuality == 0)
            dialog.addAction(UIAlertAction(title: (selected ? "✓ " : "") + title, style: .default) { [weak self] _ in
                PlaybackPreferences.current.preferredQuality = value
                self?.rebuild()
            })
        }
        dialog.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        present(dialog, animated: true)
    }

    private func chooseInterval() {
        let dialog = UIAlertController(title: "Skip interval".localized, message: nil, preferredStyle: .alert)
        for seconds in [5, 10, 15, 30] {
            let title = String(format: "%d seconds".localized, seconds)
            dialog.addAction(UIAlertAction(title: (seconds == prefs.seekInterval ? "✓ " : "") + title, style: .default) { [weak self] _ in
                PlaybackPreferences.current.seekInterval = seconds
                self?.rebuild()
            })
        }
        dialog.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        present(dialog, animated: true)
    }

    private func confirm(title: String, message: String, action: @escaping () -> Void) {
        let alert = UIAlertController(title: title.localized, message: message.localized, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        alert.addAction(UIAlertAction(title: "Clear".localized, style: .destructive) { _ in action() })
        present(alert, animated: true)
    }

    private func clearHistory() {
        confirm(title: "Clear viewing history", message: "Other saved items will not be removed.") { [weak self] in
            guard let self = self else { return }
            do { try LibraryStore.shared.clearHistory(); LibraryUI.feedback("Cleared".localized, on: self) }
            catch { LibraryUI.report(error, on: self) }
        }
    }

    private func clearResume() {
        confirm(title: "Clear resume positions", message: "Saved videos and moments stay in your library.") { [weak self] in
            PlaybackResumeStore.shared.clear { [weak self] success in
                guard let self = self else { return }
                LibraryUI.feedback((success ? "Cleared" : "Could not clear resume positions").localized, on: self)
            }
        }
    }

    private func clearCaches() {
        guard !clearingCache else { return }
        confirm(title: "Clear image and catalog cache", message: "Cached images and catalog data will be downloaded again when needed.") { [weak self] in
            guard let self = self else { return }
            self.clearingCache = true
            self.rebuild()
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let catalogCleared = CatalogCache.shared.clear()
                DispatchQueue.main.async { [weak self = self] in
                    SDImageCache.shared.clearMemory()
                    SDImageCache.shared.clearDisk(onCompletion: { [weak self = self] in
                        DispatchQueue.main.async {
                            guard let self = self else { return }
                            self.clearingCache = false
                            self.rebuild()
                            if !catalogCleared { LibraryUI.feedback("Could not clear catalog cache".localized, on: self) }
                        }
                    })
                }
            }
        }
    }
}
