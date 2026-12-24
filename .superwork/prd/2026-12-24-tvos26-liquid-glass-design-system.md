# tvOS 26 Liquid Glass 统一设计系统与界面规范设计

## Goal

基于 tvOS 26 引入的 Liquid Glass 与 Apple Human Interface Guidelines（Materials / Apple TV 10-foot UI / Focus & Accessibility），为 ATV-Bilibili 建立一套单一事实来源的原生设计系统（`BLTheme`），统一全项目的主题语义色、材质分层、排版层级、圆角、布局栅格、间距与焦点反馈，使整个应用呈现与 Apple 官方 TV App 一致的成熟原生体验。

核心设计原则：**液态玻璃只属于导航与交互控制层；内容展示层（视频封面、简介、评论、播放画面）保持纯净清晰，绝不滥用玻璃或叠加玻璃。**

## Suggested Spec Reads

本次设计已查阅并遵循以下项目规范与设计指南：
- `.superwork/config.json`
- `.superwork/spec/shared/index.md`
- `.superwork/spec/shared/directory-structure.md`
- `.superwork/spec/shared/quality-guidelines.md`
- `.superwork/spec/guides/index.md`
- `.superwork/spec/guides/code-reuse-thinking-guide.md`
- `.superwork/spec/guides/cross-platform-thinking-guide.md`
- `.agent/skills/tvos-design-guidelines/SKILL.md`

## Existing Context

对全项目 UI 层的审计显示，近期提交（`e7fadc7`、`7645fd6`、`fdec18d`）已经将部分按钮与 Cell 升级为 tvOS 26 的 `.glass()` 与 `UIGlassEffect`，但整体仍存在明显的样式割裂与历史遗留问题：

1. **缺少统一的设计 Token**：颜色、字号、圆角、间距、焦点缩放分散硬编码在 20+ 个视图控制器与 Cell 中；旧的 `UIColor(named: "titleColor")` 在深色模式下为纯白，导致视频卡片副标题（UP 主名/时间）与主标题缺少层级；`UIColor(named: "bgColor")` 在浅色模式下解析为 tvOS 蓝色 `tintColor`。
2. **材质与层次混用**：
   - `BLControlCollectionViewCell` 对所有子类统一使用 `0.10` 灰底，未区分「侧边栏导航项」（静息态应轻盈透明、选中态浅底、焦点态浮现 Liquid Glass）与「独立操作磁贴/设置行」（静息态柔和底板、焦点态 Liquid Glass）。
   - `VideoDetailViewController` 的播放主按钮与次要互动按钮视觉权重相同，未区分 Primary CTA（`.prominentGlass()`）与 Secondary Action（`.glass()`）。
   - `ReplyCell` 仍使用 `TVCardView` 子类 `BLCardView` 并通过脆弱的私有子视图层级（`subviews.first?.subviews.first?...`）修改圆角；`NoteDetailView` 使用不透明 `bgColor` 突变显隐。
3. **布局、栅格与间距不统一**：
   - 侧边栏宽度与行布局存在 3 套实现：`CategoryViewController`（宽 500）、`FollowsViewController`（宽 420）、`PersonalViewController`（宽 400 + FlowLayout 66pt 行高），且行高分别为 70 / 66 / 68pt。
   - `FeedCollectionViewController` 通过 `item.contentInsets = 30/35` 实现列间距，导致屏幕外边距仅 30-35pt（低于 TV 安全区），同时 `TitleSupplementaryView`（leading 20）、`UpSpaceTitleSupplementaryView`（leading 30）、`ToViewHeaderSupplementaryView`（leading 30）与卡片左边缘均未对齐。
   - `RelatedVideoCell` 封面宽高比为错误的 `14:9`，与 B 站 16:9 封面及 `FeedCollectionViewCell` 不一致；`Main.storyboard` 中视频详情背景图 `contentMode` 为 `scaleAspectFit`（产生黑边）且封面图无圆角；部分元数据标签硬编码 `HelveticaNeue`。
   - `ReplyDetailViewController` 中 `replyCollectionView` 存在互相冲突的约束（同时约束 `leading/trailing` 与 `width == 360`）。
   - `BLOverlayView` 的 SF Symbol 配置了 `pointSize: 10` 后被拉伸至 `21pt`，导致图标发糊。
4. **10-foot 可读性与无障碍缺口**：
   - 多处文本低于舒适阅读尺寸（`UpCell.despLabel` 20pt、`FeedDisplayStyle.sideBar.upFont` 20pt、`FeedFlowListCell.overlayView` 14pt、`FeedCollectionViewCell.upLabel` 使用 `minimumScaleFactor = 0.1` 过度缩小）。
   - 大量硬编码 `UIFont.systemFont` 未接入 `UIFontMetrics` 与 `adjustsFontForContentSizeCategory`；`SettingsSwitchCell` 未显式设置字体；`FeedCollectionViewCell`、`AccountSwitcherCell`、`SettingsSwitchCell` 等缺少完整的 VoiceOver `accessibilityLabel`。

## Viable Approaches & Trade-offs

| 方案 | 做法 | 优点 | 缺点 |
| --- | --- | --- | --- |
| **方案 A（推荐）：原生轻量 Design System（`BLTheme` + 分层基础组件重构）** | 在 `Component/View/BLTheme.swift` 定义精简语义 Token（色板、字体、圆角、间距、布局工厂、材质工厂）；增强现有 `BLButton`、`BLControlCollectionViewCell`、`BLMotionCollectionViewCell`、`BLOverlayView` 等基类，并统一迁移所有页面 | 零新增第三方依赖；100% 贴合 tvOS 26 原生 UIKit 机制（`UIGlassEffect`、`UIButton.Configuration`、`UICornerConfiguration`、`UIFontMetrics`）；改动清晰、可维护、不破坏业务流 | 需逐页清理旧硬编码值与 Storyboard 局部样式 |
| **方案 B：引入全局 Appearance Proxy / 主题运行时引擎** | 通过 `UIAppearance` 与动态主题对象在运行时切换皮肤 | 理论上支持多套自定义皮肤 | 违背 tvOS 原生设计哲学，容易与 `UIGlassEffect` / `UITabBarController` / `AVPlayerViewController` 原生外观冲突，过度设计 |
| **方案 C：仅新建颜色与字体常量，不动布局与组件** | 只做文本替换，保留各页面现有布局和旧 `TVCardView` | 改动面最小 | 无法解决侧栏割裂、卡片比例错误、安全区对齐、Liquid Glass 层级混淆等根本体验问题，产品感无法提升 |

**推荐选择方案 A**：以最小、最原生、零投机的代码建立 `BLTheme`，在共享基础组件层一次性解决材质分层、字体缩放、圆角、焦点反馈和栅格对齐，再将各业务页面收敛到统一规范。

## Recommended Design

### 1. 材质分层架构（遵循 Apple HIG — Materials）

```text
┌──────────────────────────────────────────────────────────┐
│  Layer 1: 导航与交互控制层（Liquid Glass）                  │
│  - 顶部 UITabBarController（系统原生 Liquid Glass）         │
│  - UISegmentedControl（系统原生 Liquid Glass）              │
│  - BLButton：.glass（次操作）/ .prominentGlass（主 CTA）    │
│  - BLControlCollectionViewCell：                          │
│      • .sidebarRow：静息透明 / 选中浅底 / 焦点 Liquid Glass │
│      • .controlTile：静息浅底板 / 焦点 Liquid Glass         │
│      • .overlayRow（视频之上）：静息压暗底板 / 焦点 Liquid Glass│
├──────────────────────────────────────────────────────────┤
│  Layer 2: 浮层面板框架（无玻璃叠玻璃）                       │
│  - AccountSwitcher 弹窗 / LiveDanmuHistory 侧滑抽屉         │
│  - 使用系统暗色模糊背景材质，内部焦点控件再使用 Liquid Glass  │
│    或清晰高亮，绝不在玻璃容器内叠第二层玻璃                   │
├──────────────────────────────────────────────────────────┤
│  Layer 3: 内容展示层（纯净无玻璃）                           │
│  - FeedCollectionViewCell / RelatedVideoCell：16:9 纯净封面 │
│    + 柔和底部渐变 scrim（仅在有角标/数据时）+ 焦点抬升阴影    │
│  - ReplyCell / NoteDetailView：纯净内容卡片底板 + 焦点抬升  │
│  - FeedFlow 信息条 / Debug 面板：暗色压暗 scrim，保持清晰   │
└──────────────────────────────────────────────────────────┘
```

### 2. 核心模块职责与接口

#### A. 统一主题与设计令牌：`BilibiliLive/Component/View/BLTheme.swift`
采用纯 Swift 命名空间 `enum BLTheme`（`@MainActor` 或值类型常量，无状态单例复杂度）：

- **`BLTheme.Color`**：
  - 文本：`primaryText`（`.label`）、`secondaryText`（`.secondaryLabel`）、`tertiaryText`（`.tertiaryLabel`）、`onMediaText`（`.white`）、`onMediaSecondaryText`（`white 82%`）
  - 品牌与语义：`accent`（`.bilipink`）、`accentSecondary`（`.biliblue`）、`destructive`（`.systemRed`）、`superChatTint` / `superChatBadgeBg`
  - 表面与遮罩：`controlSurface`（`label 10%`）、`selectedSidebarSurface`（`label 15%`）、`contentCardSurface`（`label 10%` 暗色下沉静底板）、`contentCardFocusedSurface`（`label 18%`）、`scrim`（`black 70%`）、`modalBackdrop`（`black 58%`）、`divider`（`label 18%`）、`qrCardBackground`（`.white`）
  - 材质工厂：
    - `BLTheme.Material.makeFocusGlassEffect() -> UIGlassEffect`：创建 `UIGlassEffect(style: .regular)`，适配 `UIAccessibility.isDarkerSystemColorsEnabled`（开启增强对比度时提高亮色玻璃不透明度确保字色清晰）。
    - `BLTheme.Material.makePanelBlurEffect() -> UIBlurEffect`：统一浮层抽屉/弹窗的暗色背景模糊材质。
- **`BLTheme.Typography`**：
  - 统一通过 `UIFontMetrics` 生成可随 tvOS「更大字体」缩放的系统字体，避免 `HelveticaNeue` 与细体（最低 `.regular` / `.medium`）：
    - `pageTitle`（48pt semibold，`.title1`）
    - `sectionTitle`（36pt semibold，`.title3`）
    - `sidebarTitle`（32pt regular / selected semibold，`.headline`）
    - `cardTitleLarge`（34pt semibold）、`cardTitle`（30pt semibold）、`cardTitleCompact`（28pt semibold）
    - `body`（29pt regular，`.body`）、`bodyMedium`（29pt medium，`.body`）
    - `subtitle`（26pt medium，`.callout`）
    - `caption`（24pt medium，`.footnote`）、`captionMono`（24pt monospacedDigit medium）
    - `overlay`（21pt semibold monospacedDigit）、`badge`（20pt semibold）
  - 辅助方法：`BLTheme.Typography.apply(_:to:)` 自动开启 `adjustsFontForContentSizeCategory = true`。
- **`BLTheme.Radius`**：
  - `mediaCard = 16`（所有 16:9 封面）
  - `contentCard = 20`（评论卡片、简介卡片、二维码白底卡）
  - `control = 22`（侧栏行、设置行、选集按钮、操作卡片）
  - `overlay = 24`（视频浮层信息卡、Debug 浮层）
  - `panel = 36`（模态弹窗容器）
  - `badge = 10`（角标）
- **`BLTheme.Spacing` & `BLTheme.Layout`**：
  - 安全区与页面节奏：`screenHorizontal = 80`、`sectionGap = 44`、`sectionHeaderBottom = 20`、`gridColumnGap = 40`、`gridRowGap = 44`、`compactGridColumnGap = 32`、`compactGridRowGap = 36`
  - 统一侧边栏：`sidebarWidth = 420`、`sidebarRowHeight = 72`、`sidebarRowSpacing = 12`、`sidebarContentGap = 32`
  - 统一布局工厂：`BLTheme.Layout.makeSidebarLayout()` 供 `CategoryViewController`、`FollowsViewController`、`PersonalViewController` 共享，彻底消除三套侧栏实现。
- **`BLTheme.Focus`**：
  - 统一缩放比例：`rowScale = 1.04`、`tileScale = 1.06`、`cardScale = 1.08`
  - 统一焦点阴影：`shadowOffset = (0, 18)`、`shadowOpacity = 0.28`、`shadowRadius = 22`

#### B. 基础控件升级（`BilibiliLive/Component/View/`）
1. **`BLButton.swift`**：
   - 增加 `enum Style { case glass, prominentGlass, clearGlass }`，提供 `style` 属性（默认 `.glass`）。
   - `BLButton` 默认标题字号对齐 `BLTheme.Typography.bodyMedium`（29pt），支持 `UIFontMetrics`；`BLCustomButton` 保持视频详情页紧凑图文比例（图标 30pt medium + 标题 24pt medium），`cornerStyle = .large`。
2. **`BLControlCollectionViewCell.swift`**：
   - 增加 `enum SurfaceRole { case sidebarRow, controlTile, overlayRow }`，默认 `.controlTile`。
   - 统一使用 `BLTheme.Radius.control` 与 `BLTheme.Material.makeFocusGlassEffect()`；响应 `UIAccessibility.isDarkerSystemColorsEnabled`；`.sidebarRow` 在非焦点态区分选中（`selectedSidebarSurface`）与未选中（`.clear`），与 Apple TV 侧边栏一致。
3. **`BLMotionCollectionViewCell.swift`**：
   - 接入 `BLTheme.Focus` 参数（默认 `cardScale = 1.08` 与阴影参数），保留减弱动态效果时的焦点阴影。
4. **`BLSettingLineCollectionViewCell.swift` & `BLTextOnlyCollectionViewCell.swift`**：
   - `BLSettingLineCollectionViewCell` 设为 `surfaceRole = .sidebarRow`、`scaleFactor = BLTheme.Focus.rowScale`，复用 `BLTheme.Layout.makeSidebarLayout()`，字体接入 `BLTheme.Typography.sidebarTitle`（选中 `.semibold`）。
   - `BLTextOnlyCollectionViewCell` 接入 `BLTheme.Typography.subtitle` 与 `BLTheme.Focus.tileScale`，补充 `isAccessibilityElement` 与 `accessibilityLabel`。
5. **`BLOverlayView.swift`**：
   - 3 段平滑底部渐变遮罩，修复 SF Symbol `pointSize` 匹配 `fontSize`（消除 10pt 放大模糊），角标改用 `BLTheme.Color.accent`、`BLTheme.Radius.badge`、`BLTheme.Typography.badge`。
6. **`ReplyCell.swift` + `ReplyCell.xib`**：
   - 将 `ReplyCell` 改为继承 `BLMotionCollectionViewCell`（纯净内容卡片，无 Liquid Glass，移除脆弱的 `BLCardView` 私有子视图圆角 hack），使用 `BLTheme.Color.contentCardSurface`、`BLTheme.Radius.contentCard`、清晰左对齐正文排版与头像圆角。

#### C. 列表与通用容器统一（`Component/Feed/` & `Component/`）
1. **`FeedCollectionViewCell.swift`**：
   - 封面圆角 `BLTheme.Radius.mediaCard`（continuous）；副标题改用 `BLTheme.Color.secondaryText` 与 `.byTruncatingTail`（移除 `minimumScaleFactor = 0.1`）；升级 `.sideBar` 与 `.normal` 字号满足 10-foot 阅读；补充完整 `accessibilityLabel`。
2. **`FeedCollectionViewController.swift` & `TitleSupplementaryView.swift` & `UpSpaceTitleSupplementaryView.swift`**：
   - 使用统一的 `section.contentInsets`（全屏水平 `80pt`，侧栏右侧内容左 `32pt` / 右 `80pt`）与 `group.interItemSpacing` / `section.interGroupSpacing`，所有 Header（`TitleSupplementaryView`、`UpSpaceTitleSupplementaryView`、`ToViewHeaderSupplementaryView`）左边缘与首列封面严格对齐。
   - 清理 `UpSpaceTitleSupplementaryView` 的硬编码尺寸与估算高度偏差（`estimatedHeight: 150`）。
3. **`CategoryViewController.swift`、`FollowsViewController.swift`、`SegmentViewController.swift`**：
   - 统一侧栏宽度 `BLTheme.Layout.sidebarWidth`（420）、安全区对齐、行高与间距；`SegmentViewController` 统一顶部与内容区留白，移除 `FollowBangumiViewController` 的局部 `contentInset` hack。

#### D. 核心页面收敛（`Component/Video/`、`Module/`、`LoginViewController`）
1. **`VideoDetailViewController.swift` & `Main.storyboard` & `ReplyDetailViewController.swift`**：
   - 背景图改为 `.scaleAspectFill`，封面图 `.scaleAspectFill` + `BLTheme.Radius.mediaCard`；`playButton` 升级为 `.prominentGlass`；元数据区移除 `HelveticaNeue` 并统一为 `BLTheme.Typography.caption` + `secondaryText`。
   - `RelatedVideoCell` 修复宽高比为 `16:9`，圆角与字体对齐 `FeedCollectionViewCell`，补充 `accessibilityLabel`。
   - `NoteDetailView` 升级为柔和焦点内容区（静息清晰、焦点平滑高亮抬升，遵循减弱动态效果）；`ContentDetailViewController` 配置清晰的 `BLTheme.Typography.body` 阅读排版与安全区边距。
   - `ReplyDetailViewController` 修复 `replyCollectionView` 宽高冲突约束，统一标题、正文与回复卡片间距。
2. **`PersonalViewController.swift`、`SettingsViewController.swift`、`AccountSwitcherViewController.swift`、`TabBarCustomizationViewController.swift`、`FollowUpsViewController.swift`、`SearchResultViewController.swift`、`ToViewViewController.swift`、`UpSpaceViewController.swift`**：
   - `PersonalViewController` 左侧菜单改用 `BLTheme.Layout.makeSidebarLayout()`，头像账号按钮与侧栏同宽对齐；`EmptyViewController` 统一空状态排版与语义色。
   - `SettingsViewController` 为 `SettingsSwitchCell` 显式配置 `BLTheme.Typography.bodyMedium` / `subtitle`、统一内边距（24pt）、补充 `accessibilityLabel`/`accessibilityValue`，`SettingsHeaderView` 统一为 `BLTheme.Typography.caption`。
   - `AccountSwitcherViewController` 使用 `BLTheme.Material.makePanelBlurEffect()`、`BLTheme.Radius.panel`、`BLButton`、语义色和无障碍标签。
   - `TabBarCustomizationViewController` 统一边距、分区标题与瓷砖尺寸（`220x132`），复用统一字体与语义色。
   - `FollowUpsViewController` 修复 `UpCell` 20pt 过小描述字号（升至 `24pt`）与非对称网格边距。
   - `SearchResultViewController` 移除 `bottom: -60` 负间距 hack，统一横向与网格分区间距和标题对齐。
3. **`LoginViewController.swift`、`FeedFlowBrowserViewController.swift`、`FeedFlowListCell.swift`、`LiveDanmuHistoryPlugin.swift`、`VideoPlayerActionInfoViewController.swift`、`VideoPlayerDiscoveryInfoViewController.swift`、`DebugPlugin.swift`**：
   - `LoginViewController`：二维码包裹在 `BLTheme.Color.qrCardBackground` 白底留白圆角卡中提升扫码率；重新生成按钮使用 `BLButton`（`.prominentGlass`）；修正提示文案编号格式并统一间距与字体。
   - `FeedFlowBrowserViewController` & `FeedFlowListCell`：使用 `BLTheme.Color.scrim`、`BLTheme.Radius`、`BLTheme.Typography`，对齐标题与列表左边缘，`FeedFlowListCell` 设为 `surfaceRole = .overlayRow`。
   - `LiveDanmuHistoryPlugin`：抽屉使用 `BLTheme.Material.makePanelBlurEffect()`，消息行接入统一语义色、SC 徽章样式与焦点反馈。
   - 播放器信息面板与 `DebugPlugin`：统一语义色、无障碍标签、圆角及安全区边距。

## Error Handling & Compatibility

- **最低系统版本**：项目部署目标为 `tvOS 26.0`，直接使用原生 `UIGlassEffect`、`UIButton.Configuration.glass()/prominentGlass()` 与 `UICornerConfiguration`，无需引入旧版本兼容分支。
- **动态外观与无障碍**：所有文本色与表面色均使用动态语义色，自动兼容深色/浅色模式；响应 `UIAccessibility.isReduceMotionEnabled`、`UIAccessibility.isDarkerSystemColorsEnabled` 与 `UIContentSizeCategory`。
- **资源兼容**：保留 `Assets.xcassets` 中现有 `titleColor`、`bgColor` 防止未修改的 XIB/Storyboard 引用崩溃，但在代码与 `Main.storyboard` 中全部迁移至 `BLTheme` 与系统语义色。
- **焦点安全**：所有容器与集合视图变更严格保留现有 `preferredFocusEnvironments`、`UIFocusGuide`、焦点记忆和自动切换防抖逻辑（`MenuSwitchDelay`）。

## Verification Strategy

1. **单元测试**：在 `Tests/CoreTests.swift` 中为新增的非 UIKit 纯逻辑（如有布局比例/尺寸计算纯函数）补充断言，运行 `bash Tests/run.sh` 确认全量通过。
2. **模拟器完整编译**：运行 `fastlane build_simulator`（`tvOS Simulator, Apple TV`）验证全工程 Swift 源码、Storyboard、XIB 零报错编译，同时关注 `BuildTools` 的 SwiftFormat 格式化结果。
3. **代码与 Diff 审查**：逐文件检查是否残留旧硬编码色值（`titleColor`、`bgColor`、`HelveticaNeue`、`BLCardView`）、玻璃叠加或约束冲突，核对无障碍标签与减弱动态效果分支。

## Non-Goals

- 不改变任何 B 站接口协议、播放内核、弹幕引擎、账号存储或业务路由逻辑。
- 不引入第三方 UI/主题框架，不添加用户自定义换肤/多配色切换开关。
- 不改动 `UITabBarController` 与 `AVPlayerViewController` 的系统原生交互行为。

## Success Criteria

1. 存在单一设计系统入口 `BLTheme`，覆盖色彩、材质、字体、圆角、间距、侧栏布局与焦点参数。
2. 全应用严格遵守「Liquid Glass 仅用于导航与交互控制层，内容展示层保持纯净清晰」，无玻璃叠玻璃。
3. 所有侧边栏页面（个人中心、关注、排行榜、收藏、直播）宽度、行高、间距、选中/焦点视觉完全一致。
4. 所有视频网格、分区标题与详情推荐卡片对齐 TV 安全区，封面统一 16:9 与连续圆角，主副标题层级清晰。
5. `bash Tests/run.sh` 与 `fastlane build_simulator` 均通过，无新增编译错误或未处理回归。
