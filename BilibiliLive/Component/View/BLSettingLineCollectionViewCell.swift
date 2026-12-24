//
//  BLSettingLineCollectionViewCell.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/29.
//

import SnapKit
import UIKit

class BLSettingLineCollectionViewCell: BLControlCollectionViewCell {
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let checkmark = UIImageView(image: UIImage(systemName: "checkmark"))

    override var surfaceRole: SurfaceRole { .sidebarRow }

    override func setup() {
        super.setup()
        NotificationCenter.default.addObserver(self, selector: #selector(setNeedsUpdateConfiguration), name: .sideMenuAutoSelectDidChange, object: nil)
        scaleFactor = BLTheme.Focus.rowScale
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = .init(pointSize: 28, weight: .medium)
        checkmark.tintColor = BLTheme.Color.primaryText
        checkmark.contentMode = .scaleAspectFit
        checkmark.preferredSymbolConfiguration = .init(pointSize: 24, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true

        let row = UIStackView(arrangedSubviews: [iconView, titleLabel, checkmark])
        row.alignment = .center
        row.spacing = 16
        contentView.addSubview(row)
        row.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(BLTheme.Spacing.controlInsetHorizontal)
            make.centerY.equalToSuperview()
        }
        iconView.snp.makeConstraints { make in
            make.size.equalTo(34).priority(.high)
        }
        checkmark.snp.makeConstraints { make in
            make.size.equalTo(26).priority(.high)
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
        let color = destructive ? BLTheme.Color.destructive : BLTheme.Color.primaryText
        iconView.tintColor = color
        titleLabel.textColor = color
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        // 自动切换只隐藏勾选图标，保留选中浅底板和辅助功能提示。
        checkmark.isHidden = !state.isSelected || Settings.sideMenuAutoSelectChange
        titleLabel.font = state.isSelected ? BLTheme.Typography.sidebarTitleSelected : BLTheme.Typography.sidebarTitle
        accessibilityTraits = state.isSelected ? [.button, .selected] : .button
    }

    @MainActor
    static func makeLayout() -> UICollectionViewLayout {
        BLTheme.Layout.makeSidebarLayout()
    }
}
