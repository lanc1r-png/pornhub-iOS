//
//  SettingsViewController.swift
//  ICO-visualizer
//
//  Created by Anonymous on 05/11/21.
//  Copyright © 2021 Anonymous. All rights reserved.
//

import UIKit

class SettingsViewController: BaseViewController {
    
    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.setupView(self)
        
        if let flowLayout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            flowLayout.headerReferenceSize = CGSize(width: UIScreen.main.bounds.width, height: 45)
            flowLayout.sectionInset = UIEdgeInsets(top: 12, left: 12, bottom: 0, right: 12)
            flowLayout.sectionHeadersPinToVisibleBounds = true
            flowLayout.estimatedItemSize = CGSize(
                width: UIScreen.main.bounds.width - 2,
                height: 200
            )
            flowLayout.invalidateLayout()
        }
        
        collectionView.reloadData()
    }
}

extension SettingsViewController: UICollectionViewDelegate, UICollectionViewDataSource {
    
    func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        switch kind {
        case UICollectionView.elementKindSectionHeader:

            let headerView = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: TitleSectionHeaderReusableView.className, for: indexPath) as! TitleSectionHeaderReusableView
            headerView.setupTitle(title: (indexPath.section == 0 ? "Settings" : "Content filters").localized)
            
            return headerView

        case UICollectionView.elementKindSectionFooter:
            return UICollectionReusableView()

        default:
            fatalError("Unexpected element kind")
        }
    }
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return section == 0 ? 4 : 2
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if indexPath.section == 1 {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ToggleCollectionViewCell.className, for: indexPath) as! ToggleCollectionViewCell
            let gay = indexPath.item == 0
            let filter = ContentFilter.current
            let title = (gay ? "Hide gay videos" : "Hide trans videos").localized
            cell.switchView.accessibilityLabel = title
            cell.setup(title: title, isOn: gay ? filter.hideGay : filter.hideTrans) { on in
                let current = ContentFilter.current
                ContentFilter(hideGay: gay ? on : current.hideGay,
                              hideTrans: gay ? current.hideTrans : on).save()
            }
            return cell
        }
        if indexPath.row == 1{
            let iconSelectionCell = collectionView.dequeueReusableCell(withReuseIdentifier: NavigationButtonCollectionViewCell.className, for: indexPath) as! NavigationButtonCollectionViewCell
            iconSelectionCell.setup(title: "Select App Icon".localized) { [weak self] in
                guard let self = self else { return }
                let iconSelectionVc = IconSelectionViewController()
                self.navigationController?.pushViewController(iconSelectionVc, animated: true)
            }
            return iconSelectionCell
        }
        if indexPath.row == 2{
            let iconSelectionCell = collectionView.dequeueReusableCell(withReuseIdentifier: NavigationButtonCollectionViewCell.className, for: indexPath) as! NavigationButtonCollectionViewCell
            iconSelectionCell.setup(title: "Setup a fake PIN".localized) { [weak self] in
                guard let self = self else { return }
                let pinVc = PinSetupViewController()
                pinVc.pinType = .fakePin
                self.navigationController?.pushViewController(pinVc, animated: true)
            }
            return iconSelectionCell
        }
        if indexPath.row == 3{
            let iconSelectionCell = collectionView.dequeueReusableCell(withReuseIdentifier: NavigationButtonCollectionViewCell.className, for: indexPath) as! NavigationButtonCollectionViewCell
            iconSelectionCell.setup(title: "Select Reels source".localized) { [weak self] in
                guard let self = self else { return }
                let pinVc = ReelSourceSelectionViewController()
                self.navigationController?.pushViewController(pinVc, animated: true)
            }
            return iconSelectionCell
        }
        // Dequeue exactly one cell per index path (dequeuing two crashes on modern iOS).
        let faceIdToggle = collectionView.dequeueReusableCell(withReuseIdentifier: ToggleCollectionViewCell.className, for: indexPath) as! ToggleCollectionViewCell
        faceIdToggle.switchView.accessibilityLabel = "Face ID".localized
        faceIdToggle.setup(title: "Face ID".localized, isOn: UserPreferences.shared.faceIdEnabled) { isOn in
            UserPreferences.shared.faceIdEnabled = isOn
        }
        return faceIdToggle
    }
}
