import Foundation

/// API-specific endpoint mapping. Networking, retries, cancellation and decoding have a single path.
final class APIService {
    enum ReelSource: String {
        case redgifs, xxxtik, tikporn
    }

    static let shared = APIService()
    private let client = NetworkClient.shared
    private let cache = CatalogCache.shared
    private let baseUrl = "https://www.pornhub.com/webmasters"
    private let feedsUrl = "https://api.redgifs.com/v2/home/feeds"
    private let tikUrl = "https://api.xxxtik.com/post/feed/by-key"
    private let tikPornUrl = "https://tik.porn/api/video/getrecommendation"
    private let searchImagesUrl = "https://www.pornpics.com/search/srch.php"
    private let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    // Read/written on the main queue, like all public API callbacks.
    private var redgifsToken: String?

    private struct TemporaryToken: Decodable { let token: String }

    @discardableResult
    private func load<T: Decodable>(_ url: String, query: [String: String] = [:],
        method: String = "GET", headers: [String: String] = [:], cacheKey: CatalogCache.Key? = nil,
        onCached: (() -> Void)? = nil, completion: ((Result<T, Error>) -> Void)?) -> RequestHandle {
        let handle = RequestHandle()
        guard let request = NetworkClient.makeRequest(url, query: query, method: method, headers: headers) else {
            DispatchQueue.main.async {
                if !handle.isCancelled { completion?(.failure(NetworkFailure.invalidURL)) }
            }
            return handle
        }

        let cacheGeneration = cacheKey == nil ? nil : cache.generation
        let child = client.request(request) { [cache = self.cache] result in
            guard !handle.isCancelled else { return }
            // The common client delivers on a worker queue, including cached disk I/O.
            var cached = false
            let decoded: Result<T, Error>
            switch result {
            case .success(let data):
                do {
                    if let response = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                        throw APIServiceError.error(response)
                    }
                    let value = try JSONDecoder().decode(T.self, from: data)
                    if let cacheKey = cacheKey, !handle.isCancelled { cache.write(data, for: cacheKey, ifGeneration: cacheGeneration) }
                    decoded = .success(value)
                } catch {
                    decoded = .failure(error)
                }
            case .failure(let error):
                if NetworkFailure.allowsCachedResponse(error), let cacheKey = cacheKey,
                   let data = cache.read(cacheKey), let value = try? JSONDecoder().decode(T.self, from: data) {
                    cached = true
                    decoded = .success(value)
                } else {
                    decoded = .failure(error)
                }
            }
            DispatchQueue.main.async {
                guard !handle.isCancelled else { return }
                if cached { onCached?() }
                completion?(decoded)
            }
        }
        handle.include(child)
        return handle
    }

    @discardableResult
    func sendSearchRequest(searchText: String? = nil, page: Int = 1,
                           completionHandler: ((Result<VideosResponseModel, Error>) -> Void)?) -> RequestHandle {
        sendSearchRequest(searchText: searchText, category: nil, page: page, completionHandler: completionHandler)
    }

    @discardableResult
    func sendSearchRequest(searchText: String? = nil, category: String? = nil, page: Int = 1,
        ordering: String = "mostviewed", period: String? = nil, onCached: (() -> Void)? = nil,
        completionHandler: ((Result<VideosResponseModel, Error>) -> Void)?) -> RequestHandle {
        var parameters = ["page": String(page), "ordering": ordering, "thumbsize": "large"]
        if let period = period, ordering == "mostviewed" || ordering == "rating" { parameters["period"] = period }
        if let searchText = searchText { parameters["search"] = searchText }
        if let category = category { parameters["category"] = category }
        let cacheKey: CatalogCache.Key? = searchText == nil && category == nil && page == 1 &&
            ordering == "mostviewed" && period == nil ? .home : nil
        return load("\(baseUrl)/search", query: parameters, cacheKey: cacheKey,
                    onCached: onCached, completion: completionHandler)
    }

    @discardableResult
    func fetchPokemons(completionHandler: ((Result<PokemonList, Error>) -> Void)?) -> RequestHandle {
        load("https://pokeapi.co/api/v2/pokemon", query: ["offset": "1", "limit": "30"], completion: completionHandler)
    }

    @discardableResult
    func fetchCategories(onCached: (() -> Void)? = nil,
                         completionHandler: ((Result<CategoriesModel, Error>) -> Void)?) -> RequestHandle {
        load("\(baseUrl)/categories", cacheKey: .categories, onCached: onCached, completion: completionHandler)
    }

    @discardableResult
    func fetchStars(onCached: (() -> Void)? = nil,
                    completionHandler: ((Result<StarsModel, Error>) -> Void)?) -> RequestHandle {
        load("\(baseUrl)/stars_detailed", cacheKey: .stars, onCached: onCached, completion: completionHandler)
    }

    @discardableResult
    func getStarVideos(starName: String, page: Int = 1,
                       completionHandler: ((Result<[Video], Error>) -> Void)?) -> RequestHandle {
        sendSearchRequest(searchText: starName, category: nil, page: page) { result in
            completionHandler?(result.map { $0.videos.filter { video in
                video.pornstars?.contains(where: { $0.pornstarName == starName }) == true
            } })
        }
    }

    @discardableResult
    func getVideoById(id: String, completionHandler: ((Result<Video, Error>) -> Void)?) -> RequestHandle {
        load("\(baseUrl)/video_by_id", query: ["id": id]) { (result: Result<VideoResult, Error>) in
            completionHandler?(result.map { $0.video })
        }
    }

    @discardableResult
    func getStarImages(offSet: Int = 1, starName: String,
                       completionHandler: ((Result<ImagesResponse, Error>) -> Void)?) -> RequestHandle {
        load(searchImagesUrl, query: ["q": starName.lowercased().replacingOccurrences(of: " ", with: "+"), "limit": "20", "offset": String(20 * offSet)],
             completion: completionHandler)
    }

    @discardableResult
    func fetchFeeds(completionHandler: ((Result<FeedsResponse, Error>) -> Void)?) -> RequestHandle {
        load(feedsUrl, completion: completionHandler)
    }

    @discardableResult
    func fetchTikFeeds(cursor: Int = 0, completionHandler: ((Result<TikResponse, Error>) -> Void)?) -> RequestHandle {
        load(tikUrl, query: ["cursor": String(cursor)], completion: completionHandler)
    }

    @discardableResult
    private func redgifsAuth(completion: @escaping (Result<String, Error>) -> Void) -> RequestHandle {
        if let token = redgifsToken {
            let handle = RequestHandle()
            DispatchQueue.main.async { if !handle.isCancelled { completion(.success(token)) } }
            return handle
        }
        return load("https://api.redgifs.com/v2/auth/temporary", headers: ["User-Agent": browserUA]) {
            [weak self] (result: Result<TemporaryToken, Error>) in
            if case .success(let value) = result { self?.redgifsToken = value.token }
            completion(result.map { $0.token })
        }
    }

    @discardableResult
    func fetchRedgifs(page: Int, completionHandler: ((Result<RedgifsSearchResponse, Error>) -> Void)?) -> RequestHandle {
        let handle = RequestHandle()
        func fetch(reauthed: Bool) {
            guard !handle.isCancelled else { return }
            handle.include(redgifsAuth { [weak self] auth in
                guard let self = self, !handle.isCancelled else { return }
                switch auth {
                case .failure(let error): completionHandler?(.failure(error))
                case .success(let token):
                    let params = ["search_text": "", "order": "trending", "count": "30", "page": String(page)]
                    let headers = ["Authorization": "Bearer \(token)", "User-Agent": self.browserUA]
                    handle.include(self.load("https://api.redgifs.com/v2/gifs/search", query: params, headers: headers) {
                        (result: Result<RedgifsSearchResponse, Error>) in
                        guard !handle.isCancelled else { return }
                        if case .failure(let error) = result, case .some(.status(401)) = error as? NetworkFailure, !reauthed {
                            if self.redgifsToken == token { self.redgifsToken = nil }
                            fetch(reauthed: true)
                        } else { completionHandler?(result) }
                    })
                }
            })
        }
        fetch(reauthed: false)
        return handle
    }

    @discardableResult
    func fetchTikPornFeeds(count: Int = 3,
                           completionHandler: ((Result<[TikPornPost], Error>) -> Void)?) -> RequestHandle {
        let handle = RequestHandle()
        let count = max(0, min(count, 7))
        guard count > 0 else {
            DispatchQueue.main.async { if !handle.isCancelled { completionHandler?(.success([])) } }
            return handle
        }
        var pending = count
        var batches: [Int: [TikPornPost]] = [:]
        var lastError: Error = NetworkFailure.emptyResponse
        for index in 0..<count {
            handle.include(load(tikPornUrl, method: "POST") { (result: Result<TikPornResponse, Error>) in
                guard !handle.isCancelled else { return }
                // API completions are always on the main queue.
                switch result {
                case .success(let response):
                    if let data = response.data { batches[index] = data }
                case .failure(let error): lastError = error
                }
                pending -= 1
                if pending == 0 {
                    if batches.isEmpty { completionHandler?(.failure(lastError)) }
                    else { completionHandler?(.success(batches.keys.sorted().flatMap { batches[$0] ?? [] })) }
                }
            })
        }
        return handle
    }
}
