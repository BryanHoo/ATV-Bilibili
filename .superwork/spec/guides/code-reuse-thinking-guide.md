# tvOS 组件复用

- 视频列表先检查 `BilibiliLive/Component/Feed/StandardVideoCollectionViewController.swift` 的分页和详情跳转，子类通过 `request(page:)` 提供数据。
- 按钮和卡片优先复用 `Component/View/` 中的 `BLButton` 和 `BLMotionCollectionViewCell`，保留遥控器焦点反馈。
- 播放菜单和覆盖层先查 `Component/Player/Plugins/`。通过 `CommonPlayerPlugin` 接入生命周期，检查切换视频后旧观察者是否仍在响应。
