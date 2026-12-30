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
    private var userIDs = Set<Int>()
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
                let added = list.filter { userIDs.insert($0.mid).inserted }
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
            let videos = info.videoFeeds
            Logger.debug("request page\(sourcePage - 1) get count:\(videos.count) next offset:\(info.offset)")
            if !videos.isEmpty || !info.has_more || info.offset == requestedOffset {
                nextSourcePage = sourcePage
                lastOffset = offset
                return videos
            }
        }
        return []
    }

    override func goDetail(with feed: DynamicFeedData) {
        let detailVC = VideoDetailViewController.create(aid: feed.aid, cid: feed.cid, epid: feed.epid, preview: feed)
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

    private var pager = FeedFlowPager((offset: "", page: 1))

    func reset() {
        pager = FeedFlowPager((offset: "", page: 1))
    }

    func loadMoreItems(targetCount: Int, maxSourcePages: Int) async throws -> [FeedFlowItem] {
        try await pager.load(targetCount: targetCount, maxSourcePages: maxSourcePages) { cursor in
            let info = try await WebRequest.requestFollowsFeed(offset: cursor.offset, page: cursor.page)
            let more = info.has_more && info.offset != cursor.offset
            return (info.items.compactMap(\.feedFlowItem), more ? (info.offset, cursor.page + 1) : nil)
        }
    }
}

extension WebRequest {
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

extension DynamicFeedData: PlayableData {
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
}
