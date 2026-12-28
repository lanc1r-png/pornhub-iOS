import UIKit

final class ReelsViewCoordinator {
    private weak var delegate: ReelsViewControllerDelegate?
    private(set) var videos: [ReelElement] = []
    private var cursor = PageCursor()
    private var request: RequestHandle?
    private var pendingID: UUID?
    private var loadDeadline: DispatchWorkItem?
    deinit { request?.cancel(); loadDeadline?.cancel() }
    var ended: Bool { cursor.ended }
    var isLoading: Bool { pendingID != nil }

    init(_ delegate: ReelsViewControllerDelegate) { self.delegate = delegate }

    func cancelLoad() {
        loadDeadline?.cancel()
        loadDeadline = nil
        request?.cancel()
        request = nil
        if let id = pendingID { _ = cursor.finish(id, success: false) }
        pendingID = nil
    }

    func reset() {
        cancelLoad()
        cursor.reset()
        videos.removeAll()
        delegate?.reloadCollection()
    }

    func reloadAll() {
        reset()
        loadMore()
    }

    func loadMore(skips: Int = 0) {
        guard let id = cursor.begin() else { return }
        pendingID = id
        // A single visible loading state has a bounded lifetime even when a
        // provider stalls, retries, or never delivers its completion.
        let deadline = DispatchWorkItem { [weak self] in
            guard let self = self, self.pendingID == id else { return }
            self.cancelLoad()
            self.delegate?.showReelsError("Reels source timed out".localized)
        }
        loadDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: deadline)
        let source = UserPreferences.shared.reelSource
        let filter = ContentFilter.current
        let complete: ([ReelElement], Int) -> Void = { [weak self] rows, received in
            guard let self = self, self.pendingID == id else { return }
            guard source == UserPreferences.shared.reelSource, filter == ContentFilter.current else {
                self.cancelLoad()
                return
            }
            var known = Set(self.videos.map { $0.identifier })
            let fresh = rows.filter { $0.isAllowed(by: filter) && known.insert($0.identifier).inserted }
            let more = fresh.isEmpty && received > 0 && skips < 2
            guard self.cursor.finish(id, success: true, end: fresh.isEmpty && !more) else { return }
            self.loadDeadline?.cancel()
            self.loadDeadline = nil
            self.pendingID = nil
            self.request = nil
            if more { self.loadMore(skips: skips + 1); return }
            let start = self.videos.count
            self.videos.append(contentsOf: fresh)
            self.delegate?.reloadView(newIndexs: (start..<self.videos.count).map { IndexPath(item: $0, section: 0) })
        }
        let fail: (Error) -> Void = { [weak self] error in
            guard let self = self, self.pendingID == id, self.cursor.finish(id, success: false) else { return }
            self.loadDeadline?.cancel()
            self.loadDeadline = nil
            self.pendingID = nil
            self.request = nil
            if case .some(.status(404)) = error as? NetworkFailure {
                self.delegate?.showReelsError("Reels source unavailable (HTTP 404)".localized)
            } else {
                self.delegate?.showReelsError(error.localizedDescription)
            }
        }

        switch source {
        case .redgifs:
            request = APIService.shared.fetchRedgifs(page: cursor.next) { result in
                switch result {
                case .failure(let error): fail(error)
                case .success(let response):
                    var users = [String: RedgifsUser]()
                    for user in response.users ?? [] {
                        if let name = user.username?.lowercased() { users[name] = user }
                    }
                    let gifs = response.gifs ?? []
                    let rows = gifs.compactMap { gif -> ReelElement? in
                        let sd = ReelPlaybackPolicy.validURL(gif.urls?.sd)?.absoluteString
                        let hd = ReelPlaybackPolicy.validURL(gif.urls?.hd)?.absoluteString
                        guard let url = sd ?? hd, filter.allowsReel(tags: gif.tags, url: url) else { return nil }
                        let user = users[gif.userName?.lowercased() ?? ""]
                        let profile = user?.profileUrl ?? gif.userName.map { "https://www.redgifs.com/users/\($0)" }
                        return ReelElement(source: source.rawValue, providerID: gif.id, videoUrl: url,
                            standardURL: sd, highQualityURL: hd, posterURL: gif.urls?.poster ?? gif.urls?.thumbnail,
                            username: gif.userName, avatarUrl: user?.profileImageUrl, likes: gif.likes?.int,
                            views: gif.views?.int, tags: gif.tags, description: nil, verified: gif.verified,
                            externalUrl: profile, duration: gif.duration?.int, width: gif.width?.int, height: gif.height?.int)
                    }
                    complete(rows, gifs.count)
                }
            }
        case .xxxtik:
            request = APIService.shared.fetchTikFeeds(cursor: cursor.next) { result in
                switch result {
                case .failure(let error): fail(error)
                case .success(let response):
                    guard let posts = response.data?.posts else { fail(APIServiceError.noDataFound); return }
                    let rows = posts.compactMap { post -> ReelElement? in
                        let tags = post.tags?.compactMap { $0.name }
                        guard let url = [post.redGifsVideoURL, post.vimeoURI].compactMap({ $0 }).first(where: {
                            filter.allowsReel(tags: tags, description: post.postDescription, url: $0)
                        }) else { return nil }
                        let profile = post.author?.name.map { "https://xxxtik.com/@" + $0.replacingOccurrences(of: " ", with: "") }
                        return ReelElement(source: source.rawValue, providerID: post.uuid ?? post.id.map { String($0) },
                            videoUrl: url, standardURL: nil, highQualityURL: nil,
                            posterURL: post.redGifsThumbnailURL ?? post.vimeoThumbnailURL,
                            username: post.author?.name, avatarUrl: nil, likes: post.count?.reactions,
                            views: post.reactionInitial, tags: tags, description: post.postDescription,
                            verified: post.author?.emailVerified, externalUrl: profile ?? post.source,
                            duration: nil, width: post.width, height: post.height)
                    }
                    complete(rows, posts.count)
                }
            }
        case .tikporn:
            request = APIService.shared.fetchTikPornFeeds(count: 7) { result in
                switch result {
                case .failure(let error): fail(error)
                case .success(let posts):
                    let rows = posts.compactMap { post -> ReelElement? in
                        let tags = post.tags?.compactMap { $0.name }
                        guard filter.allowsReel(tags: tags, description: post.actionName, url: post.fileurl) else { return nil }
                        var name = post.producerName ?? ""
                        if let star = post.pornstars?.first?.name { name += "\n@\(star)" }
                        let profile = post.producerName.map { "https://tik-tok.porn/@" + $0.replacingOccurrences(of: " ", with: "") }
                        return ReelElement(source: source.rawValue, providerID: post.videoID.map { String($0) },
                            videoUrl: post.fileurl, standardURL: nil, highQualityURL: nil, posterURL: nil,
                            username: name, avatarUrl: nil, likes: Int(post.likeCount ?? ""), views: nil,
                            tags: tags, description: post.actionName, verified: nil, externalUrl: profile,
                            duration: nil, width: nil, height: nil)
                    }
                    complete(rows, posts.count)
                }
            }
        }
    }
}
