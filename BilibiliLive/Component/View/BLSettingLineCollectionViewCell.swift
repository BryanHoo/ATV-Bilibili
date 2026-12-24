//
//  BLSettingLineCollectionViewCell.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/29.
//

import UIKit

class BLSettingLineCollectionViewCell: BLControlCollectionViewCell {
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let checkmark = UIImageView(image: UIImage(systemName: "checkmark"))

    override func setup() {
        super.setup()
        NotificationCenter.default.addObserver(self, selector: #selector(setNeedsUpdateConfiguration), name: .sideMenuAutoSelectDidChange, object: nil)
        scaleFactor = 1.05
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = .init(pointSize: 28, weight: .medium)
        checkmark.tintColor = .label
        checkmark.contentMode = .scaleAspectFit

        let row = UIStackView(arrangedSubviews: [iconView, titleLabel, checkmark])
        row.alignment = .center
        row.spacing = 16
        contentView.addSubview(row)
        row.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(24)
            make.centerY.equalToSuperview()
        }
        iconView.snp.makeConstraints { make in
            make.size.equalTo(34).priority(.high)
        }
        checkmark.snp.makeConstraints { make in
            make.size.equalTo(28).priority(.high)
        }
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    func configure(title: String, icon: String? = nil, destructive: Bool = false) {
        titleLabel.text = title
        accessibilityLabel = title
        iconView.image = icon.flatMap { UIImage(systemName: $0) }
        iconView.isHidden = iconView.image == nil
        iconView.tintColor = destructive ? .systemRed : .label
        titleLabel.textColor = destructive ? .systemRed : .label
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        // 自动切换只隐藏勾选图标，保留当前内容的选中状态和辅助功能提示。
        checkmark.isHidden = !state.isSelected || Settings.sideMenuAutoSelectChange
        titleLabel.font = .systemFont(ofSize: 34, weight: state.isSelected ? .semibold : .regular)
        accessibilityTraits = state.isSelected ? [.button, .selected] : .button
    }

    static func makeLayout() -> UICollectionViewLayout {
        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.9),
                                              heightDimension: .fractionalHeight(1.0))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)

        let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0),
                                               heightDimension: .absolute(70))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize,
                                                       subitems: [item])
        group.edgeSpacing = .init(leading: nil, top: .fixed(10), trailing: nil, bottom: nil)
        let section = NSCollectionLayoutSection(group: group)
        let layout = UICollectionViewCompositionalLayout(section: section)
        return layout
    }
}
