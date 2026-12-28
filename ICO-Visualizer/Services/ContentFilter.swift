import Foundation

extension Notification.Name {
    static let contentFilterChanged = Notification.Name("ContentFilterChanged")
}

/// Snapshot for one page. Only use published content metadata, never infer from people.
struct ContentFilter: Equatable {
    let hideGay: Bool
    let hideTrans: Bool

    static var current: Self { read(.standard) }

    static func read(_ defaults: UserDefaults) -> Self {
        Self(hideGay: defaults.object(forKey: "filter.hideGay") as? Bool ?? true,
             hideTrans: defaults.object(forKey: "filter.hideTrans") as? Bool ?? true)
    }

    func save(to defaults: UserDefaults = .standard) {
        guard self != Self.read(defaults) else { return }
        defaults.set(hideGay, forKey: "filter.hideGay")
        defaults.set(hideTrans, forKey: "filter.hideTrans")
        NotificationCenter.default.post(name: .contentFilterChanged, object: nil)
    }

    private static let gayTerms: Set<String> = [
        "gay", "gays", "gayporn", "gaysex", "gaymen", "gaymale", "gayvideos",
        "гей", "геи", "геев", "геями", "гейское", "гейпорно", "гейский", "гейские"
    ]
    private static let transTerms: Set<String> = [
        "trans", "transgender", "transgenders", "transsexual", "transsexuals",
        "transwoman", "transwomen", "transgirl", "transgirls", "transman", "transmen",
        "transporn", "transsex", "tgirl", "tgirls", "shemale", "shemales", "ladyboy",
        "ladyboys", "tranny", "trannies", "ftm", "mtf", "транс", "трансы",
        "трансов", "трансами", "трансгендер", "трансгендеры", "транссексуал",
        "транссексуалы", "транссексуалки", "транссексуалка", "транспорно", "шимейл"
    ]

    func hides(_ text: String?) -> Bool {
        guard hideGay || hideTrans, let text = text else { return false }
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.contains { part in
            let word = String(part)
            return (hideGay && Self.gayTerms.contains(word)) ||
                (hideTrans && Self.transTerms.contains(word))
        }
    }

    func hides(_ video: Video) -> Bool {
        if hides(video.segment) || hides(video.title) { return true }
        if video.categories?.contains(where: { hides($0.category) }) == true { return true }
        return video.tags?.contains(where: { hides($0.tagName) }) == true
    }

    func allowsReel(tags: [String]?, description: String? = nil, url: String?) -> Bool {
        guard let url = url, let link = URL(string: url), link.host != nil,
              ["http", "https"].contains(link.scheme?.lowercased() ?? "") else { return false }
        return !hides(description) && tags?.contains(where: { hides($0) }) != true
    }
}

/// A page is committed only on success. Reload invalidates all earlier callbacks.
struct PageCursor {
    private(set) var next = 1
    private(set) var ended = false
    private var pending: UUID?

    mutating func reset() { self = Self() }

    mutating func begin() -> UUID? {
        guard pending == nil, !ended else { return nil }
        let id = UUID()
        pending = id
        return id
    }

    mutating func finish(_ id: UUID, success: Bool, end: Bool = false) -> Bool {
        guard pending == id else { return false }
        pending = nil
        if success { next += 1; ended = end }
        return true
    }
}
