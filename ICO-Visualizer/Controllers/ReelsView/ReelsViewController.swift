//
//  ReelsViewController.swift
//  ICO-visualizer
//
//  Created by Anonymous on 10/11/21.
//  Copyright © 2021 Anonymous. All rights reserved.
//

import Foundation
import UIKit

class ReelsViewController: BaseViewController {
    
    private var coordinator: ReelsViewCoordinator!
    
    let refreshControl = UIRefreshControl()
    
    private var loadingData = false
    override var bottomContentInset: CGFloat { return 0 }
    var coordinatorIsEmpty: Bool { return collectionView.numberOfItems(inSection: 0) == 0 }

    private var currentPage: Int = 0
    
    let audioImageView: UIImageView = {
        let view = UIImageView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        return view
    }()
    
    let loadingView: UIActivityIndicatorView = {
        let view = UIActivityIndicatorView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.startAnimating()
        view.isHidden = true
        return view
    }()
    
    
    
    override func viewDidLoad() {
        self.view.addSubview(loadingView)
        loadingView.centerXAnchor.constraint(equalTo: self.view.centerXAnchor).isActive = true
        loadingView.centerYAnchor.constraint(equalTo: self.view.centerYAnchor).isActive = true
        
        super.viewDidLoad()
        self.coordinator = ReelsViewCoordinator(self)
        
        self.collectionView.setupView(self)
        self.collectionView.isPagingEnabled = true
        self.collectionView.contentInsetAdjustmentBehavior = .never
        collectionTopConstraint?.isActive = false
        collectionBottomConstraint?.isActive = false
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        self.collectionView.showsVerticalScrollIndicator = false
        self.loadingData = true
        
        let layout = self.collectionView.collectionViewLayout
        if let flowLayout = layout as? UICollectionViewFlowLayout {
            flowLayout.estimatedItemSize = .zero
            flowLayout.minimumLineSpacing = 0
            flowLayout.minimumInteritemSpacing = 0
        }
        
        self.view.addSubview(audioImageView)
        audioImageView.centerYAnchor.constraint(equalTo: self.collectionView.centerYAnchor).isActive = true
        audioImageView.centerXAnchor.constraint(equalTo: self.collectionView.centerXAnchor).isActive = true
        audioImageView.widthAnchor.constraint(equalToConstant: 40).isActive = true
        audioImageView.heightAnchor.constraint(equalToConstant: 40).isActive = true
        audioImageView.tintColor = ColorLayout.default_grey
        
        refreshControl.addTarget(self, action: #selector(self.refresh(_:)), for: .valueChanged)
        collectionView.refreshControl = refreshControl
        
        let bottomRefresh = UIRefreshControl()
        self.collectionView.bottomRefreshControl = bottomRefresh
        collectionView.alwaysBounceVertical = true
        view.bringSubviewToFront(loadingView)
        refresh(self)
        
        
        NotificationCenter.default.addObserver(self, selector: #selector(onDidChangePreferences(_:)), name: .contentFilterChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onDidPressVolumeUp(_:)), name: .didPressVolumeUp, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onDidChangePreferences(_:)), name: .didChangeReelPreference, object: nil)
    }
    
    @objc func refresh(_ sender: AnyObject) {
        pauseVideoIfNeeded()
        currentPage = 0
        loadingData = true
        errorTextLabel.isHidden = true
        loadingView.isHidden = false
        collectionView.setContentOffset(.zero, animated: false)
        self.coordinator.reloadAll()
    }
    
    @objc func onDidChangePreferences(_ notification: Notification){
        refresh(self)
    }
    
    @objc func onDidPressVolumeUp(_ notification: Notification){
        if UserPreferences.shared.isAudioOn == false{
            self.switchSound()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        for cell in self.collectionView.visibleCells {
            if let videoCell = (cell as? ReelCollectionViewCell){
                videoCell.player?.pause()
            }
        }
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.playVideoIfNeeded()
    }
    
    func pauseVideoIfNeeded(){
        for cell in self.collectionView.visibleCells {
            if let videoCell = (cell as? ReelCollectionViewCell){
                videoCell.player?.pause()
            }
        }
    }
    
    func playVideoIfNeeded(){
        for cell in self.collectionView.visibleCells {
            if let videoCell = (cell as? ReelCollectionViewCell){
                if videoCell.index == currentPage {
                    videoCell.player?.play()
                }
                else{
                    videoCell.player?.pause()
                }
            }
        }
    }
    
    deinit{
        NotificationCenter.default.removeObserver(self)
    }
}

extension ReelsViewController: UICollectionViewDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        return CGSize(width: collectionView.frame.width, height: collectionView.frame.height)
    }
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.coordinator.videos.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if indexPath.row < 0 {
            return collectionView.dequeueReusableCell(withReuseIdentifier: TitleCollectionViewCell.className, for: indexPath)
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ReelCollectionViewCell.className, for: indexPath) as! ReelCollectionViewCell
        cell.setup(element: self.coordinator.videos[indexPath.row], index: indexPath.row, playOnStart: false, isAudioOn: UserPreferences.shared.isAudioOn, delegate: self)
        
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let videoCell = (cell as? ReelCollectionViewCell) else { return }
        if indexPath.item == currentPage && view.window != nil && UIApplication.shared.applicationState == .active {
            videoCell.player?.play()
        }
    }
    
    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let videoCell = (cell as? ReelCollectionViewCell) else { return }
        videoCell.player?.pause()
        
    }
    
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        let x = scrollView.contentOffset.y
        let w = scrollView.bounds.size.height
        guard w > 0, !coordinator.videos.isEmpty else { return }
        currentPage = max(0, min(coordinator.videos.count - 1, Int((x / w).rounded())))
        for cell in self.collectionView.visibleCells {
            if let videoCell = (cell as? ReelCollectionViewCell){
                if videoCell.index == currentPage {
                    videoCell.player?.play()
                }
                else{
                    videoCell.player?.pause()
                }
            }
        }
        let lastElement = self.coordinator.videos.count - 4
        if !loadingData && !coordinator.ended && self.currentPage >= lastElement {
            collectionView.bottomRefreshControl?.beginRefreshing()
            loadingData = true
            self.coordinator.loadMore()
        }
    }
}

extension ReelsViewController: ReelsViewControllerDelegate {
    func showReelsError(_ message: String) {
        DispatchQueue.main.async {
            self.loadingData = false
            self.refreshControl.endRefreshing()
            self.collectionView.bottomRefreshControl?.endRefreshing()
            self.loadingView.isHidden = true
            if self.coordinatorIsEmpty {
                self.errorTextLabel.text = message + "\n\n" + "Pull down to retry".localized
                self.errorTextLabel.isHidden = false
            }
        }
    }

    func reloadView(newIndexs: [IndexPath]) {
        loadingView.isHidden = true
        errorTextLabel.isHidden = true
        loadingData = false
        refreshControl.endRefreshing()
        collectionView.bottomRefreshControl?.endRefreshing()
        guard !newIndexs.isEmpty else { return }
        if newIndexs.first?.item == 0 || collectionView.numberOfItems(inSection: 0) + newIndexs.count != coordinator.videos.count {
            collectionView.reloadData()
        } else {
            collectionView.insertItems(at: newIndexs)
        }
    }
    
    func openUrl(url: URL) {
        let alert = UIAlertController(title: "Alert".localized, message: String(format: "You will be redirected to an external link\nOpen: %@?".localized, url.absoluteString), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Open".localized, style: .default, handler: { action in
            if UIApplication.shared.canOpenURL(url){
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }))
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel, handler: nil))
        self.present(alert, animated: true, completion: nil)
    }
    
    func switchSound() {
        if UserPreferences.shared.isAudioOn {
            audioImageView.image = UIImage(named: "audio_off")
            UserPreferences.shared.isAudioOn = false
            for cell in self.collectionView.visibleCells {
                if let videoCell = (cell as? ReelCollectionViewCell){
                    videoCell.player?.volume = 0
                }
            }
        }
        else{
            UserPreferences.shared.isAudioOn = true
            audioImageView.image = UIImage(named: "audio_on")
            for cell in self.collectionView.visibleCells {
                if let videoCell = (cell as? ReelCollectionViewCell){
                    videoCell.player?.volume = 1
                }
            }
        }
        audioImageView.isHidden = false
        audioImageView.alpha = 1
        UIView.animate(withDuration: 1) {
            self.audioImageView.alpha = 0
        } completion: { completed in
            
        }
    }
    
    func reloadCollection() {
        self.collectionView.reloadData()
    }
    
    func openWebView(title: String, url: String){
        let vc = WebViewController()
        vc.url = url
        vc.titleText = title
        self.pauseVideoIfNeeded()
        self.present(vc, animated: true, completion: nil)
    }
}
