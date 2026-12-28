//
//  AppDelegate.swift
//  ICO-visualizer
//
//  Created by Anonymous on 24/09/2020.
//  Copyright © 2020 Anonymous. All rights reserved.
//

import UIKit
import SDWebImage
import AVFoundation
import AVKit

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    private var volumeObservation: NSKeyValueObservation?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SDImageCache.shared.config.maxMemoryCost = ProcessInfo.processInfo.physicalMemory < 4 * 1024 * 1024 * 1024 ? 96 * 1024 * 1024 : 150 * 1024 * 1024
        SDImageCache.shared.config.shouldCacheImagesInMemory = true
        SDWebImageDownloader.shared.config.maxConcurrentDownloads = 6
        SDWebImageDownloader.shared.config.downloadTimeout = 20
        SDWebImageDownloader.shared.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        SDWebImageDownloader.shared.setValue("https://www.pornhub.com/", forHTTPHeaderField: "Referer")
        SDImageCache.shared.config.maxDiskSize = 300 * 1024 * 1024
        SDImageCache.shared.config.maxDiskAge = 7 * 24 * 60 * 60
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.old, .new]) { _, change in
            guard let previous = change.oldValue, let volume = change.newValue, previous != volume else { return }
            DispatchQueue.main.async {
                let name: Notification.Name = volume > previous ? .didPressVolumeUp : .didPressVolumeDown
                NotificationCenter.default.post(name: name, object: nil, userInfo: ["volume": volume])
            }
        }
        return true
    }
    
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad { return .all }
        func hasVideo(_ controller: UIViewController?) -> Bool {
            guard let controller = controller else { return false }
            if controller is VideoDetailViewController || controller is AVPlayerViewController { return true }
            if let presented = controller.presentedViewController, hasVideo(presented) { return true }
            if let tabs = controller as? UITabBarController { return hasVideo(tabs.selectedViewController) }
            if let navigation = controller as? UINavigationController { return hasVideo(navigation.topViewController) }
            return false
        }
        return hasVideo(window?.rootViewController) ? .allButUpsideDown : .portrait
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        SDImageCache.shared.clearMemory()
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // Called when a new scene session is being created.
        // Use this method to select a configuration to create the new scene with.
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
        // Called when the user discards a scene session.
        // If any sessions were discarded while the application was not running, this will be called shortly after application:didFinishLaunchingWithOptions.
        // Use this method to release any resources that were specific to the discarded scenes, as they will not return.
    }
}



// Native players share one audio session. Browsing and silent preroll never
// explicitly activate it; a short grace period avoids interruption when paging.
final class PlaybackAudioSession {
    static let shared = PlaybackAudioSession()
    private var owners = Set<UUID>()
    private var active = false
    private var releaseID: UUID?

    func begin(owner: UUID) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.begin(owner: owner) }
            return
        }
        releaseID = nil
        owners.insert(owner)
        guard !active else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
            active = true
        } catch { }
    }

    func end(owner: UUID) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.end(owner: owner) }
            return
        }
        guard owners.remove(owner) != nil, owners.isEmpty else { return }
        let id = UUID()
        releaseID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.releaseID == id, self.owners.isEmpty else { return }
            self.releaseID = nil
            guard self.active else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            self.active = false
        }
    }
}
