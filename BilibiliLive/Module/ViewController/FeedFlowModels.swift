//
//  FeedFlowModels.swift
//  BilibiliLive
//

import Foundation

struct FeedFlowItem: Hashable {
    let identityKey: String
    let aid: Int
    let cid: Int?
    let epid: Int?
    let seasonId: Int?
    let subType: Int?
    let title: String
    let ownerName: String
    let coverURL: URL?
    let avatarURL: URL?
    let durationText: String
    let viewCountText: String
    let danmakuCountText: String
    let reasonText: String?

    init(aid: Int,
         cid: Int? = nil,
         epid: Int? = nil,
         seasonId: Int? = nil,
         subType: Int? = nil,
         title: String,
         ownerName: String,
         coverURL: URL?,
         avatarURL: URL? = nil,
         durationText: String = "",
         viewCountText: String = "",
         danmakuCountText: String = "",
         reasonText: String? = nil)
    {
        self.aid = aid
        self.cid = cid
        self.epid = epid
        self.seasonId = seasonId
        self.subType = subType
        self.title = title
        self.ownerName = ownerName
        self.coverURL = coverURL
        self.avatarURL = avatarURL
        self.durationText = durationText
        self.viewCountText = viewCountText
        self.danmakuCountText = danmakuCountText
        self.reasonText = reasonText
        identityKey = PlayInfo(aid: aid, epid: epid, seasonId: seasonId).contentIdentity
    }

    var playInfo: PlayInfo {
        PlayInfo(aid: aid,
                 cid: cid,
                 epid: epid,
                 seasonId: seasonId,
                 subType: subType,
                 title: title,
                 ownerName: ownerName,
                 coverURL: coverURL)
    }

    var metaText: String {
        [ownerName, durationText]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var listMetaText: String {
        ownerName.isEmpty ? durationText : ownerName
    }
}

// 刷新时创建新实例，旧请求即使稍后返回也不会写入新列表的游标。
@MainActor
final class FeedFlowPager<Cursor> {
    private var next: Cursor?
    private var seen = Set<String>()

    init(_ first: Cursor) {
        next = first
    }

    func load(targetCount: Int, maxSourcePages: Int, stopOnEmptyPage: Bool = false,
              fetch: @MainActor (Cursor) async throws -> (items: [FeedFlowItem], next: Cursor?)) async throws -> [FeedFlowItem]
    {
        var cursor = next
        var items = [FeedFlowItem]()
        var added = Set<String>()
        var scanned = 0
        // 只暂存本批新增键，避免逐页复制全部历史。失败或取消时保留原游标，重试仍能取回整批。
        while let current = cursor, items.count < targetCount, scanned < maxSourcePages {
            try Task.checkCancellation()
            let page = try await fetch(current)
            try Task.checkCancellation()
            scanned += 1
            let before = items.count
            for item in page.items where !seen.contains(item.identityKey) && added.insert(item.identityKey).inserted {
                items.append(item)
            }
            cursor = stopOnEmptyPage && before == items.count ? nil : page.next
        }
        try Task.checkCancellation()
        next = cursor
        seen.formUnion(added)
        return items
    }
}

@MainActor
protocol FeedFlowDataSource: AnyObject {
    var title: String { get }
    var reloadToken: String { get }
    var autoReloadInterval: TimeInterval? { get }
    var defaultPreviewHintText: String { get }
    var loadingHintText: String { get }
    var emptyStateText: String { get }
    var emptyHintText: String { get }
    var loadFailureText: String { get }
    var initialTargetCount: Int { get }
    var initialMaxSourcePages: Int { get }
    var trailingPrefetchTargetCount: Int { get }
    var trailingMaxSourcePages: Int { get }
    func reset()
    func loadMoreItems(targetCount: Int, maxSourcePages: Int) async throws -> [FeedFlowItem]
}

extension FeedFlowDataSource {
    var autoReloadInterval: TimeInterval? { nil }
    var defaultPreviewHintText: String { "停留后自动预览，按确认键进入视频流" }
    var loadingHintText: String { "正在加载视频..." }
    var emptyStateText: String { "当前视频较少，请稍后重试" }
    var emptyHintText: String { "稍后再试" }
    var loadFailureText: String { "加载失败，请稍后重试" }
    var initialTargetCount: Int { 12 }
    var initialMaxSourcePages: Int { 5 }
    var trailingPrefetchTargetCount: Int { 8 }
    var trailingMaxSourcePages: Int { 3 }
}
