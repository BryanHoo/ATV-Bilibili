# tvOS 组件复用

- 样式与布局令牌统一引用 `BilibiliLive/Component/View/BLTheme.swift`（语义色、Dynamic Type 字体、圆角、间距、侧栏布局与焦点参数），不再硬编码 `titleColor` / `bgColor` / 散落字号。
- 遵循 Apple HIG — Materials：Liquid Glass（`BLButton`、`BLControlCollectionViewCell`）仅用于导航与交互控制层；视频封面、简介、评论等内容展示层继承 `BLMotionCollectionViewCell` 或使用压暗 scrim 保持内容清晰，禁止玻璃叠加。
- 视频列表先检查 `BilibiliLive/Component/Feed/StandardVideoCollectionViewController.swift` 的分页和详情跳转，子类通过 `request(page:)` 提供数据。
- 按钮和卡片优先复用 `Component/View/` 中的 `BLButton`、`BLControlCollectionViewCell` 和 `BLMotionCollectionViewCell`，侧栏页面复用 `BLTheme.Layout.makeSidebarLayout()`，保留遥控器焦点反馈与无障碍标签。
- 播放菜单和覆盖层先查 `Component/Player/Plugins/`。通过 `CommonPlayerPlugin` 接入生命周期，检查切换视频后旧观察者是否仍在响应。
