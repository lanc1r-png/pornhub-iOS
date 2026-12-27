//
//  BannerCollectionViewCell.swift
//  ICO-visualizer
//
//  Created by Anonymous on 28/09/21.
//

import UIKit

class BannerCollectionViewCell: FullWidthCollectionViewCell {
    @IBOutlet weak var backgroundViewCell: UIView!
    @IBOutlet weak var textLabel: UILabel!
    private var onTap: (() -> Void)?
    
    override func awakeFromNib() {
        super.awakeFromNib()
        backgroundViewCell.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
    }

    func setup(text: String, onTap: (() -> Void)? = nil){
        backgroundViewCell.setShadowAndCorner(cornerRadius: 8)
        self.onTap = onTap
        self.textLabel.text = text

        self.backgroundViewCell.isUserInteractionEnabled = true
    }
    
    @objc func handleTap(_ sender: UITapGestureRecognizer? = nil) {
        onTap?()
    }
    
    func setup(text: NSMutableAttributedString){
        backgroundViewCell.setShadowAndCorner(cornerRadius: 8)
        onTap = nil
        self.textLabel.attributedText = text
    }
}
