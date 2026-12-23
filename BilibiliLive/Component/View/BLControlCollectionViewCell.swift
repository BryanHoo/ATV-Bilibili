//
//  BLControlCollectionViewCell.swift
//  BilibiliLive
//

import UIKit

/// 导航和操作项共用的焦点材质。封面、评论等内容卡片直接使用原有的内容基类。
class BLControlCollectionViewCell: BLMotionCollectionViewCell {
    private let surface = UIVisualEffectView()
    var unfocusedBackgroundColor: UIColor { UIColor.label.withAlphaComponent(0.10) }

    override func setup() {
        super.setup()
        surface.cornerConfiguration = .corners(radius: 24)
        backgroundView = surface
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        // 焦点移走就卸下玻璃。使用效果视图自身的圆角，确保高光沿着弧边绘制。
        if state.isFocused {
            let glass = UIGlassEffect(style: .regular)
            // 与 tvOS 系统按钮的亮色焦点保持一致，只切换控件内的语义色。
            glass.tintColor = UIColor.white.withAlphaComponent(0.8)
            surface.effect = glass
            surface.backgroundColor = .clear
            contentView.overrideUserInterfaceStyle = .light
        } else {
            surface.effect = nil
            surface.backgroundColor = unfocusedBackgroundColor
            contentView.overrideUserInterfaceStyle = .unspecified
        }
    }
}
