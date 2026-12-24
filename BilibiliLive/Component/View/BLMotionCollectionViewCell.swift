//
//  BLMotionCollectionViewCell.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/23.
//

import TVUIKit
import UIKit

class BLMotionCollectionViewCell: UICollectionViewCell {
    private var motionEffectV: UIInterpolatingMotionEffect!
    private var motionEffectH: UIInterpolatingMotionEffect!
    var scaleFactor: CGFloat = BLTheme.Focus.cardScale

    var focusMotionOffset: CGFloat { BLTheme.Focus.motionOffset }
    var focusShadowOffset: CGSize { BLTheme.Focus.shadowOffset }
    var focusShadowOpacity: Float { BLTheme.Focus.shadowOpacity }
    var focusShadowRadius: CGFloat { BLTheme.Focus.shadowRadius }
    var focusShadowCornerRadius: CGFloat { BLTheme.Radius.mediaCard }
    var focusShadowRect: CGRect? { nil }
    var anchorsTopOnFocus: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    func setup() {
        motionEffectV = UIInterpolatingMotionEffect(keyPath: "center.y", type: .tiltAlongVerticalAxis)
        motionEffectV.maximumRelativeValue = focusMotionOffset
        motionEffectV.minimumRelativeValue = -focusMotionOffset
        motionEffectH = UIInterpolatingMotionEffect(keyPath: "center.x", type: .tiltAlongHorizontalAxis)
        motionEffectH.maximumRelativeValue = focusMotionOffset
        motionEffectH.minimumRelativeValue = -focusMotionOffset
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if isFocused {
            updateShadowPath()
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isFocused, !UIAccessibility.isReduceMotionEnabled {
            coordinator.addCoordinatedAnimations {
                self.updateTransform()
                self.addMotionEffect(self.motionEffectH)
                self.addMotionEffect(self.motionEffectV)
            }
        } else {
            // 失焦时立即清除阴影，防止快速移动焦点时上一项残留阴影尾巴。
            layer.shadowOpacity = 0
            layer.shadowOffset = .zero
            layer.shadowPath = nil
            coordinator.addCoordinatedAnimations {
                self.updateTransform()
                self.removeMotionEffect(self.motionEffectH)
                self.removeMotionEffect(self.motionEffectV)
            }
        }
    }

    func updateTransform() {
        if isFocused {
            // 减弱动态效果时仍保留抬升阴影，让卡片清晰传达焦点。
            let scale = UIAccessibility.isReduceMotionEnabled ? 1 : scaleFactor
            transform = CGAffineTransformMakeScale(scale, scale)
            if anchorsTopOnFocus {
                let scaleDiff = (bounds.size.height * scale - bounds.size.height) / 2
                transform = CGAffineTransformTranslate(transform, 0, -scaleDiff)
            }
            updateShadowPath()
            layer.shadowOffset = focusShadowOffset
            layer.shadowOpacity = focusShadowOpacity
            layer.shadowRadius = focusShadowRadius
        } else {
            transform = CGAffineTransformIdentity
            layer.shadowOpacity = 0
            layer.shadowOffset = .zero
            layer.shadowPath = nil
        }
    }

    private func updateShadowPath() {
        guard let rect = focusShadowRect, !rect.isEmpty else {
            layer.shadowPath = nil
            return
        }
        // 显式指定圆角阴影路径，避免对 UIVisualEffectView / 透明文本做离屏 alpha 采样造成脏灰投影。
        layer.shadowPath = UIBezierPath(roundedRect: rect, cornerRadius: focusShadowCornerRadius).cgPath
    }
}
