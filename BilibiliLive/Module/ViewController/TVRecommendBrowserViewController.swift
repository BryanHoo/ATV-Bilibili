//
//  TVRecommendBrowserViewController.swift
//  BilibiliLive
//
//  Created by OpenAI on 2026/4/9.
//

import Foundation
import UIKit

private extension WebTopFeedRecommendResponse.Item {
    func toTVRecommendItem() -> FeedFlowItem? {
        guard goto == "av" else { return nil }
        guard let aid = id, aid > 0 else { return nil }
        guard let cid, cid > 0 else { return nil }
        guard let title, !title.isEmpty else { return nil }

        let durationValue = duration ?? 0
        let coverURL = pic.flatMap(URL.init(string:))?.addSchemeIfNeed()
        let reasonContent = rcmd_reason?.content?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let avatarURL = owner?.face.flatMap(URL.init(string:))?.addSchemeIfNeed()

        return FeedFlowItem(aid: aid,
                            cid: cid,
                            title: title,
                            ownerName: owner?.name ?? "",
                            coverURL: coverURL,
                            avatarURL: avatarURL,
                            durationText: durationValue > 0 ? TimeInterval(durationValue).timeString() : "",
                            viewCountText: (stat?.view ?? 0).numberString(),
                            danmakuCountText: (stat?.danmaku ?? 0).numberString(),
                            reasonText: reasonContent?.isEmpty == false ? reasonContent : nil)
    }
}

final class TVRecommendBrowserViewController: FeedFlowBrowserViewController {
    init() {
        super.init(dataSource: TVRecommendFeedFlowDataSource())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class TVRecommendFeedFlowDataSource: FeedFlowDataSource {
    private var pager = FeedFlowPager(1)

    let title = "TV推荐"
    let defaultPreviewHintText = "停留后自动预览，按确认键进入推荐视频流"
    let loadingHintText = "正在加载推荐视频..."
    let emptyStateText = "当前暂无可展示的推荐视频"
    let emptyHintText = "稍后再试或切换账号刷新推荐内容"
    let loadFailureText = "推荐视频加载失败，请稍后重试"

    var reloadToken: String {
        "tv-web-\(currentAccountMID)"
    }

    private var currentAccountMID: Int { ApiRequest.getToken()?.mid ?? 0 }

    func reset() {
        pager = FeedFlowPager(1)
    }

    func loadMoreItems(targetCount: Int, maxSourcePages: Int) async throws -> [FeedFlowItem] {
        let account = currentAccountMID
        return try await pager.load(targetCount: targetCount, maxSourcePages: maxSourcePages, stopOnEmptyPage: true) { page in
            let response = try await WebRequest.requestTopFeedRecommend(pageIndex: page)
            guard currentAccountMID == account else { throw CancellationError() }
            return (response.item.compactMap { $0.toTVRecommendItem() }, page + 1)
        }
    }
}
