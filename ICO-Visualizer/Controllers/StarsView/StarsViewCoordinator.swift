import Foundation

final class StarsViewCoordinator {
    private(set) var stars: [StarElement] = []
    private var allStars: [StarElement] = []
    private weak var delegate: StarsViewControllerDelegate?
    private var request: RequestHandle?
    private var generation = UUID()
    private var query = ""
    private(set) var fromCache = false
    private(set) var isLoading = false

    func findStar(named name: String) -> Star? {
        allStars.first { $0.star?.starName?.caseInsensitiveCompare(name) == .orderedSame }?.star
    }

    init(_ delegate: StarsViewControllerDelegate) { self.delegate = delegate }
    deinit { request?.cancel() }

    func filterStars(filter: String) {
        query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let term = query
        stars = allStars.filter {
            term.isEmpty || $0.star?.starName?.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        delegate?.reloadView()
    }

    func loadData() {
        request?.cancel()
        isLoading = true
        generation = UUID()
        let id = generation
        var cached = false
        request = APIService.shared.fetchStars(onCached: { cached = true }) { [weak self] result in
            guard let self = self, self.generation == id else { return }
            self.request = nil
            switch result {
            case .success(let response):
                // Sorting a large catalog can block scrolling.
                let items = response.stars ?? []
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let sorted = items.filter { $0.star?.starName != nil }.sorted {
                        (Int($0.star?.videosCountAll ?? "0") ?? 0) > (Int($1.star?.videosCountAll ?? "0") ?? 0)
                    }
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self, self.generation == id else { return }
                        self.fromCache = cached
                        self.allStars = sorted
                        self.isLoading = false
                        self.filterStars(filter: self.query)
                    }
                }
            case .failure(let error):
                self.isLoading = false
                self.delegate?.onError(error: error)
            }
        }
    }
}
