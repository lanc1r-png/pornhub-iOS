import Foundation

final class StarsViewCoordinator {
    private(set) var stars: [StarElement] = []
    private var allStars: [StarElement] = []
    private weak var delegate: StarsViewControllerDelegate?
    private var request: RequestHandle?
    private var generation = UUID()
    private var query = ""
    private(set) var fromCache = false

    init(_ delegate: StarsViewControllerDelegate) { self.delegate = delegate }
    deinit { request?.cancel() }

    func filterStars(filter: String) {
        query = filter
        stars = allStars.filter {
            filter.isEmpty || $0.star?.starName?.localizedCaseInsensitiveContains(filter) == true
        }
        delegate?.reloadView()
    }

    func loadData() {
        request?.cancel()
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
                        self.filterStars(filter: self.query)
                    }
                }
            case .failure(let error):
                self.delegate?.onError(error: error)
            }
        }
    }
}
