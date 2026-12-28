//
//  UserPreferences.swift
//  ICO-visualizer
//
//  Created by Anonymous on 05/11/21.
//  Copyright © 2021 Anonymous. All rights reserved.
//

import UIKit

class UserPreferences{
    static let shared = UserPreferences()
    
    var reelSource: APIService.ReelSource {
        get{
            if let str = UserDefaults.standard.string(forKey: "reelSource"){
                return APIService.ReelSource(rawValue: str) ?? APIService.ReelSource.redgifs
            }
            return APIService.ReelSource.redgifs
        }
        set{
            UserDefaults.standard.set(newValue.rawValue, forKey: "reelSource")
        }
    }
    
    var isAudioOn: Bool {
        get{
            if UserDefaults.standard.object(forKey: "isAudioOn") == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: "isAudioOn")
        }
        set{
            UserDefaults.standard.set(newValue, forKey: "isAudioOn")
        }
    }
    
    /// Reels quality is separate from the long-form player preference.
    var preferHDReels: Bool {
        get { UserDefaults.standard.object(forKey: "reels.preferHD") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "reels.preferHD") }
    }

    var userPin: String? {
        get{
            return UserDefaults.standard.string(forKey: "userPin")
        }
        set{
            UserDefaults.standard.set(newValue, forKey: "userPin")
        }
    }
    
    var userFakePin: String? {
        get{
            return UserDefaults.standard.string(forKey: "userFakePin")
        }
        set{
            UserDefaults.standard.set(newValue, forKey: "userFakePin")
        }
    }
    
    var faceIdEnabled: Bool {
        get{
            return UserDefaults.standard.bool(forKey: "faceId")
        }
        set{
            UserDefaults.standard.set(newValue, forKey: "faceId")
        }
    }
    
    var starToFind: String? {
        get {
            return UserDefaults.standard.string(forKey: "starToFind")
        }
        set{
            UserDefaults.standard.set(newValue, forKey: "starToFind")
        }
    }
}


class UserBookmakrs {
    static let shared = UserBookmakrs()
    // All consumers are UI controllers. Cache decoded data for cell membership checks.
    private var videoSnapshot: (raw: String, rows: [Video], ids: Set<String?>)?
    private var starSnapshot: (raw: String, rows: [Star], names: Set<String?>)?
    
    func saveVideoToBookmark(video: Video){
        guard let id = video.videoID, !id.isEmpty, videoDataReadable else { return }
        if self.checkVideoBookmarksCointain(video){
            return
        }
        var bookmarks = self.getVideosBookmarks()
        bookmarks.append(video)
        self.serializeVideosToUserDefaults(bookmarks)
    }
    
    func removeVideoBookmark(video: Video){
        guard let id = video.videoID else { return }
        try? removeVideoBookmarks(ids: [id])
    }
    
    func getVideosBookmarks() -> [Video] {
        guard let raw = UserDefaults.standard.string(forKey: "videobookmarks") else {
            videoSnapshot = nil
            return []
        }
        if let snapshot = videoSnapshot, snapshot.raw == raw { return snapshot.rows }
        guard let result = try? JSONDecoder().decode([Video].self, from: Data(raw.utf8)) else {
            videoSnapshot = nil
            return []
        }
        videoSnapshot = (raw, result, Set(result.map { $0.videoID }))
        return result
    }

    func checkVideoBookmarksCointain(_ video: Video) -> Bool {
        guard let id = video.videoID, !id.isEmpty else { return false }
        _ = getVideosBookmarks()
        return videoSnapshot?.ids.contains(id) == true
    }

    var videoDataReadable: Bool {
        _ = getVideosBookmarks()
        return UserDefaults.standard.object(forKey: "videobookmarks") == nil || videoSnapshot != nil
    }

    func removeVideoBookmarks(ids: Set<String>) throws {
        guard videoDataReadable else { throw LibraryStore.StoreError.unavailable }
        let rows = getVideosBookmarks().filter { $0.videoID.map(ids.contains) != true }
        let data = try JSONEncoder().encode(rows)
        UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: "videobookmarks")
        videoSnapshot = nil
        NotificationCenter.default.post(name: .didUpdateBookmarks, object: nil)
    }

    private func serializeVideosToUserDefaults(_ videos: [Video]){
        do {
            let result = try JSONEncoder().encode(videos)
            let resultString = String(data: result, encoding: .utf8)
            UserDefaults.standard.set(resultString, forKey: "videobookmarks")
            videoSnapshot = nil
            NotificationCenter.default.post(name: .didUpdateBookmarks, object: nil)
        }
        catch {
            print(error)
        }
    }
    
    func saveStarToBookmark(star: Star){
        guard let name = star.starName, !name.isEmpty, starDataReadable else { return }
        if self.checkStarBookmarksCointain(star){
            return
        }
        var bookmarks = self.getStarsBookmarks()
        bookmarks.append(star)
        self.serializeStarsToUserDefaults(bookmarks)
    }
    
    func removeStarBookmark(star: Star){
        guard let name = star.starName else { return }
        try? removeStarBookmarks(names: [name])
    }
    
    func getStarsBookmarks() -> [Star] {
        guard let raw = UserDefaults.standard.string(forKey: "starsbookmarks") else {
            starSnapshot = nil
            return []
        }
        if let snapshot = starSnapshot, snapshot.raw == raw { return snapshot.rows }
        guard let result = try? JSONDecoder().decode([Star].self, from: Data(raw.utf8)) else {
            starSnapshot = nil
            return []
        }
        starSnapshot = (raw, result, Set(result.map { $0.starName }))
        return result
    }

    func checkStarBookmarksCointain(_ star: Star) -> Bool {
        guard let name = star.starName, !name.isEmpty else { return false }
        _ = getStarsBookmarks()
        return starSnapshot?.names.contains(name) == true
    }

    var starDataReadable: Bool {
        _ = getStarsBookmarks()
        return UserDefaults.standard.object(forKey: "starsbookmarks") == nil || starSnapshot != nil
    }

    func removeStarBookmarks(names: Set<String>) throws {
        guard starDataReadable else { throw LibraryStore.StoreError.unavailable }
        let rows = getStarsBookmarks().filter { $0.starName.map(names.contains) != true }
        let data = try JSONEncoder().encode(rows)
        UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: "starsbookmarks")
        starSnapshot = nil
        NotificationCenter.default.post(name: .didUpdateBookmarks, object: nil)
    }

    private func serializeStarsToUserDefaults(_ stars: [Star]){
        do {
            let result = try JSONEncoder().encode(stars)
            let resultString = String(data: result, encoding: .utf8)
            UserDefaults.standard.set(resultString, forKey: "starsbookmarks")
            starSnapshot = nil
            NotificationCenter.default.post(name: .didUpdateBookmarks, object: nil)
        }
        catch {
            print(error)
        }
    }
}
