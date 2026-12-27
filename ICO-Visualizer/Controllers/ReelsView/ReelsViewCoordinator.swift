import Foundation

final class ReelsViewCoordinator {
    private weak var delegate: ReelsViewControllerDelegate?
    private(set) var videos: [ReelElement] = []
    private var cursor = PageCursor()
    var ended: Bool { cursor.ended }

    init(_ delegate: ReelsViewControllerDelegate) { self.delegate = delegate }

    func reloadAll() {
        cursor.reset()
        videos.removeAll()
        delegate?.reloadCollection()
        loadMore()
    }

    func loadMore(skips: Int = 0) {
        guard let id = cursor.begin() else { return }
        let source = UserPreferences.shared.reelSource
        let filter = ContentFilter.current
        func complete(_ rows: [ReelElement], received: Int) {
            guard source == UserPreferences.shared.reelSource, filter == ContentFilter.current else { return }
            var known = Set(videos.compactMap { $0.videoUrl })
            let fresh = rows.filter { row in
                guard let url = row.videoUrl else { return false }
                return known.insert(url).inserted
            }
            let more = fresh.isEmpty && received > 0 && skips < 2
            guard cursor.finish(id, success: true, end: fresh.isEmpty && !more) else { return }
            if more { loadMore(skips: skips + 1); return }
            let start = videos.count
            videos.append(contentsOf: fresh)
            if videos.isEmpty {
                delegate?.showReelsError("No data found".localized)
            } else {
                delegate?.reloadView(newIndexs: (start..<videos.count).map { IndexPath(item: $0, section: 0) })
            }
        }
        func fail(_ error: Error) {
            guard cursor.finish(id, success: false) else { return }
            delegate?.showReelsError(error.localizedDescription)
        }

        switch source {
        case .redgifs:
            APIService.shared.fetchRedgifs(page: cursor.next) { result in
                switch result {
                case .failure(let error): fail(error)
                case .success(let response):
                    var users = [String: RedgifsUser]()
                    for user in response.users ?? [] {
                        if let name = user.username?.lowercased() { users[name] = user }
                    }
                    let gifs = response.gifs ?? []
                    let rows = gifs.compactMap { gif -> ReelElement? in
                        guard let url = [gif.urls?.sd, gif.urls?.hd].compactMap({ $0 }).first(where: {
                            filter.allowsReel(tags: gif.tags, url: $0)
                        }) else { return nil }
                        let user = users[gif.userName?.lowercased() ?? ""]
                        let profile = user?.profileUrl ?? gif.userName.map { "https://www.redgifs.com/users/\($0)" }
                        return ReelElement(videoUrl: url, username: gif.userName, avatarUrl: user?.profileImageUrl,
                            likes: gif.likes?.int, views: gif.views?.int, tags: gif.tags, verified: gif.verified,
                            externalUrl: profile, duration: gif.duration?.int, width: gif.width?.int, height: gif.height?.int)
                    }
                    complete(rows, received: gifs.count)
                }
            }
        case .xxxtik:
            APIService.shared.fetchTikFeeds(cursor: cursor.next) { result in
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
                        return ReelElement(videoUrl: url, username: post.author?.name, avatarUrl: nil,
                            likes: post.count?.reactions, views: post.reactionInitial, tags: tags,
                            verified: post.author?.emailVerified, externalUrl: profile ?? post.source,
                            duration: nil, width: post.width, height: post.height)
                    }
                    complete(rows, received: posts.count)
                }
            }
        case .tikporn:
            APIService.shared.fetchTikPornFeeds(count: 7) { result in
                switch result {
                case .failure(let error): fail(error)
                case .success(let posts):
                    let rows = posts.compactMap { post -> ReelElement? in
                        let tags = post.tags?.compactMap { $0.name }
                        guard filter.allowsReel(tags: tags, description: post.actionName, url: post.fileurl) else { return nil }
                        var name = post.producerName ?? ""
                        if let star = post.pornstars?.first?.name { name += "\n@\(star)" }
                        let profile = post.producerName.map { "https://tik-tok.porn/@" + $0.replacingOccurrences(of: " ", with: "") }
                        return ReelElement(videoUrl: post.fileurl, username: name, avatarUrl: nil,
                            likes: Int(post.likeCount ?? ""), views: nil, tags: tags, verified: nil,
                            externalUrl: profile, duration: nil, width: nil, height: nil)
                    }
                    complete(rows, received: posts.count)
                }
            }
        }
    }
}
