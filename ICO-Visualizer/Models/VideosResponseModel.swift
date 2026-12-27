//
//  VideoResponseModel.swift
//  ICO-visualizer
//
//  Created by Anonymous on 03/11/21.
//  Copyright © 2021 Anonymous. All rights reserved.
//

import Foundation

// MARK: - VideoResponse
struct VideosResponseModel: Codable {
    let videos: [Video]
}

// MARK: - VideoResult
struct VideoResult: Codable {
    let video: Video
}

// MARK: - Video
struct Video: Codable {
    let duration: String?
    let views: Int?
    let videoID: String?
    let ratings: Int?
    let rating: Rating?
    let title: String?
    let url: String?
    let defaultThumb, thumb: String?
    let publishDate: String?
    let thumbs: [Thumb]?
    let tags: [Tag]?
    let pornstars: [Pornstar]?
    let categories: [Category]?
    let segment: String?

    enum CodingKeys: String, CodingKey {
        case duration, views
        case videoID = "video_id"
        case ratings, title, url
        case defaultThumb = "default_thumb"
        case thumb
        case rating
        case publishDate = "publish_date"
        case thumbs, tags, pornstars, categories, segment
    }
}

struct Rating: Codable {
    let ratingString: String
    private let numeric: Double?

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let number = try? value.decode(Double.self) {
            numeric = number
            ratingString = String(number)
        } else {
            numeric = nil
            ratingString = try value.decode(String.self)
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        if let number = numeric { try value.encode(number) }
        else { try value.encode(ratingString) }
    }
}

// MARK: - Category
struct Category: Codable {
    let category: String?
    let id: String?
}

// MARK: - Pornstar
struct Pornstar: Codable {
    let pornstarName: String?

    enum CodingKeys: String, CodingKey {
        case pornstarName = "pornstar_name"
    }
}

// MARK: - Tag
struct Tag: Codable {
    let tagName: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
    }
}

// MARK: - Thumb
struct Thumb: Codable {
    let size: String?
    let width, height: String?
    let src: String?
}
