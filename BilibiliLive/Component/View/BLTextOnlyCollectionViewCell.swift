//
//  BLTextOnlyCollectionViewCell.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/24.
//

import UIKit

class BLTextOnlyCollectionViewCell: BLControlCollectionViewCell {
    let titleLabel = UILabel()

    override func setup() {
        super.setup()
        scaleFactor = 1.08
        contentView.addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
            make.centerY.equalToSuperview()
            make.leading.trailing.equalToSuperview().inset(20)
        }
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        titleLabel.font = .systemFont(ofSize: 26, weight: .medium)
    }
}
