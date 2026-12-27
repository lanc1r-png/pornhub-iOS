import Foundation

final class HomeViewCoordinator {
    private var cursor = PageCursor()
    private weak var delegate: HomeViewDelegate?
    private(set) var searchText: String?
    private(set) var category: String?
    private var ordering = "mostviewed"
    private var period: String?
    private(set) var videos: [Video] = []
    var ended: Bool { cursor.ended }

    init(_ delegate: HomeViewDelegate) { self.delegate = delegate }

    func reload(clear: Bool = false) {
        cursor.reset()
        if clear { videos.removeAll() }
        loadData(replacing: true)
    }

    func loadData(replacing: Bool = false, skips: Int = 0) {
        guard let id = cursor.begin() else { return }
        let filter = ContentFilter.current
        if filter.hides(searchText) || filter.hides(category) {
            _ = cursor.finish(id, success: true, end: true)
            videos.removeAll()
            delegate?.showError(message: "No data found".localized)
            return
        }
        APIService.shared.sendSearchRequest(searchText: searchText, category: category,
            page: cursor.next, ordering: ordering, period: period) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let response):
                let rows = response.videos.filter { !filter.hides($0) }
                let more = !response.videos.isEmpty && rows.isEmpty && skips < 3
                guard self.cursor.finish(id, success: true, end: rows.isEmpty && !more) else { return }
                if more { self.loadData(replacing: replacing, skips: skips + 1); return }
                if replacing { self.videos.removeAll() }
                var known = Set(self.videos.compactMap { $0.videoID })
                self.videos.append(contentsOf: rows.filter { item in
                    guard let key = item.videoID else { return true }
                    return known.insert(key).inserted
                })
                if self.videos.isEmpty { self.delegate?.showError(message: "No data found".localized) }
                else { self.delegate?.reloadView() }
            case .failure(let error):
                guard self.cursor.finish(id, success: false) else { return }
                self.delegate?.showError(message: error.localizedDescription)
            }
        }
    }

    func applySort(ordering: String, period: String?) {
        self.ordering = ordering
        self.period = period
        reload(clear: true)
    }

    func search(searchText: String?) {
        self.searchText = searchText
        category = nil
        reload(clear: true)
    }

    func searchForCategory(category: String) {
        self.category = category
        searchText = nil
        reload(clear: true)
    }
}
