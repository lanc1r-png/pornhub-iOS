import Foundation

final class CategoriesViewCoordinator {
    var categories: [Category] = []
    private var allCategories: [Category] = []
    private weak var delegate: CategoriesViewDelegate?
    private var request: RequestHandle?
    private(set) var fromCache = false
    var filter = ""

    init(_ delegate: CategoriesViewDelegate) { self.delegate = delegate }
    deinit { request?.cancel() }

    func loadData() {
        request?.cancel()
        var cached = false
        request = APIService.shared.fetchCategories(onCached: { cached = true }) { [weak self] result in
            guard let self = self else { return }
            self.request = nil
            switch result {
            case .success(let response):
                self.fromCache = cached
                let contentFilter = ContentFilter.current
                self.allCategories = response.categories.filter { !contentFilter.hides($0.category) }
                self.filterCategories(filter: self.filter)
            case .failure(let error):
                self.delegate?.onError(message: error)
            }
        }
    }

    func filterCategories(filter: String) {
        self.filter = filter
        let contentFilter = ContentFilter.current
        categories = allCategories.filter { item in
            guard let category = item.category, !contentFilter.hides(category) else { return false }
            return filter.isEmpty || category.replacingOccurrences(of: "-", with: " ").localizedCaseInsensitiveContains(filter)
        }
        delegate?.reloadView()
    }
}
