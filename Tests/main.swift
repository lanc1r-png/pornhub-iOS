import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

let both = ContentFilter(hideGay: true, hideTrans: true)
let off = ContentFilter(hideGay: false, hideTrans: false)
let gay = ContentFilter(hideGay: true, hideTrans: false)
let trans = ContentFilter(hideGay: false, hideTrans: true)
let name = "test." + UUID().uuidString
let defaults = UserDefaults(suiteName: name)!
defer { defaults.removePersistentDomain(forName: name) }
precondition(ContentFilter.read(defaults) == both)
for filter in [off, gay, trans, both] {
    filter.save(to: defaults)
    precondition(ContentFilter.read(defaults) == filter)
}
precondition(!both.hides("transport • translation • трансляция • Gayle"))
precondition(gay.hides("Gay-Men") && !trans.hides("Gay-Men"))
precondition(trans.hides("#TransGender") && !gay.hides("#TransGender"))
precondition(both.hides("геи") && both.hides("Трансы"))
let url = "https://example.com/1"
precondition(!both.allowsReel(tags: ["Gay"], url: url))
precondition(!both.allowsReel(tags: nil, description: "#trans", url: url))
precondition(off.allowsReel(tags: ["gay", "trans"], url: url))
precondition(!off.allowsReel(tags: nil, url: nil))
precondition(!off.allowsReel(tags: nil, url: "invalid"))
let data = Data(#"[{"video_id":"a","segment":"gay","rating":93.4},{"video_id":"b","categories":[{"category":"Trans"}],"rating":"87"},{"video_id":"c","tags":[{"tag_name":"GAY"}]},{"video_id":"d","segment":"other"},{"video_id":"e","title":"Trans video"}]"#.utf8)
let decoder = JSONDecoder()
let original = try decoder.decode([Video].self, from: data)
let encoded = try JSONEncoder().encode(original)
let videos = try decoder.decode([Video].self, from: encoded)
precondition(videos.filter { !both.hides($0) }.compactMap { $0.videoID } == ["d"])
precondition(videos.filter { !off.hides($0) }.count == 5)
precondition(videos[0].rating?.ratingString == "93.4")
precondition(videos[1].rating?.ratingString == "87")
var pages = PageCursor()
let first = pages.begin()!
precondition(pages.begin() == nil)
precondition(pages.finish(first, success: true))
precondition(pages.next == 2)
let second = pages.begin()!
precondition(pages.finish(second, success: false))
precondition(pages.next == 2)
let stale = pages.begin()!
pages.reset()
let current = pages.begin()!
precondition(!pages.finish(stale, success: true))
precondition(pages.next == 1)
precondition(pages.finish(current, success: true, end: true))
precondition(pages.begin() == nil)
print("Filters, rating round trip and pagination passed")

// Foundation-only regression tests; no real backend or user data.
let request = NetworkClient.makeRequest("https://example.test/items", query: ["q": "a+b & c"])!
precondition(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "a+b & c")
precondition(request.url!.absoluteString.contains("%2B"))
precondition(NetworkClient.makeRequest("file:///tmp/no") == nil)
let now = Date()
precondition(NetworkClient.retryDate("7", now: now).timeIntervalSince(now) == 7)
precondition(NetworkClient.retryDate(nil, now: now).timeIntervalSince(now) == 15)
precondition(NetworkFailure.allowsCachedResponse(URLError(.notConnectedToInternet)))
precondition(NetworkFailure.allowsCachedResponse(NetworkFailure.status(503)))
precondition(!NetworkFailure.allowsCachedResponse(NetworkFailure.status(401)))
precondition(!NetworkFailure.allowsCachedResponse(NetworkFailure.status(403)))
precondition(!NetworkFailure.allowsCachedResponse(NetworkFailure.rateLimited(until: now)))
let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ico-test-" + UUID().uuidString)
let cache = CatalogCache(directory: directory)
defer { cache.clear() }
let payload = Data("catalog".utf8)
cache.write(payload, for: .home)
precondition(cache.read(.home) == payload)
precondition(cache.read(.stars) == nil)
precondition(cache.read(.home, now: Date().addingTimeInterval(25 * 60 * 60)) == nil)
cache.write(payload, for: .categories)
cache.clear()
precondition(cache.read(.categories) == nil)

final class StubProtocol: URLProtocol {
    static let lock = NSLock()
    static var counts: [String: Int] = [:]
    static func count(_ path: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[path] ?? 0
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        Self.lock.lock()
        Self.counts[path, default: 0] += 1
        let attempt = Self.counts[path]!
        Self.lock.unlock()
        let status: Int
        if path == "/limited" { status = 429 }
        else if path == "/retry" && attempt == 1 { status = 503 }
        else if path == "/post" { status = 503 }
        else { status = 200 }
        let headers = status == 429 ? ["Retry-After": "30"] : [:]
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: Data("ok".utf8))
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

let config = URLSessionConfiguration.ephemeral
config.protocolClasses = [StubProtocol.self]
let client = NetworkClient(configuration: config)
let duplicate = NetworkClient.makeRequest("https://one.test/duplicate")!
let duplicates = DispatchGroup()
for _ in 0..<2 {
    duplicates.enter()
    client.request(duplicate) { result in
        precondition((try? result.get()) == Data("ok".utf8))
        duplicates.leave()
    }
}
precondition(duplicates.wait(timeout: .now() + 5) == .success)
precondition(StubProtocol.count("/duplicate") == 1)

let sharedRequest = NetworkClient.makeRequest("https://one.test/shared")!
let group = DispatchGroup()
group.enter()
let cancelled = client.request(sharedRequest) { _ in fatalError("Cancelled consumer received delivery") }
client.request(sharedRequest) { result in
    precondition((try? result.get()) == Data("ok".utf8))
    group.leave()
}
cancelled.cancel()
precondition(group.wait(timeout: .now() + 5) == .success)
precondition(StubProtocol.count("/shared") == 1)

func checkRequest(_ address: String, method: String = "GET", expectSuccess: Bool) {
    let signal = DispatchSemaphore(value: 0)
    client.request(NetworkClient.makeRequest(address, method: method)!) { result in
        if expectSuccess { precondition((try? result.get()) != nil) }
        else { if case .success = result { fatalError("Unexpected success") } }
        signal.signal()
    }
    precondition(signal.wait(timeout: .now() + 6) == .success)
}
checkRequest("https://one.test/retry", expectSuccess: true)
precondition(StubProtocol.count("/retry") == 2)
checkRequest("https://one.test/post", method: "POST", expectSuccess: false)
precondition(StubProtocol.count("/post") == 1)
checkRequest("https://one.test/limited", expectSuccess: false)
checkRequest("https://one.test/blocked", expectSuccess: false)
precondition(StubProtocol.count("/blocked") == 0)
checkRequest("https://two.test/other", expectSuccess: true)
precondition(StubProtocol.count("/other") == 1)
print("Network cancellation, coalescing, retries, rate limits and cache passed")
