import Foundation

struct ReelElement: Codable, Equatable {
    let source: String
    let providerID: String?
    let videoUrl: String?
    let standardURL: String?
    let highQualityURL: String?
    let posterURL: String?
    let username: String?
    let avatarUrl: String?
    let likes: Int?
    let views: Int?
    let tags: [String]?
    let description: String?
    let verified: Bool?
    let externalUrl: String?
    let duration: Int?
    let width, height: Int?

    var identifier: String {
        let local = providerID.flatMap { $0.isEmpty ? nil : $0 } ?? videoUrl ?? ""
        return source + ":" + local
    }

    var sourceTitle: String {
        switch source {
        case "redgifs": return "Redgifs"
        case "xxxtik": return "XXX Tik"
        case "tikporn": return "Tik Porn"
        default: return source
        }
    }

    func isAllowed(by filter: ContentFilter) -> Bool {
        filter.allowsReel(tags: tags, description: description, url: videoUrl)
    }

    func playbackRequest(preferHD: Bool) -> ReelPlaybackRequest? {
        let sd = ReelPlaybackPolicy.validURL(standardURL).map { ReelStream(url: $0, quality: .sd) }
        let hd = ReelPlaybackPolicy.validURL(highQualityURL).map { ReelStream(url: $0, quality: .hd) }
        let original = ReelPlaybackPolicy.validURL(videoUrl).map { ReelStream(url: $0, quality: .original) }
        let ranked = preferHD ? [hd, sd, original] : [sd, hd, original]
        let candidates = ranked.compactMap { $0 }
        guard let primary = candidates.first else { return nil }
        return ReelPlaybackRequest(identifier: identifier, primary: primary,
                                   fallback: candidates.dropFirst().first { $0.url != primary.url })
    }
}

enum ReelQuality: String, Codable {
    case sd = "SD"
    case hd = "HD"
    case original = "Original"
}

struct ReelStream: Equatable {
    let url: URL
    let quality: ReelQuality
}

struct ReelPlaybackRequest: Equatable {
    let identifier: String
    let primary: ReelStream
    let fallback: ReelStream?
}

enum ReelPlaybackPolicy {
    static func validURL(_ raw: String?) -> URL? {
        guard let raw = raw, let url = URL(string: raw), url.host != nil,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    static func canPreload(lowPower: Bool, thermallyConstrained: Bool, memoryRestricted: Bool) -> Bool {
        !lowPower && !thermallyConstrained && !memoryRestricted
    }

    static func fraction(elapsed: Double, duration: Double) -> Double? {
        guard elapsed.isFinite, duration.isFinite, duration > 0 else { return nil }
        return min(1, max(0, elapsed / duration))
    }
}
