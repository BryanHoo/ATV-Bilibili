# 应用状态机索引

按事件会改变后续操作的条件来识别状态机。表中列出 `BilibiliLive/` 下的源码文件名或类型名，便于用符号搜索定位。同一流程可能跨多个对象，状态名是对实际行为的概括。纯展示字段、一次性解析局部变量、生成代码和系统框架内部状态不单列。已有枚举只表达部分状态时，表中也列出依赖任务、定时器和回调的部分。

## 会话和请求

| 源码入口 | 状态和触发条件 | 回归检查 |
| --- | --- | --- |
| SceneDelegate.startSession | 启动 → 恢复账号 → 登录页或主页，读取失败可重试 | 读取失败保留数据，临近过期触发刷新 |
| AccountStore、AccountManager | 迁移 → 持久化 → 激活，切换、移除或失效后重选账号 | 写失败回滚，登出重启不恢复已移除账号，进度随账号切换 |
| LoginViewController、QRLoginFlow、ApiRequest.verifyLoginQR | 请求码 → 等待 → 验证 → 等待、换码或保存 | 下方的扫码时序 |
| ApiRequest.refreshToken、CookieHandler | 刷新在途 → 应用新凭据或丢弃过时响应 | 切号后旧令牌刷新和旧请求的 -101 都不能影响当前账号 |
| RequestSession.perform | 未注册 → 请求在途 → 完成，注册前后都可取消 | 取消与注册竞争时 continuation 只恢复一次 |
| WebRequest+WbiSign | 标识和签名参数缓存未命中、命中、过期后重取 | 缓存过期及取值失败时检查请求能否结束 |

## 导航、列表和交互

| 源码入口 | 状态和触发条件 | 回归检查 |
| --- | --- | --- |
| BLTabBarViewController、Settings+TabBar、TabBarCustomizationViewController | 浏览 → 编辑 → 移动或跨区 → 恢复焦点，退出保存并重建页面 | 固定页、顺序、焦点和返回顶部 |
| CategoryViewController、SegmentViewController、MenuSwitchDelay、DelayWork | 焦点移动 → 延迟选择或取消 → 替换子页 | 快速跨行、按确认和离开侧栏 |
| BLMotionCollectionViewCell、BLControlCollectionViewCell、FeedCollectionViewCell、BLVideoCoverView | 复用 → 绑定 → 聚焦或失焦 → 再复用 | 图片、选中背景、标题滚动和进度不串卡 |
| StandardVideoCollectionViewController、FeedCollectionViewController | 首页或定时刷新 ↔ 等待分页，触底 → 请求 → 追加、重试或结束 | 刷新等待在途分页，失败不推进页码，空首页清旧内容 |
| FollowsViewController、FollowUpsViewController | 关注列表就绪 → 加载 → 追加或耗尽，侧栏失败显示重试行 | 同页重试、重复 mid、切回全部关注保留位置 |
| FeedFlowPager、FeaturedBrowserViewController、TVRecommendBrowserViewController、FollowsViewController | 游标 → 多页筛选去重 → 提交或放弃整批 | 取消和失败后重试，切换账号或过滤条件后重置 |
| FeedFlowBrowserViewController | 刷新代次、追加任务、焦点预览和预热各自推进，进入全屏或后台后暂停预览 | 快速换焦、退出播放、旧请求晚到 |
| SearchResultViewController | 空词显示热搜或历史，输入后请求建议，防抖后合并视频和直播结果 | 待核实旧关键词慢响应覆盖新结果，以及清空后重输同词 |
| HistoryViewController、WatchProgressStore、ToViewViewController | 历史合并、重看、看完，稍后再看删除或确认清理 | 新旧观看时间乱序，清理中重复点击，失败保留内容 |
| VideoDetailViewController、ReplyDetailViewController | 预览 → 详情、选集和评论，直接起播或返回更新 | 切分集和返回时检查所选 cid、进度和评论 |
| VideoQuickActionMenu、VideoPlayerActionInfoViewController、FavoriteViewController | 读取远端状态 → 选择或提交 → 更新或失败 | 重复点击、取消收藏夹选择、远端晚到覆盖本地操作 |

## 点播、传输和渲染

| 源码入口 | 状态和触发条件 | 回归检查 |
| --- | --- | --- |
| CommonPlayerViewController、CommonPlayerPlugin | 挂载 → 换播放器或条目 → 就绪、播放、暂停、停滞、结束或失败 → 清理 | 画中画恢复、控制条显隐和真正退出分开检查，旧观察者应移除 |
| VideoPlayerViewController、VideoPlayerViewModel | 加载代次 → 安装插件 → 起播、当前项重试或停止 | 切片和退出后旧加载失效，重试额度按条目计算。播放中回桌面再返回能从原位置续播，手动暂停、画中画和短暂失焦不触发重载 |
| VideoSequenceProvider、VideoPlayListPlugin | 当前项 ↔ 临时选集，前后移动、末尾补页、重播 | 补页期间手选优先，去重后当前位置正确 |
| PlayContextCache、PlayerMediaWarmup | 缺失 → 共享在途任务 → 可用 → 取用或淘汰 | 预览和正片、并发预热、取消后重新请求 |
| BVideoPlayPlugin | 加载 → 播放或等待 → 探测、换源、恢复或失败 → 清理 | 换源、切画质和故障重试保留本次进度，区分主动暂停和卡顿，结束后不能自动恢复播放 |
| BVideoQualityPlugin、SpeedChangerPlugin | 自动跟随 ↔ 手选锁定，播放器变化后重新应用速率 | 访问日志晚到、切清晰度后速率和位置 |
| SponsorSkipPlugin、BVideoClipsPlugin、VideoPlayerInfoTabsPlugin、BVideoInfoPlugin、DebugPlugin | 等待元数据或播放器 → 安装观察、菜单和定时器 → 切片清理 | 跳过提示、章节、作者列表和调试刷新不跨片残留 |
| BilibiliVideoResourceLoaderDelegate | 构造主列表 → 资源请求登记 → 代理或直接交付 → 完成或取消 | 默认音轨和字幕、重复请求、撤销时避免二次完成 |
| MediaRangeDownloader | 主机候选 → 取样和分块 → 乱序暂存 → 顺序交付，失败隔离或降级 | 慢源、冲突和边界范围，采样限制见 [验证记录](Verification.md) |
| MediaDownloadBudget、MediaBytePipe | 配额等待 → 获得 → 归还，字节管道空、可读、满、关闭或失败 | 双重归还、取消等待、阻塞读写被唤醒 |
| VideoDanmuProvider、DanmuViewPlugin、DanmakuView | 分段预载 → 按时间发射，跳转重定位、暂停、隐藏和停止 | 快进回退、分段边界、屏蔽与复用 |
| MaskViewPugin、BMaskProvider、VMaskProvider | 下载和窗口解码或逐帧处理 → 显示 → 重置 | 跳转、画幅变化、过期帧和关闭蒙版 |

## 直播和投屏

| 源码入口 | 状态和触发条件 | 回归检查 |
| --- | --- | --- |
| LivePlayerViewModel、LiveLineQueue、LineCandidatePlugin、URLPlayPlugin | 房间解析 → 取线路 → 播放 → 失败切线 → 耗尽后延迟重取或报错 | 手选取消自动重试，旧刷新不能覆盖手选 |
| LiveDanMuProvider、LiveWSHeader | 获取服务 → 连接和进房 → 心跳、收包、去重 → 停止 | 截断包、压缩包、退出时心跳停止 |
| LiveDanmuHistoryStore、LiveDanmuHistoryPlugin | 按场次恢复 → 合并远端及实时消息 → 裁剪和延迟保存，面板展开或关闭 | 场次隔离、重复消息和连续关闭 |
| BiliBiliUpnpDMR、NVASocket、NVASession | 服务启动 → 广播发现 → 建立会话 → 命令和心跳 → 断开 | 多连接、重复启动及关闭后的定时器 |
| BUpnpPlugin | 绑定播放器 → 远程暂停、继续或定位 → 结束或停止 | 状态回传、进度观察者随播放器清理 |

## 扫码时序和验证入口

- 同时发起 A、B 两次请求，先返回 B 再返回 A。只展示 B，A 的验证结果不能触发 Cookie 写入、保存账号或再次换码。
- 每四秒尝试轮询一次，上一请求未完成时跳过。等待或网络失败允许下一次验证，服务端过期立即换码。每轮保留原有的 201 次验证上限。
- 验证通过后只提交一次，保存期间不接受换码。保存失败沿用账号回滚和重试提示。离开页面停止计时并丢弃未完成的取码和验证结果，已经开始的账号保存由 AccountManager 完成。

运行 `bash Tests/run.sh`。其中 `testQRLogin` 检查扫码状态转换，`testAccounts` 检查账号存储，`checkPagination` 和 `checkSequences` 检查分页和选集，下载和直播用例见 [CoreTests.swift](CoreTests.swift) 与 [Properties.swift](Properties.swift)。表中回归检查包括手工场景，未全部自动化。实际扫码、遥控器焦点、画中画、直播和投屏需要在 tvOS 上另验。
