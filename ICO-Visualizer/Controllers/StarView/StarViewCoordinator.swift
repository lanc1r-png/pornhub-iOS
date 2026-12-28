import Foundation

final class StarViewCoordinator {
    private weak var delegate: StarViewControllerDelegate?
    private(set) var star: Star
    private(set) var images: [String] = []
    private var videoRequest: RequestHandle?
    private var photoRequest: RequestHandle?
    deinit { videoRequest?.cancel(); photoRequest?.cancel() }
    private var videoCursor = PageCursor()
    private var photoCursor = PageCursor()
    var imagesEnded: Bool { photoCursor.ended }

    init(_ delegate: StarViewControllerDelegate) {
        self.delegate = delegate
        star = delegate.getStar()
        let filter = ContentFilter.current
        star.starVideos = star.starVideos?.filter { !filter.hides($0) }
    }

    func resetVideos(load: Bool) {
        videoRequest?.cancel()
        videoRequest = nil
        videoCursor.reset()
        star.starVideos = []
        delegate?.videosCompleted = false
        if load { loadVideos() }
    }

    func resetImages(load: Bool) {
        photoRequest?.cancel()
        photoRequest = nil
        photoCursor.reset()
        images.removeAll()
        if load { loadImages() }
    }

    func loadVideos(skips: Int = 0) {
        guard let name = star.starName else { delegate?.reloadView("No data found".localized); return }
        guard let id = videoCursor.begin() else { return }
        videoRequest = APIService.shared.getStarVideos(starName: name, page: videoCursor.next) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let videos):
                let filter = ContentFilter.current
                let visible = videos.filter { !filter.hides($0) }
                let more = !videos.isEmpty && visible.isEmpty && skips < 3
                guard self.videoCursor.finish(id, success: true, end: visible.isEmpty && !more) else { return }
                self.videoRequest = nil
                if more { self.loadVideos(skips: skips + 1); return }
                var existing = self.star.starVideos ?? []
                var seen = Set(existing.compactMap { $0.videoID })
                existing.append(contentsOf: visible.filter { item in
                    guard let key = item.videoID else { return true }
                    return seen.insert(key).inserted
                })
                self.star.starVideos = existing
                self.delegate?.videosCompleted = self.videoCursor.ended
                self.delegate?.reloadView(existing.isEmpty ? "No data found".localized : nil)
            case .failure(let error):
                guard self.videoCursor.finish(id, success: false) else { return }
                self.videoRequest = nil
                self.delegate?.reloadView(error.localizedDescription)
            }
        }
    }

    func loadImages(skips: Int = 0) {
        guard let name = star.starName else { delegate?.reloadImages("No data found".localized); return }
        guard let id = photoCursor.begin() else { return }
        photoRequest = APIService.shared.getStarImages(offSet: photoCursor.next, starName: name) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let items):
                let filter = ContentFilter.current
                var known = Set(self.images)
                let urls = items.filter { !filter.hides($0.desc) }
                    .compactMap { $0.tURL460 ?? $0.tURL }
                    .filter { ReelPlaybackPolicy.validURL($0) != nil && known.insert($0).inserted }
                let more = !items.isEmpty && urls.isEmpty && skips < 2
                guard self.photoCursor.finish(id, success: true, end: urls.isEmpty && !more) else { return }
                self.photoRequest = nil
                if more { self.loadImages(skips: skips + 1); return }
                self.images.append(contentsOf: urls)
                self.delegate?.reloadImages(self.images.isEmpty ? "No data found".localized : nil)
            case .failure(let error):
                guard self.photoCursor.finish(id, success: false) else { return }
                self.photoRequest = nil
                self.delegate?.reloadImages(error.localizedDescription)
            }
        }
    }
}
