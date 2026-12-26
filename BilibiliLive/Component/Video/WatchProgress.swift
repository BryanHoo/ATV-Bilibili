import Foundation

enum WatchID: Hashable {
    case video(Int)
    case episode(Int)

    init?(aid: Int, epid: Int? = nil) {
        // 动态里的番剧可能只有单集 ID，不能把某一集的进度套到整季或其他集上。
        if let epid, epid > 0 {
            self = .episode(epid)
        } else if aid > 0 {
            self = .video(aid)
        } else {
            return nil
        }
    }
}

struct WatchProgress: Equatable {
    let id: WatchID
    let position: Int
    let duration: Int
    let viewedAt: Int

    init?(id: WatchID?, position: Int?, duration: Int, viewedAt: Int = 0) {
        guard let id, let position, duration > 0, position == -1 || position > 0 else { return nil }
        self.id = id
        // 历史记录和稍后再看用 -1 表示已看完，播放位置与时长均按秒计算。
        self.position = position == -1 ? duration : min(position, duration)
        self.duration = duration
        self.viewedAt = viewedAt
    }

    var fraction: Double { Double(position) / Double(duration) }
}

@MainActor
final class WatchProgressStore {
    static let didChange = Notification.Name("WatchProgressDidChange")
    private var records = [WatchID: WatchProgress]()

    subscript(id: WatchID) -> WatchProgress? { records[id] }

    func merge(_ updates: [WatchProgress]) {
        var changed = false
        for update in updates {
            // 历史请求可能在退出播放后才返回。按观看时间合并，允许用户重看时进度变小。
            if let existing = records[update.id], existing.viewedAt >= update.viewedAt { continue }
            records[update.id] = update
            changed = true
        }
        if changed {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }
}
