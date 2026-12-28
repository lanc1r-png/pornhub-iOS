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

// Playback selection/resume policies and protected, bounded local cache.
precondition(PlaybackPolicy.preferredHeight(available: [240, 720, 1080, 0], preference: nil, lowPower: false) == 0)
precondition(PlaybackPolicy.preferredHeight(available: [240, 720, 1080, 0], preference: 1080, lowPower: true) == 1080)
precondition(PlaybackPolicy.preferredHeight(available: [360, 480, 720], preference: nil, lowPower: true) == 480)
precondition(PlaybackPolicy.preferredHeight(available: [240, 480, 1080], preference: 720, lowPower: false) == 480)
precondition(PlaybackPolicy.preferredHeight(available: [], preference: nil, lowPower: false) == nil)
precondition(PlaybackPolicy.resumablePosition(.nan, duration: 200) == nil)
precondition(PlaybackPolicy.resumablePosition(3, duration: 200) == nil)
precondition(PlaybackPolicy.resumablePosition(197, duration: 200) == nil)
precondition(PlaybackPolicy.resumablePosition(60, duration: 200) == 60)
let resumeDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ico-resume-test-" + UUID().uuidString)
let resumeStore = PlaybackResumeStore(directory: resumeDirectory)
let resumeDate = Date()
resumeStore.record(identifier: "fixture-video-key", position: 30, now: resumeDate)
precondition(resumeStore.position(for: "fixture-video-key", now: resumeDate) == 30)
let resumeBytes = try Data(contentsOf: resumeDirectory.appendingPathComponent("positions.json"))
precondition(!String(decoding: resumeBytes, as: UTF8.self).contains("fixture-video-key"))
precondition(resumeStore.position(for: "fixture-video-key", now: resumeDate.addingTimeInterval(8 * 86400)) == nil)
resumeStore.record(identifier: "fixture-video-key", position: nil, now: resumeDate)
precondition(resumeStore.position(for: "fixture-video-key", now: resumeDate) == nil)
for index in 0..<70 {
    resumeStore.record(identifier: "fixture-\(index)", position: 10, now: resumeDate.addingTimeInterval(Double(index)))
}
let capacityDate = resumeDate.addingTimeInterval(70)
precondition(resumeStore.position(for: "fixture-0", now: capacityDate) == nil)
precondition(resumeStore.position(for: "fixture-69", now: capacityDate) == 10)
resumeStore.clear()
precondition(resumeStore.position(for: "fixture-69", now: capacityDate) == nil)

// Comment parser uses non-media fixtures. Repeated pages produce the same keys.
let commentFixture = #"<div class="commentBlock"><a class="usernameLink">Test reader</a><div class="date floatRight">Today</div><div class="commentMessage"><span>Hello &amp; welcome</span></div>"#
let fixtureComments = VideoExtras.parse(commentFixture, limit: 10)
precondition(fixtureComments.count == 1)
precondition(fixtureComments.first?.text == "Hello & welcome")
precondition(Set(fixtureComments + VideoExtras.parse(commentFixture, limit: 10)).count == 1)
print("Playback policy, local resume cache and comment parser passed")

// Reels quality is selected from real provider URLs; only explicit labels are used.
func reelFixture(_ id: String, tags: [String] = ["fixture"], description: String? = nil,
                 standard: String? = "https://example.test/standard.mp4",
                 hd: String? = "https://example.test/hd.mp4",
                 original: String? = "https://example.test/standard.mp4") -> ReelElement {
    ReelElement(source: "fixture", providerID: id, videoUrl: original,
                standardURL: standard, highQualityURL: hd, posterURL: nil,
                username: nil, avatarUrl: nil, likes: nil, views: nil, tags: tags,
                description: description, verified: nil, externalUrl: nil,
                duration: 12, width: 720, height: 1280)
}
let reel = reelFixture("first")
let hd = reel.playbackRequest(preferHD: true)!
precondition(hd.primary.quality == .hd && hd.fallback?.quality == .sd)
let sd = reel.playbackRequest(preferHD: false)!
precondition(sd.primary.quality == .sd && sd.fallback?.quality == .hd)
precondition(reelFixture("original", standard: nil, hd: nil).playbackRequest(preferHD: true)?.primary.quality == .original)
precondition(reelFixture("invalid", standard: "file:///tmp/fixture", hd: nil, original: nil).playbackRequest(preferHD: true) == nil)
precondition(reelFixture("same", hd: "https://example.test/standard.mp4").playbackRequest(preferHD: true)?.fallback == nil)
precondition(ReelPlaybackPolicy.fraction(elapsed: 15, duration: 10) == 1)
precondition(ReelPlaybackPolicy.fraction(elapsed: -2, duration: 10) == 0)
precondition(ReelPlaybackPolicy.fraction(elapsed: .nan, duration: 10) == nil)
precondition(!ReelPlaybackPolicy.canPreload(lowPower: true, thermallyConstrained: false, memoryRestricted: false))
precondition(!ReelPlaybackPolicy.canPreload(lowPower: false, thermallyConstrained: true, memoryRestricted: false))
precondition(!ReelPlaybackPolicy.canPreload(lowPower: false, thermallyConstrained: false, memoryRestricted: true))
precondition(ReelPlaybackPolicy.canPreload(lowPower: false, thermallyConstrained: false, memoryRestricted: false))

let reelDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ico-likes-test-" + UUID().uuidString)
defer { try? FileManager.default.removeItem(at: reelDirectory) }
let likesStore = ReelLikesStore(directory: reelDirectory)
let other = reelFixture("second", tags: ["Gay"])
let filteredByDescription = reelFixture("third", description: "#trans")
try likesStore.setLiked(true, item: reel)
try likesStore.setLiked(true, item: other)
try likesStore.setLiked(true, item: filteredByDescription)
try likesStore.setLiked(true, item: reel)
precondition(likesStore.contains(reel.identifier))
let reopenedLikes = ReelLikesStore(directory: reelDirectory)
let allLikes = try reopenedLikes.items(filter: off)
let filteredLikes = try reopenedLikes.items(filter: both)
precondition(allLikes.count == 3 && filteredLikes == [reel])
try reopenedLikes.setLiked(false, item: reel)
precondition(!reopenedLikes.contains(reel.identifier))
let corruptFile = reelDirectory.appendingPathComponent("liked.json")
let corruptBytes = Data("invalid fixture".utf8)
try corruptBytes.write(to: corruptFile)
do {
    try ReelLikesStore(directory: reelDirectory).setLiked(true, item: reel)
    fatalError("Unreadable liked reels file was overwritten")
} catch {
    let untouched = try Data(contentsOf: corruptFile)
    precondition(untouched == corruptBytes)
}
print("Reels quality, preload policy and local likes passed")

// Stage 10/11: collections, watch later, moments, opt-in history and preferences.
let libraryPreferenceName = "ico.library.fixture." + UUID().uuidString
let libraryDefaults = UserDefaults(suiteName: libraryPreferenceName)!
defer { libraryDefaults.removePersistentDomain(forName: libraryPreferenceName) }
let preferences = PlaybackPreferences(defaults: libraryDefaults)
precondition(!preferences.historyEnabled && preferences.autoplay && preferences.rememberPosition && preferences.pictureInPicture && preferences.reelPreload)
precondition(preferences.seekInterval == 10 && preferences.preferredQuality == nil)
preferences.seekInterval = 30
preferences.preferredQuality = 1080
preferences.autoplay = false
preferences.rememberPosition = false
preferences.reelPreload = false
preferences.pictureInPicture = false
let persistedPreferences = PlaybackPreferences(defaults: libraryDefaults)
precondition(persistedPreferences.seekInterval == 30 && persistedPreferences.preferredQuality == 1080)
precondition(!persistedPreferences.autoplay && !persistedPreferences.rememberPosition && !persistedPreferences.reelPreload && !persistedPreferences.pictureInPicture)
preferences.seekInterval = -1
precondition(preferences.seekInterval == 30)
preferences.preferredQuality = nil
precondition(preferences.preferredQuality == nil)

let libraryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ico-library-test-" + UUID().uuidString)
defer { try? FileManager.default.removeItem(at: libraryDirectory) }
let libraryStore = LibraryStore(directory: libraryDirectory, preferences: preferences)
let firstVideo = try decoder.decode(Video.self, from: Data(#"{"video_id":"fixture-one","title":"Fixture"}"#.utf8))
let secondVideo = try decoder.decode(Video.self, from: Data(#"{"video_id":"fixture-two","title":"Another fixture","categories":[{"category":"Trans"}]}"#.utf8))
try libraryStore.addWatchLater([firstVideo, secondVideo, firstVideo])
let folderID = try libraryStore.createCollection(name: "  Fixture Collection  ", videos: [firstVideo])
try libraryStore.add([firstVideo, secondVideo], to: folderID)
try libraryStore.addMoment(video: firstVideo, seconds: 45)
try libraryStore.addMoment(video: firstVideo, seconds: 45.4)
do {
    try libraryStore.createCollection(name: "fixture collection")
    fatalError("Duplicate collection name accepted")
} catch LibraryStore.StoreError.duplicateName {}
try libraryStore.renameCollection(folderID, name: "Renamed")
let reopenedLibrary = LibraryStore(directory: libraryDirectory, preferences: preferences)
let libraryState = try reopenedLibrary.snapshot()
precondition(libraryState.watchLater.count == 2 && libraryState.collections.count == 1)
precondition(libraryState.collections.first?.name == "Renamed" && libraryState.collections.first?.videos.count == 2)
precondition(libraryState.moments.count == 1 && libraryState.moments.first?.seconds == 45)
precondition(libraryState.watchLater.filter { !both.hides($0) }.count == 1)
try reopenedLibrary.remove(["fixture-one"], from: folderID)
try reopenedLibrary.deleteCollection(folderID)
let afterFolderDelete = try reopenedLibrary.snapshot()
precondition(afterFolderDelete.collections.isEmpty && afterFolderDelete.watchLater.count == 2 && afterFolderDelete.moments.count == 1)
try reopenedLibrary.removeWatchLater(["fixture-one"])
let afterWatchDelete = try reopenedLibrary.snapshot()
precondition(afterWatchDelete.watchLater.count == 1 && afterWatchDelete.moments.count == 1)
try reopenedLibrary.removeMoments(Set(afterWatchDelete.moments.map { $0.id }))
let afterMomentDelete = try reopenedLibrary.snapshot()
precondition(afterMomentDelete.moments.isEmpty && afterMomentDelete.watchLater.count == 1)

let historyDate = Date()
reopenedLibrary.recordHistory(video: firstVideo, position: 15, completed: false, now: historyDate)
let disabledHistory = try reopenedLibrary.historySnapshot(now: historyDate)
precondition(disabledHistory.isEmpty)
preferences.historyEnabled = true
reopenedLibrary.recordHistory(video: firstVideo, position: 1, completed: false, now: historyDate)
let briefHistory = try reopenedLibrary.historySnapshot(now: historyDate)
precondition(briefHistory.isEmpty)
reopenedLibrary.recordHistory(video: firstVideo, position: 18, completed: false, now: historyDate)
reopenedLibrary.recordHistory(video: secondVideo, position: 23, completed: false, now: historyDate)
let recorded = try reopenedLibrary.historySnapshot(now: historyDate)
precondition(recorded.count == 2 && recorded.first?.position == 23)
precondition(recorded.filter { !both.hides($0.video) }.count == 1)
reopenedLibrary.recordHistory(video: firstVideo, position: 90, completed: true, now: historyDate)
let completedHistory = try reopenedLibrary.historySnapshot(now: historyDate)
precondition(completedHistory.first?.completed == true && completedHistory.first?.position == nil)
preferences.historyEnabled = false
reopenedLibrary.recordHistory(video: secondVideo, position: 40, completed: false, now: historyDate)
let stoppedHistory = try reopenedLibrary.historySnapshot(now: historyDate)
precondition(stoppedHistory.last?.position == 23)
try reopenedLibrary.removeHistory(["fixture-one"])
let afterHistoryRemoval = try reopenedLibrary.historySnapshot(now: historyDate)
precondition(afterHistoryRemoval.count == 1)
let expiredHistory = try reopenedLibrary.historySnapshot(now: historyDate.addingTimeInterval(31 * 86400))
precondition(expiredHistory.isEmpty)
try reopenedLibrary.clearHistory()
let afterHistoryClear = try reopenedLibrary.snapshot()
precondition(afterHistoryClear.watchLater.count == 1)

// Corrupt saved data must never be treated as an empty collection and overwritten.
let savedFile = libraryDirectory.appendingPathComponent("saved.json")
let brokenLibraryBytes = Data("invalid saved fixture".utf8)
try brokenLibraryBytes.write(to: savedFile)
do {
    try LibraryStore(directory: libraryDirectory, preferences: preferences).addWatchLater([firstVideo])
    fatalError("Unreadable library data was overwritten")
} catch {
    let untouched = try Data(contentsOf: savedFile)
    precondition(untouched == brokenLibraryBytes)
}
print("Library persistence, independent deletion, history privacy and playback preferences passed")


// Stage 12: canceled/old requests cannot repopulate the catalog cache.
let oldGeneration = cache.generation
precondition(cache.clear())
cache.write(payload, for: .home, ifGeneration: oldGeneration)
precondition(cache.read(.home) == nil)
cache.write(payload, for: .home, ifGeneration: cache.generation)
precondition(cache.read(.home) == payload)
precondition(cache.clear())

precondition(PlaybackPolicy.seekTarget(base: 5, delta: -10, duration: 100) == 0)
precondition(PlaybackPolicy.seekTarget(base: 98, delta: 10, duration: 100) == 100)
precondition(PlaybackPolicy.seekTarget(base: 30, delta: 10, duration: nil) == 40)
let firstSeek = PlaybackPolicy.seekTarget(base: 10, delta: 10, duration: 60)!
precondition(PlaybackPolicy.seekTarget(base: firstSeek, delta: 10, duration: 60) == 30)
precondition(PlaybackPolicy.seekTarget(base: .nan, delta: 10, duration: 100) == nil)
precondition(PlaybackPolicy.seekTarget(base: Double.greatestFiniteMagnitude, delta: Double.greatestFiniteMagnitude, duration: nil) == nil)

try FileManager.default.createDirectory(at: resumeDirectory, withIntermediateDirectories: true)
let badResumeFile = resumeDirectory.appendingPathComponent("positions.json")
let badResumeBytes = Data("invalid resume fixture".utf8)
try badResumeBytes.write(to: badResumeFile)
resumeStore.record(identifier: "fixture-video-key", position: 30, now: resumeDate)
precondition(resumeStore.position(for: "fixture-video-key", now: resumeDate) == nil)
let preservedResumeBytes = try Data(contentsOf: badResumeFile)
precondition(preservedResumeBytes == badResumeBytes)
resumeStore.clear()
precondition(resumeStore.position(for: "fixture-video-key", now: resumeDate) == nil)
print("Stage 12 cache invalidation, seek bounds and unreadable resume preservation passed")
