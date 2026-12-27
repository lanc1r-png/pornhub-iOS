import Foundation

// MARK: - Extra data (comments)

struct VideoComment {
    let user: String
    let avatarURL: URL?
    let date: String
    let text: String
}

enum VideoExtras {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let cookie = "accessAgeDisclaimerPH=1; accessAgeDisclaimerUK=1; platform=mobile; hasVisited=1"

    /// Completion is called on a background queue.
    @discardableResult
    static func fetchResult(_ urlString: String, ajax: Bool = false,
                            completion: @escaping (Result<String, Error>) -> Void) -> RequestHandle {
        guard let url = URL(string: urlString), let host = url.host, !host.isEmpty,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            let handle = RequestHandle()
            DispatchQueue.global(qos: .userInitiated).async {
                if !handle.isCancelled { completion(.failure(NetworkFailure.invalidURL)) }
            }
            return handle
        }
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let host = url.host?.lowercased(), host == "www.pornhub.com" || host == "pornhub.com" {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        request.httpShouldHandleCookies = false
        if ajax { request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With") }
        return NetworkClient.shared.request(request) { result in
            completion(result.flatMap {
                guard let text = String(data: $0, encoding: .utf8) else { return .failure(NetworkFailure.emptyResponse) }
                return .success(text)
            })
        }
    }

    @discardableResult
    static func fetch(_ urlString: String, ajax: Bool = false, completion: @escaping (String?) -> Void) -> RequestHandle {
        fetchResult(urlString, ajax: ajax) { completion(try? $0.get()) }
    }

    @discardableResult
    static func loadComments(viewKey: String, popular: Bool, limit: Int = 40, completion: @escaping (Result<[VideoComment], Error>) -> Void) -> RequestHandle {
        let handle = RequestHandle()
        func fail(_ message: String) {
            DispatchQueue.main.async {
                guard !handle.isCancelled else { return }
                completion(.failure(NSError(domain: "ICO", code: 0, userInfo: [NSLocalizedDescriptionKey: message])))
            }
        }
        // The numeric video id is needed for the comments endpoint; the small embed page contains it.
        handle.include(fetch("https://www.pornhub.com/embed/\(viewKey)") { html in
            guard let html = html, let id = match(#""video_id"\s*:\s*(\d+)"#, in: html) else {
                fail("Could not load comments")
                return
            }
            let url = "https://www.pornhub.com/comment/show?id=\(id)&popular=\(popular ? 1 : 0)&what=video&page=1"
            handle.include(fetch(url, ajax: true) { body in
                guard let body = body else { fail("Could not load comments"); return }
                let comments = parse(body, limit: limit)
                DispatchQueue.main.async { if !handle.isCancelled { completion(.success(comments)) } }
            })
        })
        return handle
    }

    static func parse(_ html: String, limit: Int) -> [VideoComment] {
        var result: [VideoComment] = []
        let blocks = html.components(separatedBy: "<div class=\"commentBlock")
        for block in blocks.dropFirst() {
            if result.count >= limit { break }
            guard let rawText = match(#"<div class="commentMessage">\s*<span>(.*?)</span>"#, in: block) else { continue }
            let text = clean(rawText)
            if text.isEmpty { continue }
            let user = clean(match(#"usernameLink"[^>]*>([^<]+)</a>"#, in: block) ?? "")
            let date = clean(match(#"<div class="date floatRight">([^<]+)</div>"#, in: block) ?? "")
            let avatar = match(#"<img class="" src="([^"]+)""#, in: block).flatMap { URL(string: $0) }
            result.append(VideoComment(user: user.isEmpty ? "—" : user, avatarURL: avatar, date: date, text: text))
        }
        return result
    }

    static func clean(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&nbsp;": " "]
        for (key, value) in entities { s = s.replacingOccurrences(of: key, with: value) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func match(_ pattern: String, in string: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let m = regex.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)),
              m.numberOfRanges > 1,
              let range = Range(m.range(at: 1), in: string) else { return nil }
        return String(string[range])
    }
}
