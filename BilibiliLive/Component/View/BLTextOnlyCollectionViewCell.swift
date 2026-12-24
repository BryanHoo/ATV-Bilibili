//
//  BLTextOnlyCollectionViewCell.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/24.
//

import SnapKit
import UIKit

class BLTextOnlyCollectionViewCell: BLControlCollectionViewCell {
    let titleLabel = UILabel()

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.tileScale
        contentView.addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
            make.centerY.equalToSuperview()
            make.leading.trailing.equalToSuperview().inset(20)
        }
        BLTheme.Typography.apply(BLTheme.Typography.subtitle, to: titleLabel, color: BLTheme.Color.primaryText)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    override var accessibilityLabel: String? {
        get { titleLabel.text }
        set { super.accessibilityLabel = newValue }
    }
}
