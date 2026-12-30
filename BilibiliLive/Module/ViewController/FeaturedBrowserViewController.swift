import Foundation
import UIKit

private extension ApiRequest.FeedResp.Items {
    func toFeaturedFeedFlowItem(durationLimit: FeaturedDurationLimit) -> FeedFlowItem? {
        guard goto == "av", can_play == 1 else { return nil }
        if Settings.featuredContentSafetyFilterEnabled,
           !FeaturedContentSafetyFilter.allows([title, ownerName, desc, top_rcmd_reason, bottom_rcmd_reason])
        {
            return nil
        }

        let aidValue = Int(param) ?? player_args?.aid ?? 0
        let cidValue = player_args?.cid ?? 0
        let durationValue = player_args?.duration ?? 0
        guard aidValue > 0, cidValue > 0, durationValue > 0 else { return nil }
        if let maxDuration = durationLimit.maxDuration, durationValue > maxDuration {
            return nil
        }

        return FeedFlowItem(aid: aidValue,
                            cid: cidValue,
                            title: title,
                            ownerName: ownerName,
                            coverURL: pic,
                            avatarURL: avatar,
                            durationText: cover_right_text ?? TimeInterval(durationValue).timeString(),
                            viewCountText: cover_left_text_1 ?? "",
                            danmakuCountText: cover_left_text_2 ?? "",
                            reasonText: top_rcmd_reason ?? bottom_rcmd_reason)
    }
}

final class FeaturedBrowserViewController: FeedFlowBrowserViewController {
    init() {
        super.init(dataSource: FeaturedFeedFlowDataSource())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class FeaturedFeedFlowDataSource: FeedFlowDataSource {
    let title = "推荐"
    let defaultPreviewHintText = "停留后自动预览，按确认键进入短视频流"
    let loadingHintText = "正在加载沉浸式推荐..."
    let emptyStateText = "当前可播放的短视频较少，请稍后重试"
    let emptyHintText = "可以在设置里调整沉浸式视频时长上限"
    let loadFailureText = "推荐加载失败，请稍后重试"

    var reloadToken: String {
        "\(Settings.featuredDurationLimit.title)-\(Settings.featuredContentSafetyFilterEnabled)"
    }

    private var durationLimit = Settings.featuredDurationLimit
    private var pager = FeedFlowPager(0)

    func reset() {
        durationLimit = Settings.featuredDurationLimit
        pager = FeedFlowPager(0)
    }

    func loadMoreItems(targetCount: Int, maxSourcePages: Int) async throws -> [FeedFlowItem] {
        let limit = durationLimit
        return try await pager.load(targetCount: targetCount, maxSourcePages: maxSourcePages) { index in
            let source = try await ApiRequest.getFeeds(lastIdx: index)
            try Task.checkCancellation()
            // 过滤后为空仍可继续向后找。源为空或游标停滞才表示结束。
            let next = source.last?.idx
            return (source.compactMap { $0.toFeaturedFeedFlowItem(durationLimit: limit) }, next == index ? nil : next)
        }
    }
}
