import Foundation

struct PlayContextKey: Hashable {
    let aid: Int
    let cid: Int
    let epid: Int
    let seasonId: Int
}

struct PlayInfo: Hashable {
    var aid: Int
    var cid: Int? = 0
    var epid: Int? = 0 // 港澳台解锁需要
    var seasonId: Int? = 0 // 番剧 season_id
    var ctime: Int? = 0
    var subType: Int? = nil // 0: 普通视频 1：番剧 2：电影 3：纪录片 4：国创 5：电视剧 7：综艺
    var lastPlayCid: Int?
    var playTimeInSecond: Int?
    var title: String?
    var ownerName: String?
    var coverURL: URL?

    var isCidVaild: Bool {
        return cid ?? 0 > 0
    }

    var isBangumi: Bool {
        return epid ?? 0 > 0 || seasonId ?? 0 > 0
    }

    var sequenceKey: String {
        "\(aid)-\(cid ?? 0)-\(epid ?? 0)-\(seasonId ?? 0)"
    }

    var contentIdentity: String {
        if let epid, epid > 0 { return "epid-\(epid)" }
        if let seasonId, seasonId > 0 { return "season-\(seasonId)" }
        return "aid-\(aid)"
    }

    var contextKey: PlayContextKey {
        PlayContextKey(aid: aid,
                       cid: cid ?? 0,
                       epid: epid ?? 0,
                       seasonId: seasonId ?? 0)
    }
}

@MainActor
final class VideoSequenceProvider {
    private(set) var playSeq: [PlayInfo]
    private(set) var currentIndex: Int
    private(set) var temporaryOverrides = [PlayInfo]()
    private let preloadThreshold: Int
    private var sequenceKeys = Set<PlayContextKey>()
    var onNeedMore: (@MainActor () async -> Void)?

    init(seq: [PlayInfo], currentIndex: Int = 0, preloadThreshold: Int = 8) {
        playSeq = seq.uniqued()
        self.currentIndex = max(0, min(currentIndex, max(playSeq.count - 1, 0)))
        self.preloadThreshold = preloadThreshold
    }

    var count: Int {
        playSeq.count
    }

    var hasPrevious: Bool {
        currentIndex > 0
    }

    var hasNext: Bool {
        currentIndex + 1 < playSeq.count
    }

    func current() -> PlayInfo? {
        if let temporary = temporaryOverrides.last {
            return temporary
        }
        guard playSeq.indices.contains(currentIndex) else { return nil }
        return playSeq[currentIndex]
    }

    func setCurrentIndex(_ index: Int) {
        guard playSeq.indices.contains(index) else { return }
        clearTemporaryOverrides()
        currentIndex = index
    }

    func restart() -> PlayInfo? {
        guard let first = playSeq.first else { return nil }
        setCurrentIndex(0)
        return first
    }

    func append(_ seq: [PlayInfo]) {
        // 首次分页才索引已有条目。contextKey 与 sequenceKey 字段相同，后续只需插入新页的键。
        if sequenceKeys.isEmpty {
            sequenceKeys = Set(playSeq.map(\.contextKey))
        }
        let newItems = seq.filter { sequenceKeys.insert($0.contextKey).inserted }
        playSeq.append(contentsOf: newItems)
    }

    func peekPrevious() -> PlayInfo? {
        guard hasPrevious else { return nil }
        return playSeq[currentIndex - 1]
    }

    func peekNext() -> PlayInfo? {
        guard hasNext else { return nil }
        return playSeq[currentIndex + 1]
    }

    func neighborItems(radius: Int) -> [PlayInfo] {
        guard !playSeq.isEmpty else { return temporaryOverrides.uniqued() }
        let lower = max(0, currentIndex - radius)
        let upper = min(playSeq.count - 1, currentIndex + radius)
        return ([current()].compactMap { $0 } + Array(playSeq[lower...upper])).uniqued()
    }

    func pushTemporary(_ playInfo: PlayInfo) {
        temporaryOverrides.append(playInfo)
    }

    func clearTemporaryOverrides() {
        temporaryOverrides.removeAll()
    }

    func movePrevious() -> PlayInfo? {
        guard hasPrevious else { return nil }
        clearTemporaryOverrides()
        currentIndex -= 1
        return playSeq[currentIndex]
    }

    func moveNext() async -> PlayInfo? {
        // 只有真正到达列表末尾才等待网络。等待期间用户可能已切换到别的分集。
        let index = currentIndex
        if !hasNext {
            await onNeedMore?()
        }
        guard !Task.isCancelled, currentIndex == index, hasNext else { return nil }
        setCurrentIndex(index + 1)
        if count - currentIndex - 1 < preloadThreshold, let onNeedMore {
            Task { await onNeedMore() }
        }
        return playSeq[currentIndex]
    }
}
