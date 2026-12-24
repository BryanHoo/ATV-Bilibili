//
//  BLTheme.swift
//  BilibiliLive
//
//  tvOS 26 原生 Liquid Glass 设计系统令牌。
//  遵循 Apple HIG — Materials：Liquid Glass 仅用于导航及交互控制层，内容展示层保持纯净清晰。
//

import UIKit

enum BLTheme {
    // MARK: - 语义色板

    enum Color {
        /// 主文本色（自适应深浅外观）
        static let primaryText = UIColor.label
        /// 次要信息色（UP 主名、时间、统计元数据、辅助说明）
        static let secondaryText = UIColor.secondaryLabel
        /// 弱提示色
        static let tertiaryText = UIColor.tertiaryLabel

        /// 媒体画面或深色遮罩上的高对比主文本
        static let onMediaText = UIColor.white
        /// 媒体画面或深色遮罩上的次要文本
        static let onMediaSecondaryText = UIColor.white.withAlphaComponent(0.84)
        /// 媒体画面或深色遮罩上的弱提示文本
        static let onMediaTertiaryText = UIColor.white.withAlphaComponent(0.68)

        /// 品牌强调色（角标、状态标识等点缀使用，不喧宾夺主）
        static let accent = UIColor.bilipink
        static let accentSecondary = UIColor.biliblue
        static let destructive = UIColor.systemRed

        /// 直播醒目留言（SuperChat）语义色
        static let superChatBadgeBackground = UIColor(hex: 0xFFCC4D)
        static let superChatBadgeText = UIColor.black
        static let superChatHighlight = UIColor(hex: 0xFFBF33, alpha: 0.18)

        /// 控制面静息态底色（设置行、选集按钮、操作磁贴）
        static let controlSurface = UIColor.label.withAlphaComponent(0.10)
        /// 侧边栏选中态非焦点底色（焦点移至右侧内容后仍清晰指示当前分区）
        static let selectedSidebarSurface = UIColor.label.withAlphaComponent(0.15)
        /// 内容卡片静息底板（评论、简介等非玻璃内容容器）
        static let contentCardSurface = UIColor.label.withAlphaComponent(0.10)
        /// 内容卡片焦点高亮底板（清晰内容反馈，不套用 Liquid Glass）
        static let contentCardFocusedSurface = UIColor.label.withAlphaComponent(0.18)

        /// 视频画面上的文字可读性压暗遮罩
        static let scrim = UIColor.black.withAlphaComponent(0.70)
        /// 模态弹窗背景压暗遮罩
        static let modalBackdrop = UIColor.black.withAlphaComponent(0.58)
        /// 分割线
        static let divider = UIColor.label.withAlphaComponent(0.18)
        /// 媒体加载占位底色
        static let mediaPlaceholder = UIColor.label.withAlphaComponent(0.08)
        /// 二维码静区白底，保证暗色客厅环境下扫码识别率
        static let qrCardBackground = UIColor.white
        /// 全屏详情页在背景封面尚未淡入前的动态画布底色，避免模态转场结束时因透明底闪屏
        static let canvasBackground = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.09, alpha: 1)
                : UIColor(white: 0.92, alpha: 1)
        }
    }

    // MARK: - 材质工厂（tvOS 26 Liquid Glass & 系统浮层）

    @MainActor
    enum Material {
        /// 交互控制项获得焦点时使用的原生 Liquid Glass。
        /// 遵循系统亮色焦点风格，并在「增强对比度」开启时提高不透明度。
        static func makeFocusGlassEffect() -> UIGlassEffect {
            let effect = UIGlassEffect(style: .regular)
            let tintAlpha: CGFloat = UIAccessibility.isDarkerSystemColorsEnabled ? 0.92 : 0.82
            effect.tintColor = UIColor.white.withAlphaComponent(tintAlpha)
            return effect
        }

        /// 浮层弹窗/侧滑抽屉容器底材。
        /// 容器使用系统暗色模糊，避免与内部焦点 Liquid Glass 形成玻璃叠加。
        static func makePanelBlurEffect() -> UIBlurEffect {
            UIBlurEffect(style: .dark)
        }
    }

    // MARK: - 10-Foot 排版层级（全面接入 Dynamic Type）

    enum Typography {
        static func scaledFont(
            size: CGFloat,
            weight: UIFont.Weight = .regular,
            textStyle: UIFont.TextStyle,
            monospacedDigits: Bool = false
        ) -> UIFont {
            let base = monospacedDigits
                ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                : UIFont.systemFont(ofSize: size, weight: weight)
            return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: base)
        }

        static func apply(_ font: UIFont, to label: UILabel, color: UIColor? = nil) {
            label.font = font
            label.adjustsFontForContentSizeCategory = true
            if let color {
                label.textColor = color
            }
        }

        /// 页面主标题（登录、账号管理、详情弹窗标题）
        static var pageTitle: UIFont { scaledFont(size: 48, weight: .semibold, textStyle: .title1) }
        /// 详情页视频标题 / 沉浸式预览标题
        static var heroTitle: UIFont { scaledFont(size: 44, weight: .semibold, textStyle: .title1) }
        /// 分区标题（视频选集、合集、推荐视频、热门评论、列表表头）
        static var sectionTitle: UIFont { scaledFont(size: 36, weight: .semibold, textStyle: .title3) }
        /// 侧边栏导航项
        static var sidebarTitle: UIFont { scaledFont(size: 32, weight: .regular, textStyle: .headline) }
        static var sidebarTitleSelected: UIFont { scaledFont(size: 32, weight: .semibold, textStyle: .headline) }

        /// 卡片主标题（大/标准/紧凑三档）
        static var cardTitleLarge: UIFont { scaledFont(size: 34, weight: .semibold, textStyle: .headline) }
        static var cardTitle: UIFont { scaledFont(size: 30, weight: .semibold, textStyle: .headline) }
        static var cardTitleCompact: UIFont { scaledFont(size: 28, weight: .semibold, textStyle: .callout) }

        /// 10-foot 正文（>= 29pt）
        static var body: UIFont { scaledFont(size: 29, weight: .regular, textStyle: .body) }
        static var bodyMedium: UIFont { scaledFont(size: 29, weight: .medium, textStyle: .body) }

        /// 副标题 / 次要按钮文字
        static var subtitle: UIFont { scaledFont(size: 26, weight: .medium, textStyle: .callout) }
        /// 卡片副信息 / 元数据 / 设置分组标题
        static var caption: UIFont { scaledFont(size: 24, weight: .medium, textStyle: .footnote) }
        static var captionMono: UIFont { scaledFont(size: 24, weight: .medium, textStyle: .footnote, monospacedDigits: true) }

        /// 紧凑图文按钮标题（视频详情操作栏）
        static var compactButton: UIFont { scaledFont(size: 23, weight: .medium, textStyle: .caption1) }
        /// 封面底部统计与时长浮层
        static var overlay: UIFont { scaledFont(size: 21, weight: .semibold, textStyle: .caption1, monospacedDigits: true) }
        /// 角标徽章
        static var badge: UIFont { scaledFont(size: 20, weight: .semibold, textStyle: .caption2) }
    }

    // MARK: - 圆角梯度（统一 continuous 曲率）

    enum Radius {
        /// 16:9 媒体封面卡片
        static let mediaCard: CGFloat = 16
        /// 纯净内容卡片（评论卡片、简介焦点底板、二维码白卡）
        static let contentCard: CGFloat = 20
        /// 交互控制项（侧栏行、设置行、选集按钮、功能磁贴）
        static let control: CGFloat = 22
        /// 浮层信息条、调试面板
        static let overlay: CGFloat = 24
        /// 模态面板容器（账号切换等）
        static let panel: CGFloat = 36
        /// 紧凑角标
        static let badge: CGFloat = 10
    }

    // MARK: - 间距与安全区节奏

    enum Spacing {
        static let screenHorizontal: CGFloat = 80
        static let screenVertical: CGFloat = 48
        static let sectionGap: CGFloat = 44
        static let sectionHeaderBottom: CGFloat = 20

        static let gridColumnGapLarge: CGFloat = 44
        static let gridColumnGap: CGFloat = 36
        static let gridColumnGapCompact: CGFloat = 32

        static let gridRowGapLarge: CGFloat = 48
        static let gridRowGap: CGFloat = 40
        static let gridRowGapCompact: CGFloat = 36

        static let controlInsetHorizontal: CGFloat = 24
        static let controlInsetVertical: CGFloat = 12
    }

    // MARK: - 布局规格与复用工厂

    enum Layout {
        static let sidebarWidth: CGFloat = 440
        static let sidebarHorizontalPadding: CGFloat = 28
        static let sidebarRowHeight: CGFloat = 72
        static let sidebarRowSpacing: CGFloat = 12
        static let sidebarContentGap: CGFloat = 24
        static let mediaAspectRatio: CGFloat = 16.0 / 9.0

        /// 个人中心、关注、排行榜、收藏、直播共用的标准侧边栏列表布局。
        @MainActor
        static func makeSidebarLayout() -> UICollectionViewLayout {
            let itemSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .fractionalHeight(1.0)
            )
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .absolute(sidebarRowHeight)
            )
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = sidebarRowSpacing
            // 左右留出 28pt 缓冲，确保侧栏焦点放大、微位移与轻柔阴影在 clipsToBounds 下不被裁切。
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 20,
                leading: sidebarHorizontalPadding,
                bottom: 36,
                trailing: sidebarHorizontalPadding
            )
            return UICollectionViewCompositionalLayout(section: section)
        }
    }

    // MARK: - 焦点动效与抬升阴影

    enum Focus {
        static let rowScale: CGFloat = 1.04
        static let tileScale: CGFloat = 1.05
        static let cardScale: CGFloat = 1.08
        static let motionOffset: CGFloat = 8
        static let controlMotionOffset: CGFloat = 4
        /// 媒体海报卡片的抬升阴影
        static let shadowOffset = CGSize(width: 0, height: 14)
        static let shadowOpacity: Float = 0.22
        static let shadowRadius: CGFloat = 18
        /// Liquid Glass 导航与控制项的轻柔贴合阴影（避免在浅色背景下出现厚重灰块）
        static let controlShadowOffset = CGSize(width: 0, height: 6)
        static let controlShadowOpacity: Float = 0.10
        static let controlShadowRadius: CGFloat = 12
    }
}
