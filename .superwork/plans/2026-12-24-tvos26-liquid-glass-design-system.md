# tvOS 26 Liquid Glass 统一主题样式实施计划

**Goal:** 建立以 tvOS 26 Liquid Glass 与 Apple HIG — Materials 为核心的统一设计系统 `BLTheme`，在全项目统一语义色、材质分层、排版、圆角、间距、侧边栏与网格布局，并确保 Liquid Glass 仅作用于导航及交互控制层而保持内容清晰。

**Suggested Spec Reads:**

- `.superwork/prd/2026-12-24-tvos26-liquid-glass-design-system.md` — 本次主题统一的设计方案与边界
- `.superwork/spec/shared/directory-structure.md` — 确认 `Component/View/`、`Component/Feed/` 与 `Module/` 职责边界
- `.superwork/spec/shared/quality-guidelines.md` — 确认模拟器编译与界面焦点/无障碍验证标准
- `.superwork/spec/guides/code-reuse-thinking-guide.md` — 确认组件复用与播放插件约定
- `.superwork/spec/guides/cross-platform-thinking-guide.md` — 确认 `fastlane build_simulator` 与 SwiftFormat 构建流程
- `.agent/skills/tvos-design-guidelines/SKILL.md` — 确认 tvOS 10-foot 排版、安全区、焦点和无障碍规则

**Architecture:** 在 `BilibiliLive/Component/View/BLTheme.swift` 提供单一原生设计系统命名空间，按「导航与控制层（Liquid Glass）」「浮层容器（暗色模糊，无玻璃叠加）」「内容展示层（纯净卡片与渐变遮罩，无玻璃）」三层规范重构基础控件，再自底向上收敛列表容器、视频详情、个人设置与浮层页面。

**Tech Stack:** Swift 5.0+, UIKit (tvOS 26.0+ `UIGlassEffect` / `UIButton.Configuration` / `UICornerConfiguration` / `UIFontMetrics`), SnapKit, Kingfisher, Fastlane (`fastlane build_simulator`).

## Global Constraints

- 最低目标系统为 `tvOS 26.0`，原生优先，不引入新第三方依赖。
- 严格遵循 Apple HIG — Materials：Liquid Glass 仅用于导航及交互控制层；内容卡片（视频封面、简介、评论）与视频画面信息遮罩不使用 Liquid Glass，且禁止玻璃叠玻璃。
- 字体必须使用系统 SF 字体并通过 `UIFontMetrics` 支持「更大字体」，避免细体与 `HelveticaNeue`；正文及关键信息遵循 10-foot 可读性。
- 保留现有所有焦点引导（`UIFocusGuide`、`preferredFocusEnvironments`、`MenuSwitchDelay`）与业务/网络/播放逻辑，不扩大改动范围。
- 关键逻辑和设计约束须保留清晰的中文注释。

### Task 1: 建立统一主题与设计令牌 `BLTheme`

**Files:**

- Create: `BilibiliLive/Component/View/BLTheme.swift`
- Modify: `BilibiliLive/Extensions/Colors.swift`

**Interfaces:**

- Consumes: `UIKit` (`UIColor`, `UIFont`, `UIFontMetrics`, `UIGlassEffect`, `UIBlurEffect`, `UICollectionViewLayout`, `UIAccessibility`), `UIColor.bilipink`, `UIColor.biliblue`
- Produces: `BLTheme` (`Color`, `Material`, `Typography`, `Radius`, `Spacing`, `Layout`, `Focus`)

**Behavior:**

- 定义全项目统一的语义色板（文本层级、品牌强调色、控制面、侧栏选中态、内容卡片底板、视频遮罩 scrim、分割线、二维码白底）、材质工厂（`makeFocusGlassEffect()` 适配增强对比度、`makePanelBlurEffect()`）、支持 `UIFontMetrics` 的 10-foot 排版层级、圆角梯度、间距与安全区常量、侧边栏标准布局工厂 `BLTheme.Layout.makeSidebarLayout()` 以及焦点缩放/阴影常量。

**Stop Conditions:**

- 若 tvOS 26 SDK 中任意 `UIGlassEffect` / `UICornerConfiguration` API 签名与头文件不符，立即核对 SDK 头文件并调整后再继续。

- [x] **Task Status:** completed

Run: `CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFT_MODULE_CACHE_PATH=/tmp/swift-module-cache TMPDIR=/tmp bash Tests/run.sh`

Expected: 现有核心测试全部通过，且新增 `BLTheme.swift` 语法和接口定义无冲突。

### Task 2: 升级基础交互控件与内容卡片组件

**Files:**

- Modify: `BilibiliLive/Component/View/BLButton.swift`
- Modify: `BilibiliLive/Component/View/BLControlCollectionViewCell.swift`
- Modify: `BilibiliLive/Component/View/BLMotionCollectionViewCell.swift`
- Modify: `BilibiliLive/Component/View/BLSettingLineCollectionViewCell.swift`
- Modify: `BilibiliLive/Component/View/BLTextOnlyCollectionViewCell.swift`
- Modify: `BilibiliLive/Component/View/BLOverlayView.swift`
- Modify: `BilibiliLive/Component/View/ReplyCell.swift`
- Delete: `BilibiliLive/Component/View/ReplyCell.xib`

**Interfaces:**

- Consumes: `BLTheme`
- Produces: `BLButton.Style` (`.glass` / `.prominentGlass` / `.clearGlass`), `BLControlCollectionViewCell.SurfaceRole` (`.sidebarRow` / `.controlTile` / `.overlayRow`), 纯代码实现的 `ReplyCell: BLMotionCollectionViewCell`

**Behavior:**

- `BLButton` 支持 `.glass`、`.prominentGlass`、`.clearGlass` 样式并统一字体与内边距；`BLCustomButton` 统一图标/文字权重与内边距。
- `BLControlCollectionViewCell` 区分 `.sidebarRow`（静息透明、选中浅底、焦点 Liquid Glass）、`.controlTile`（静息控制面、焦点 Liquid Glass）与 `.overlayRow`（视频上压暗底板、焦点 Liquid Glass），使用 `BLTheme.Radius.control` 与 `BLTheme.Material.makeFocusGlassEffect()`。
- `BLMotionCollectionViewCell` 统一接入 `BLTheme.Focus` 缩放与阴影参数，遵守 `isReduceMotionEnabled`。
- `BLSettingLineCollectionViewCell` 使用 `.sidebarRow` 角色和 `BLTheme.Layout.makeSidebarLayout()`；`BLTextOnlyCollectionViewCell` 接入 `BLTheme.Typography.subtitle` 并设置无障碍标签。
- `BLOverlayView` 升级为 3 段平滑底部渐变遮罩，修复 SF Symbol `pointSize` 匹配 `fontSize`，角标使用 `BLTheme.Color.accent` 与 `BLTheme.Typography.badge`。
- `ReplyCell` 重写为继承 `BLMotionCollectionViewCell` 的纯净内容卡片（无 Liquid Glass，移除对 `ReplyCell.xib` 与 `BLCardView` 的依赖）。

**Stop Conditions:**

- 若删除 `ReplyCell.xib` 影响 Storyboard/代码引用，须在 Task 4 同步完成 `Main.storyboard` 与 `VideoDetailViewController` / `ReplyDetailViewController` 的注册更新后再整体验证编译。

- [x] **Task Status:** completed

Run: `grep -rn "ReplyCell.xib\|BLCardView" BilibiliLive/ --include="*.swift"`

Expected: `ReplyCell.swift` 已独立完成纯代码布局，无残留对 `ReplyCell.xib` 的内部依赖。

### Task 3: 统一信息流网格、侧边栏导航与分段容器布局

**Files:**

- Modify: `BilibiliLive/Component/Feed/FeedCollectionViewCell.swift`
- Modify: `BilibiliLive/Component/Feed/FeedCollectionViewController.swift`
- Modify: `BilibiliLive/Component/Feed/TitleSupplementaryView.swift`
- Modify: `BilibiliLive/Component/View/UpSpaceTitleSupplementaryView.swift`
- Modify: `BilibiliLive/Component/CategoryViewController.swift`
- Modify: `BilibiliLive/Component/SegmentViewController.swift`
- Modify: `BilibiliLive/Module/ViewController/FollowsViewController.swift`
- Modify: `BilibiliLive/Module/ViewController/UpSpaceViewController.swift`
- Modify: `BilibiliLive/Module/Personal/FollowBangumiViewController.swift`
- Modify: `BilibiliLive/Module/Personal/ToViewViewController.swift`

**Interfaces:**

- Consumes: `BLTheme`, `BLControlCollectionViewCell`, `BLSettingLineCollectionViewCell`, `BLMotionCollectionViewCell`, `BLOverlayView`
- Produces: 统一 TV 安全区对齐的 `FeedCollectionViewController` 网格、统一侧栏尺寸与间距的 `CategoryViewController` / `FollowsViewController`、`SegmentViewController`

**Behavior:**

- `FeedCollectionViewCell` 封面统一使用 `BLTheme.Radius.mediaCard`（continuous）、主标题 `.label` + 副标题 `.secondaryLabel`（移除 `titleColor` 与 `minimumScaleFactor = 0.1`），提升 `.sideBar` 与 `.normal` 字号至 10-foot 清晰尺寸，并补充完整 `accessibilityLabel`。
- `FeedCollectionViewController` 使用标准 `section.contentInsets` 与 `group.interItemSpacing` / `section.interGroupSpacing` 替代旧的 item 内边距拼接，让全屏网格外边距对齐 TV 安全区，侧栏右侧内容保持统一留白。
- `TitleSupplementaryView`、`UpSpaceTitleSupplementaryView`、`ToViewHeaderSupplementaryView` 全部与首列封面左边缘严格对齐，修复 `UpSpaceViewController` 头部估算高度与 `blockedMessageLabel` 语义色。
- `CategoryViewController` 与 `FollowsViewController` 统一侧栏宽度为 `BLTheme.Layout.sidebarWidth`（420pt）并对齐安全区顶部/左侧及与内容区的间隔 `BLTheme.Layout.sidebarContentGap`；`SegmentViewController` 统一分段控件上下留白并移除 `FollowBangumiViewController` 的临时 `contentInset` 偏移。

**Stop Conditions:**

- 若任意继承 `CategoryViewController` 或使用 `FeedCollectionViewController` 的页面出现安全区双重内缩或焦点无法跨栏移动，需核对 `safeAreaLayoutGuide` 与 `contentInsetsReference` 并即时修正。

- [x] **Task Status:** completed

Run: `grep -rn "titleColor" BilibiliLive/Component/Feed/ BilibiliLive/Component/View/UpSpaceTitleSupplementaryView.swift BilibiliLive/Module/ViewController/UpSpaceViewController.swift`

Expected: 上述文件无残留 `titleColor` 硬编码引用。

### Task 4: 统一视频详情页、评论详情页与简介页样式

**Files:**

- Modify: `BilibiliLive/Component/Video/VideoDetailViewController.swift`
- Modify: `BilibiliLive/Component/Video/ReplyDetailViewController.swift`
- Modify: `BilibiliLive/Base.lproj/Main.storyboard`

**Interfaces:**

- Consumes: `BLTheme`, `BLButton` (`.prominentGlass` / `.glass`), `ReplyCell`, `BLTextOnlyCollectionViewCell`, `BLMotionCollectionViewCell`
- Produces: 统一视觉层级与间距的 `VideoDetailViewController`、`NoteDetailView`、`ContentDetailViewController`、`RelatedVideoCell`、`ReplyDetailViewController`

**Behavior:**

- `VideoDetailViewController` 与 `Main.storyboard`：背景图改 `.scaleAspectFill`，封面图 `.scaleAspectFill` + `BLTheme.Radius.mediaCard`；`playButton` 设为 `.prominentGlass` 作为页面唯一主操作按钮；元数据区统一采用 `BLTheme.Typography.caption` + `secondaryText`（移除 `HelveticaNeue` 与 `titleColor`）；注册纯代码 `ReplyCell.self` 并移除 `Main.storyboard` 内联 `BLCardView` 原型 Cell，同时删除 `BLCardView` 与无用死代码 `DetailLabel`。
- `RelatedVideoCell` 修复封面比例从 `14:9` 到标准 `16:9`，统一圆角、字体、间距与无障碍标签；选集/分页/推荐横向列表统一使用 `BLTheme.Spacing.screenHorizontal` 边距与组间距。
- `NoteDetailView` 升级为纯净内容卡片样式与平滑焦点协调动画（无 Liquid Glass，移除 `bgColor`/`titleColor`）；`ContentDetailViewController` 设置清晰 10-foot 正文字体、语义色与安全区留白。
- `ReplyDetailViewController` 注册 `ReplyCell.self`，修复 `replyCollectionView` 宽高冲突约束，统一标题、正文、图片与回复网格的边距、字号和间距。

**Stop Conditions:**

- 若 `Main.storyboard` 的 IBOutlet / IBAction 连线或约束在编辑后存在断裂风险，须在构建验证中通过 `ibtool`/Xcode 编译完整校验。

- [x] **Task Status:** completed

Run: `grep -rn "HelveticaNeue\|BLCardView\|DetailLabel\|bgColor" BilibiliLive/`

Expected: 仓库内无残留 `HelveticaNeue`、`BLCardView`、`DetailLabel` 或代码中的 `bgColor` 引用。

### Task 5: 统一个人中心、设置、账号切换、Tab 定制、关注 UP 与搜索页

**Files:**

- Modify: `BilibiliLive/Module/Personal/PersonalViewController.swift`
- Modify: `BilibiliLive/Module/Personal/SettingsViewController.swift`
- Modify: `BilibiliLive/Module/Personal/AccountSwitcherViewController.swift`
- Modify: `BilibiliLive/Module/Personal/TabBarCustomizationViewController.swift`
- Modify: `BilibiliLive/Module/Personal/FollowUpsViewController.swift`
- Modify: `BilibiliLive/Module/Personal/SearchResultViewController.swift`

**Interfaces:**

- Consumes: `BLTheme`, `BLButton`, `BLControlCollectionViewCell`, `BLSettingLineCollectionViewCell`, `TitleSupplementaryView`
- Produces: 风格与栅格完全一致的个人中心、设置、账号管理、导航栏自定义、关注 UP 列表与搜索结果页

**Behavior:**

- `PersonalViewController` 左侧菜单改为共享 `BLTheme.Layout.makeSidebarLayout()`，宽度统一为 `BLTheme.Layout.sidebarWidth` 并与 `profileButton` 严格对齐；`EmptyViewController` 统一空状态排版与语义色。
- `SettingsViewController` 的 `SettingsSwitchCell` 显式配置 `BLTheme.Typography.bodyMedium` / `subtitle`、统一内边距（24pt）与无障碍标签/值；`SettingsHeaderView` 统一使用 `BLTheme.Typography.caption` 与标准间距。
- `AccountSwitcherViewController` 容器采用 `BLTheme.Material.makePanelBlurEffect()` 与 `BLTheme.Radius.panel`，关闭按钮使用 `BLButton`，状态徽章与图标使用语义色，Cell 补充无障碍标签。
- `TabBarCustomizationViewController` 统一安全区外边距、提示栏、分区标题与瓷砖尺寸（`220x132`），遵循 `BLTheme`。
- `FollowUpsViewController` 与 `UpCell` 统一为对称 3 列网格、标准间距，描述字号由 20pt 提升至 `BLTheme.Typography.caption`（24pt）并补充无障碍标签。
- `SearchResultViewController` 移除 `bottom: -60` 负间距 hack，统一水平滚动与网格分区的外边距、组间距与分区标题左对齐。

**Stop Conditions:**

- 若 `PersonalViewController` 切换内容页或 `TabBarCustomizationViewController` 拖拽排序的焦点逻辑受到影响，需立即保留原有焦点更新与排序语义。

- [x] **Task Status:** completed

Run: `grep -rn "titleColor\|bgColor" BilibiliLive/Module/Personal/`

Expected: `Module/Personal/` 无残留旧色名硬编码。

### Task 6: 统一登录页、沉浸式浏览、直播弹幕历史与播放器信息/调试浮层

**Files:**

- Modify: `BilibiliLive/LoginViewController.swift`
- Modify: `BilibiliLive/Module/ViewController/FeedFlowBrowserViewController.swift`
- Modify: `BilibiliLive/Module/ViewController/FeedFlowListCell.swift`
- Modify: `BilibiliLive/Module/Live/LiveDanmuHistoryPlugin.swift`
- Modify: `BilibiliLive/Component/Video/Plugins/VideoPlayerActionInfoViewController.swift`
- Modify: `BilibiliLive/Component/Video/Plugins/VideoPlayerDiscoveryInfoViewController.swift`
- Modify: `BilibiliLive/Component/Player/Plugins/DebugPlugin.swift`

**Interfaces:**

- Consumes: `BLTheme`, `BLButton`, `BLControlCollectionViewCell`, `BLOverlayView`, `RelatedVideoCell`
- Produces: 统一风格的登录扫码页、沉浸式视频浏览页、直播弹幕抽屉、播放器互动/发现面板与调试浮层

**Behavior:**

- `LoginViewController`：为二维码包裹 `BLTheme.Color.qrCardBackground` 白底静区圆角卡片（`BLTheme.Radius.contentCard`），刷新按钮改用 `BLButton`（`.prominentGlass`），修正步骤编号并统一字体/分割线/留白。
- `FeedFlowBrowserViewController` 与 `FeedFlowListCell`：统一接入 `BLTheme.Color.scrim`、`BLTheme.Radius`、`BLTheme.Typography`，对齐标题与列表左边缘；`FeedFlowListCell` 使用 `.overlayRow` 角色并提升缩略图统计与元信息字号可读性。
- `LiveDanmuHistoryPlugin`：抽屉改用 `BLTheme.Material.makePanelBlurEffect()`，消息行接入统一语义色、SC 标签与圆角焦点态（避免低对比度纯灰）。
- `VideoPlayerActionInfoViewController`、`VideoPlayerDiscoveryInfoViewController`、`DebugPlugin`：统一语义色、无障碍标签、安全区留白、内边距与 `BLTheme.Radius`。

**Stop Conditions:**

- 若模拟器编译出现任何 Swift 编译器或 Interface Builder 错误、或 `Tests/run.sh` 失败，立即停止修复直至全量通过。

- [x] **Task Status:** completed

Run: `CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFT_MODULE_CACHE_PATH=/tmp/swift-module-cache TMPDIR=/tmp bash Tests/run.sh && fastlane build_simulator`

Expected: 单元测试与 tvOS 模拟器完整构建均成功退出（exit code 0），无残留警告或错误。
