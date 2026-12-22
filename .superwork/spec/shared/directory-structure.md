# 目录分工

应用源码位于 `BilibiliLive/`。

| 路径 | 职责 |
| --- | --- |
| `AppDelegate.swift`、`AccountManager.swift` | 启动路由与账号状态 |
| `Module/` | 页面和业务流程。标签页由 `Tabbar/TabBarPageFactory.swift` 创建 |
| `Component/Feed/`、`Component/View/` | 列表、卡片与焦点控件 |
| `Component/Video/`、`Component/Player/` | 点播业务、播放器、资源加载和插件 |
| `Request/` | 接口、签名、会话和弹幕协议模型 |
| `Vendor/` | 随项目维护的第三方源码 |

根目录下的 `BuildTools/` 独立管理格式化依赖。Fastlane 构建入口位于 `fastlane/Fastfile`。
