//
//  BLControlCollectionViewCell.swift
//  BilibiliLive
//
//  导航与交互控制层共用的 Liquid Glass 焦点材质基类。
//  封面、评论、简介等内容卡片不继承此类，保持内容层纯净清晰。
//

import UIKit

class BLControlCollectionViewCell: BLMotionCollectionViewCell {
    enum SurfaceRole {
        /// 侧边栏导航项：静息透明、焦点在右侧内容区时选中态浅底、焦点态胶囊状 Liquid Glass
        case sidebarRow
        /// 独立设置项、选集胶囊与功能磁贴：静息保留柔和底板、焦点浮现 Liquid Glass
        case controlTile
        /// 悬浮于播放画面之上的控制行：静息使用压暗底板保证可读性、焦点浮现 Liquid Glass
        case overlayRow
    }

    private let surface = UIVisualEffectView()
    /// 焦点仍在同一侧栏内移动时抑制旧选中行的灰底，避免 250ms 延迟切换期间出现残留底色。
    private var suppressesSelectedSurfaceForSiblingFocus = false

    /// 子类可覆写以声明自身在控制层中的静息底面角色。
    var surfaceRole: SurfaceRole { .controlTile }

    override var focusMotionOffset: CGFloat {
        surfaceRole == .sidebarRow ? BLTheme.Focus.controlMotionOffset : BLTheme.Focus.motionOffset
    }

    override var focusShadowOffset: CGSize { BLTheme.Focus.controlShadowOffset }
    override var focusShadowOpacity: Float { BLTheme.Focus.controlShadowOpacity }
    override var focusShadowRadius: CGFloat { BLTheme.Focus.controlShadowRadius }
    override var anchorsTopOnFocus: Bool { false }

    override var focusShadowCornerRadius: CGFloat {
        surfaceRole == .sidebarRow ? bounds.height / 2 : BLTheme.Radius.control
    }

    override var focusShadowRect: CGRect? { bounds }

    /// 供极少数特殊场景覆写静息背景色，默认由 `surfaceRole` 决定。
    var unfocusedBackgroundColor: UIColor {
        switch surfaceRole {
        case .sidebarRow:
            return .clear
        case .controlTile:
            return BLTheme.Color.controlSurface
        case .overlayRow:
            return BLTheme.Color.scrim
        }
    }

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.tileScale
        surface.cornerConfiguration = surfaceRole == .sidebarRow
            ? .capsule()
            : .corners(radius: .fixed(BLTheme.Radius.control))
        backgroundView = surface
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAccessibilityContrastDidChange),
            name: UIAccessibility.darkerSystemColorsStatusDidChangeNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        suppressesSelectedSurfaceForSiblingFocus = false
    }

    @objc private func handleAccessibilityContrastDidChange() {
        setNeedsUpdateConfiguration()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if surfaceRole == .sidebarRow, let collectionView = superview as? UICollectionView {
            let nextInSidebar = context.nextFocusedView?.isDescendant(of: collectionView) ?? false
            let prevInSidebar = context.previouslyFocusedView?.isDescendant(of: collectionView) ?? false
            suppressesSelectedSurfaceForSiblingFocus = nextInSidebar
            // 焦点跨出或重新进入侧栏时，同步刷新当前选中行，避免滞后残留或丢失选中提示。
            if nextInSidebar != prevInSidebar,
               let selectedIndexPath = collectionView.indexPathsForSelectedItems?.first,
               let selectedCell = collectionView.cellForItem(at: selectedIndexPath) as? BLControlCollectionViewCell,
               selectedCell !== self
            {
                selectedCell.suppressesSelectedSurfaceForSiblingFocus = nextInSidebar
                selectedCell.setNeedsUpdateConfiguration()
            }
            setNeedsUpdateConfiguration()
        }
        super.didUpdateFocus(in: context, with: coordinator)
    }

    private var isSiblingFocusedInSidebar: Bool {
        guard surfaceRole == .sidebarRow else { return false }
        if suppressesSelectedSurfaceForSiblingFocus { return true }
        guard let collectionView = superview as? UICollectionView,
              let focusedView = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView
        else { return false }
        return focusedView.isDescendant(of: collectionView) && focusedView !== self
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        if state.isFocused {
            surface.effect = BLTheme.Material.makeFocusGlassEffect()
            surface.backgroundColor = .clear
            contentView.overrideUserInterfaceStyle = .light
        } else {
            let targetBackground: UIColor
            if surfaceRole == .sidebarRow, state.isSelected, !isSiblingFocusedInSidebar {
                targetBackground = BLTheme.Color.selectedSidebarSurface
            } else {
                targetBackground = unfocusedBackgroundColor
            }
            // 失焦时立即卸下 Liquid Glass 与投影底色，避免玻璃材质慢淡出造成上一项背景残留感。
            UIView.performWithoutAnimation {
                surface.effect = nil
                surface.backgroundColor = targetBackground
                contentView.overrideUserInterfaceStyle = .unspecified
            }
        }
    }
}
