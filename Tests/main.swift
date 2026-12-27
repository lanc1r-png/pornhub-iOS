import Foundation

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
