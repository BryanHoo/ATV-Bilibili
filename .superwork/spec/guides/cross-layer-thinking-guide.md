# 跨层契约

- 请求变更从 `BilibiliLive/Request/` 追踪到页面。沿用对应接口的签名和登录态处理，区分空结果、网络错误和登录失效。日志不得包含令牌或 Cookie。
- 列表变更核对 `PlayableData` 的 aid、cid 与详情页选中分 P 是否一致，检查分页追加时的重复项。
- 播放变更检查 `Component/Video/PlayInfoResolver.swift` 解析出的媒体地址及 `Component/Player/BilibiliVideoResourceLoaderDelegate.swift` 对 DASH 分段的处理。验证拖动进度和切换清晰度后的续播。
