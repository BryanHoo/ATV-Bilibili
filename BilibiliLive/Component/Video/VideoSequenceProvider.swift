import Foundation

struct PlayContextKey: Hashable {
    let aid: Int
    let cid: Int
    let epid: Int
    let seasonId: Int
}

// 每次选片创建独立快照。同一分集重试时保留，旧播放器的迟到回调不能污染下一集。
final class PlaybackRecovery {
    private(set) var seconds: Int?

    private var wasPlaying = false
    private var enteredBackground = false

    // tvOS 进入后台时可能已自动暂停，必须在失去活跃状态时保存播放意图。
    func resignActive(playing: Bool, time: Double) {
        wasPlaying = playing
        record(time)
    }

    func enterBackground() {
        enteredBackground = true
    }

    func becomeActive() -> Bool {
        defer {
            wasPlaying = false
            enteredBackground = false
        }
        return wasPlaying && enteredBackground
    }

    func record(_ time: Double) {
        // 失败或解绑时 AVPlayer 可能返回零或无效时间，不能覆盖上次有效采样。
        guard time > 0, let value = Int(exactly: time.rounded(.down)) else { return }
        seconds = value
    }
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

    // 预览进度优先，历史进度仅属于同一分集。先检查时长再做减法，拒绝负位置和片尾最后五秒。
    func startPosition(cid: Int, duration: Int, preview: Int?, continuePlay: Bool,
                       historyCid: Int?, historyTime: Int?, recovery: Int? = nil) -> Int?
    {
        // 当前会话的故障恢复不受历史续播开关和片尾五秒规则限制。
        if let recovery, recovery >= 0, recovery < duration { return recovery }
        guard duration > 5 else { return nil }
        let valid = 0..<(duration - 5)
        if let preview, valid.contains(preview) { return preview }
        guard continuePlay, cid > 0, (lastPlayCid ?? historyCid) == cid,
              let time = playTimeInSecond ?? historyTime, valid.contains(time) else { return nil }
        return time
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
    private(set) var playSeq = [PlayInfo]()
    private(set) var currentIndex = 0
    private var selectionVersion = 0
    private var temporaryOverrides = [PlayInfo]()
    private let preloadThreshold: Int
    private var sequenceKeys = Set<PlayContextKey>()
    var onNeedMore: (@MainActor () async -> Void)?

    init(seq: [PlayInfo], currentIndex: Int = 0, preloadThreshold: Int = 8) {
        self.preloadThreshold = preloadThreshold
        append(seq)
        // 详情页传入的是去重前的下标。重复项可能在所选分集之前，也可能就是所选分集。
        if playSeq.count != seq.count, seq.indices.contains(currentIndex) {
            let selected = seq[currentIndex].contextKey
            self.currentIndex = playSeq.firstIndex { $0.contextKey == selected } ?? 0
        } else {
            self.currentIndex = max(0, min(currentIndex, playSeq.count - 1))
        }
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
        selectionVersion += 1
        temporaryOverrides.removeAll()
        currentIndex = index
    }

    func restart() -> PlayInfo? {
        guard let first = playSeq.first else { return nil }
        setCurrentIndex(0)
        return first
    }

    func append(_ seq: [PlayInfo]) {
        // 首屏和分页共用播放身份，标题、封面更新不应导致同一分集重复播放。
        for item in seq where sequenceKeys.insert(item.contextKey).inserted {
            playSeq.append(item)
        }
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
        let radius = max(0, min(radius, playSeq.count))
        let lower = max(0, currentIndex - radius)
        let upper = min(playSeq.count - 1, currentIndex + radius)
        return ([current()].compactMap { $0 } + Array(playSeq[lower...upper])).uniqued()
    }

    func pushTemporary(_ playInfo: PlayInfo) {
        selectionVersion += 1
        temporaryOverrides.append(playInfo)
    }

    func movePrevious() -> PlayInfo? {
        guard hasPrevious else { return nil }
        setCurrentIndex(currentIndex - 1)
        return playSeq[currentIndex]
    }

    func moveNext() async -> PlayInfo? {
        // 只有真正到达列表末尾才等待网络。等待期间用户可能已切换到别的分集。
        if !hasNext {
            // 临时选集或切走后又切回来都可能让下标不变。
            let version = selectionVersion
            await onNeedMore?()
            guard selectionVersion == version else { return nil }
        }
        guard !Task.isCancelled, hasNext else { return nil }
        setCurrentIndex(currentIndex + 1)
        if count - currentIndex - 1 < preloadThreshold, let onNeedMore {
            Task { await onNeedMore() }
        }
        return playSeq[currentIndex]
    }
}
