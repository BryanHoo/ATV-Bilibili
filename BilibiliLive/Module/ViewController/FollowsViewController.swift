//
//  FollowsViewController.swift
//  BilibiliLive
//
//  Created by Etan Chen on 2021/4/4.
//

import Alamofire
import SnapKit
import SwiftyJSON
import UIKit

final class FollowsViewController: UIViewController, BLTabBarContentVCProtocol {
    private let sidebar = UICollectionView(frame: .zero, collectionViewLayout: BLTheme.Layout.makeSidebarLayout())
    private var users = [WebRequest.FollowingUser]()
    private var nextPage: Int? = 1
    private var loading = false
    private var loadFailed = false
    private var selectedRow = IndexPath(item: 0, section: 0)
    private var allFollows: UIViewController?
    private var currentContentViewController: UIViewController?

    private let menuSwitch = MenuSwitchDelay()

    override func viewDidLoad() {
        super.viewDidLoad()
        sidebar.register(BLSettingLineCollectionViewCell.self, forCellWithReuseIdentifier: "cell")
        sidebar.dataSource = self
        sidebar.delegate = self
        view.addSubview(sidebar)
        sidebar.snp.makeConstraints { make in
            make.leading.top.equalTo(view.safeAreaLayoutGuide)
            make.bottom.equalToSuperview()
            make.width.equalTo(BLTheme.Layout.sidebarWidth)
        }
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleLayoutModeDidChange),
                                               name: .followsLayoutModeDidChange,
                                               object: nil)
        showContent(at: selectedRow)
        loadUsers()
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        [currentContentViewController, sidebar].compactMap { $0 }
    }

    func reloadData() {
        (currentContentViewController as? BLTabBarContentVCProtocol)?.reloadData()
        if loadFailed { loadUsers() }
    }

    @objc private func handleLayoutModeDidChange() {
        allFollows = nil
        if selectedRow.item == 0 {
            showContent(at: selectedRow)
        }
    }

    private func showContent(at indexPath: IndexPath) {
        selectedRow = indexPath
        sidebar.selectItem(at: indexPath, animated: false, scrollPosition: [])
        // 保留全部关注的滚动位置和分页游标，单个 UP 主的空间只在选中时创建。
        if indexPath.item == 0 {
            if allFollows == nil {
                allFollows = Settings.followsFeedFlowEnabled ? FollowsFeedFlowViewController() : FollowsGridViewController()
            }
            if let allFollows { transition(to: allFollows) }
        } else {
            let user = users[indexPath.item - 1]
            guard (currentContentViewController as? UpSpaceViewController)?.mid != user.mid else { return }
            let space = UpSpaceViewController()
            space.mid = user.mid
            space.collectionVC.styleOverride = .sideBar
            transition(to: space)
        }
    }

    private func loadUsers() {
        guard let page = nextPage, !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let list = try await WebRequest.requestFollowing(page: page)
                // 关注关系变化可能让相邻页重复，按 mid 去重，失败时保留原页码供重试。
                var known = Set(users.map(\.mid))
                let added = list.filter { known.insert($0.mid).inserted }
                let start = users.count + 1
                users.append(contentsOf: added)
                nextPage = added.isEmpty ? nil : page + 1
                if loadFailed {
                    loadFailed = false
                    reloadSidebar()
                } else if !added.isEmpty {
                    sidebar.insertItems(at: added.indices.map { IndexPath(item: start + $0, section: 0) })
                }
            } catch {
                loadFailed = true
                reloadSidebar()
            }
        }
    }

    private func reloadSidebar() {
        sidebar.reloadData()
        sidebar.selectItem(at: selectedRow, animated: false, scrollPosition: [])
    }

    private func transition(to targetViewController: UIViewController) {
        guard currentContentViewController !== targetViewController else { return }
        let previousViewController = currentContentViewController
        addChild(targetViewController)
        view.addSubview(targetViewController.view)
        targetViewController.view.snp.makeConstraints { make in
            make.leading.equalTo(sidebar.snp.trailing)
            make.top.bottom.trailing.equalToSuperview()
        }
        targetViewController.didMove(toParent: self)
        currentContentViewController = targetViewController

        guard let previousViewController else { return }
        previousViewController.willMove(toParent: nil)
        previousViewController.view.removeFromSuperview()
        previousViewController.removeFromParent()
    }
}

extension FollowsViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        users.count + 1 + (loadFailed ? 1 : 0)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath) as! BLSettingLineCollectionViewCell
        if indexPath.item == 0 {
            cell.configure(title: "全部关注", icon: "heart.text.square")
        } else if indexPath.item > users.count {
            cell.configure(title: "重试加载 UP 主", icon: "arrow.clockwise")
        } else {
            cell.configure(title: users[indexPath.item - 1].uname)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        menuSwitch.cancel()
        if indexPath.item > users.count {
            collectionView.selectItem(at: selectedRow, animated: false, scrollPosition: [])
            loadUsers()
        } else {
            showContent(at: indexPath)
        }
    }

    func collectionView(_ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if let next = context.nextFocusedIndexPath, next.item > 0, next.item + 5 >= users.count, !loadFailed {
            loadUsers()
        }
        menuSwitch.focusChanged(in: collectionView, to: context.nextFocusedIndexPath) { [weak self] next in
            guard let self, next.item <= users.count else { return }
            showContent(at: next)
        }
    }
}

final class FollowsGridViewController: StandardVideoCollectionViewController<DynamicFeedData> {
    var lastOffset = ""
    private var nextSourcePage = 1

    override func setupCollectionView() {
        super.setupCollectionView()
        collectionVC.styleOverride = .sideBar
        collectionVC.pageSize = 1
    }

    override func request(page: Int) async throws -> [DynamicFeedData] {
        // 可能连续跳过多页空动态，整次请求成功后再提交游标。
        var offset = page == 1 ? "" : lastOffset
        var sourcePage = page == 1 ? 1 : nextSourcePage

        for _ in 0..<6 {
            try Task.checkCancellation()
            let requestedOffset = offset
            let info = try await WebRequest.requestFollowsFeed(offset: requestedOffset, page: sourcePage)
            try Task.checkCancellation()
            sourcePage += 1
            offset = info.offset
            Logger.debug("request page\(sourcePage - 1) get count:\(info.videoFeeds.count) next offset:\(info.offset)")
            if !info.videoFeeds.isEmpty || !info.has_more || info.offset == requestedOffset {
                nextSourcePage = sourcePage
                lastOffset = offset
                return info.videoFeeds
            }
        }
        return []
    }

    override func goDetail(with feed: DynamicFeedData) {
        let epid = feed.modules.module_dynamic.major?.pgc?.epid
        let detailVC = VideoDetailViewController.create(aid: feed.aid, cid: feed.cid, epid: epid, preview: feed)
        detailVC.present(from: self)
    }
}

final class FollowsFeedFlowViewController: FeedFlowBrowserViewController {
    init() {
        super.init(dataSource: FollowsFeedFlowDataSource())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class FollowsFeedFlowDataSource: FeedFlowDataSource {
    let title = "关注"
    let defaultPreviewHintText = "停留后自动预览，按确认键进入视频流"
    let loadingHintText = "正在加载关注视频..."
    let emptyStateText = "当前关注区暂无可播放视频"
    let emptyHintText = "可以在设置中关闭关注刷视频模式"
    let loadFailureText = "关注加载失败，请稍后重试"
    let autoReloadInterval: TimeInterval? = 60 * 60

    var reloadToken: String {
        "\(ApiRequest.getToken()?.mid ?? 0)"
    }

    private var lastOffset = ""
    private var nextPage = 1
    private var hasMore = true
    private var seenItemKeys = Set<String>()

    private struct LoadResult {
        let items: [FeedFlowItem]
        let lastOffset: String
        let nextPage: Int
        let hasMore: Bool
        let seenItemKeys: Set<String>
    }

    func reset() {
        lastOffset = ""
        nextPage = 1
        hasMore = true
        seenItemKeys = []
    }

    func refreshFromStart(targetCount: Int, maxSourcePages: Int) async throws -> [FeedFlowItem] {
        let result = try await loadMoreUntilTarget(targetCount: targetCount,
                                                   maxSourcePages: maxSourcePages,
                                                   startingOffset: "",
                                                   startingPage: 1,
                                                   startingHasMore: true,
                                                   seenItemKeys: [])
        commit(result)
        return result.items
    }

    func loadMoreItems(targetCount: Int, maxSourcePages: Int) async throws -> [FeedFlowItem] {
        let result = try await loadMoreUntilTarget(targetCount: targetCount,
                                                   maxSourcePages: maxSourcePages,
                                                   startingOffset: lastOffset,
                                                   startingPage: nextPage,
                                                   startingHasMore: hasMore,
                                                   seenItemKeys: seenItemKeys)
        commit(result)
        return result.items
    }

    private func loadMoreUntilTarget(targetCount: Int,
                                     maxSourcePages: Int,
                                     startingOffset: String,
                                     startingPage: Int,
                                     startingHasMore: Bool,
                                     seenItemKeys: Set<String>) async throws -> LoadResult
    {
        guard startingHasMore else {
            return LoadResult(items: [],
                              lastOffset: startingOffset,
                              nextPage: startingPage,
                              hasMore: false,
                              seenItemKeys: seenItemKeys)
        }

        var pagesScanned = 0
        var accepted = [FeedFlowItem]()
        var resolvedOffset = startingOffset
        var resolvedPage = startingPage
        var resolvedHasMore = startingHasMore
        var resolvedSeenItemKeys = seenItemKeys

        while accepted.count < targetCount, pagesScanned < maxSourcePages, resolvedHasMore {
            try Task.checkCancellation()
            let requestedOffset = resolvedOffset
            let info = try await WebRequest.requestFollowsFeed(offset: resolvedOffset, page: resolvedPage)
            try Task.checkCancellation()
            pagesScanned += 1
            resolvedPage += 1
            resolvedOffset = info.offset
            resolvedHasMore = info.has_more && info.offset != requestedOffset

            let newItems = info.videoFeeds
                .compactMap(\.feedFlowItem)
                .filter { resolvedSeenItemKeys.insert($0.identityKey).inserted }
            accepted.append(contentsOf: newItems)
        }

        try Task.checkCancellation()
        return LoadResult(items: accepted,
                          lastOffset: resolvedOffset,
                          nextPage: resolvedPage,
                          hasMore: resolvedHasMore,
                          seenItemKeys: resolvedSeenItemKeys)
    }

    private func commit(_ result: LoadResult) {
        lastOffset = result.lastOffset
        nextPage = result.nextPage
        hasMore = result.hasMore
        seenItemKeys = result.seenItemKeys
    }
}

extension WebRequest {
    struct DynamicFeedInfo: Codable {
        let items: [DynamicFeedData]
        let offset: String
        let update_num: Int
        let update_baseline: String
        let has_more: Bool

        var videoFeeds: [DynamicFeedData] {
            items.filter { $0.aid != 0 || $0.modules.module_dynamic.major?.pgc?.epid != nil }
        }

        enum CodingKeys: String, CodingKey {
            case items, offset, update_num, update_baseline, has_more
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = try container.decode([DynamicFeedData].self, forKey: .items)
            offset = try container.decode(String.self, forKey: .offset)
            if let intVal = try? container.decode(Int.self, forKey: .update_num) {
                update_num = intVal
            } else if let strVal = try? container.decode(String.self, forKey: .update_num) {
                update_num = Int(strVal) ?? 0
            } else {
                update_num = 0
            }
            update_baseline = try container.decode(String.self, forKey: .update_baseline)
            has_more = try container.decode(Bool.self, forKey: .has_more)
        }
    }

    static func requestFollowsFeed(offset: String, page: Int) async throws -> DynamicFeedInfo {
        var parameters: [String: Any] = ["type": "all", "timezone_offset": "-480", "page": page]
        if let offset = Int(offset) {
            parameters["offset"] = offset
        }
        return try await request(
            url: "https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/all",
            parameters: parameters
        )
    }
}

struct DynamicFeedData: Codable, PlayableData, DisplayData {
    var watchID: WatchID? { WatchID(aid: aid, epid: modules.module_dynamic.major?.pgc?.epid) }

    var aid: Int {
        if let str = modules.module_dynamic.major?.archive?.aid {
            return Int(str) ?? 0
        }
        return 0
    }

    var cid: Int { 0 }

    var title: String {
        modules.module_dynamic.major?.archive?.title ?? modules.module_dynamic.major?.pgc?.title ?? ""
    }

    var ownerName: String {
        modules.module_author.name
    }

    var pic: URL? {
        URL(string: modules.module_dynamic.major?.archive?.cover ?? "") ?? modules.module_dynamic.major?.pgc?.cover
    }

    var avatar: URL? {
        URL(string: modules.module_author.face)
    }

    var date: String? {
        modules.module_author.pub_time
    }

    var overlay: DisplayOverlay? {
        var leftItems = [DisplayOverlay.DisplayOverlayItem]()
        var rightItems = [DisplayOverlay.DisplayOverlayItem]()
        if let stat = modules.module_dynamic.major?.archive?.stat {
            if let play = stat.play {
                leftItems.append(DisplayOverlay.DisplayOverlayItem(icon: "play.rectangle", text: play == "0" ? "-" : "\(play)"))
            }
            if let danmaku = stat.danmaku {
                leftItems.append(DisplayOverlay.DisplayOverlayItem(icon: "list.bullet.rectangle", text: danmaku == "0" ? "-" : "\(danmaku)"))
            }
        }
        if let durationText = modules.module_dynamic.major?.archive?.duration_text {
            rightItems.append(DisplayOverlay.DisplayOverlayItem(icon: nil, text: durationText))
        }
        return DisplayOverlay(leftItems: leftItems, rightItems: rightItems)
    }

    var feedFlowItem: FeedFlowItem? {
        if aid > 0 {
            return FeedFlowItem(aid: aid,
                                title: title,
                                ownerName: ownerName,
                                coverURL: pic,
                                avatarURL: avatar,
                                durationText: modules.module_dynamic.major?.archive?.duration_text ?? "",
                                viewCountText: modules.module_dynamic.major?.archive?.stat?.play ?? "",
                                danmakuCountText: modules.module_dynamic.major?.archive?.stat?.danmaku ?? "",
                                reasonText: date)
        }

        if let epid = modules.module_dynamic.major?.pgc?.epid, epid > 0 {
            return FeedFlowItem(aid: 0,
                                epid: epid,
                                title: title,
                                ownerName: ownerName,
                                coverURL: pic,
                                avatarURL: avatar,
                                durationText: "",
                                reasonText: date)
        }

        return nil
    }

    let type: String
    let basic: Basic
    let modules: Modules
    let id_str: String

    struct Basic: Codable, Hashable {
        let comment_id_str: String
        let comment_type: Int
    }

    struct Modules: Codable, Hashable {
        let module_author: ModuleAuthor
        let module_dynamic: ModuleDynamic

        struct ModuleAuthor: Codable, Hashable {
            let face: String
            let mid: Int
            let name: String
            let pub_time: String
        }

        struct ModuleDynamic: Codable, Hashable {
            let major: Major?

            struct Major: Codable, Hashable {
                let archive: Archive?
                let pgc: Pgc?

                struct Archive: Codable, Hashable {
                    let aid: String?
                    let cover: String?
                    let desc: String?
                    let title: String?
                    let duration_text: String?
                    let stat: Stat?

                    struct Stat: Codable, Hashable {
                        let danmaku: String?
                        let play: String?
                    }
                }

                struct Pgc: Codable, Hashable {
                    let epid: Int?
                    let title: String?
                    let cover: URL?
                    let jump_url: URL?

                    enum CodingKeys: String, CodingKey {
                        case epid, title, cover, jump_url
                    }

                    init(from decoder: Decoder) throws {
                        let container = try decoder.container(keyedBy: CodingKeys.self)
                        if let intVal = try? container.decodeIfPresent(Int.self, forKey: .epid) {
                            epid = intVal
                        } else if let strVal = try? container.decodeIfPresent(String.self, forKey: .epid) {
                            epid = Int(strVal)
                        } else {
                            epid = nil
                        }
                        title = try container.decodeIfPresent(String.self, forKey: .title)
                        cover = try container.decodeIfPresent(URL.self, forKey: .cover)
                        jump_url = try container.decodeIfPresent(URL.self, forKey: .jump_url)
                    }
                }
            }
        }
    }
}
