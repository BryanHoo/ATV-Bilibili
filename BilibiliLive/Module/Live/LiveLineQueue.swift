struct LiveLineQueue {
    let candidates: [LivePlayUrlInfo]
    private var remaining: [LivePlayUrlInfo]
    var current: LivePlayUrlInfo? { remaining.first }

    init(_ candidates: [LivePlayUrlInfo]) {
        self.candidates = candidates
        remaining = candidates
    }

    // 手动切线只移动所选线路，保留其他线路的优先级，已失败的线路仅在用户明确选择时重试。
    mutating func select(_ url: String) {
        guard let line = candidates.first(where: { $0.url == url }) else { return }
        remaining.removeAll { $0.url == url }
        remaining.insert(line, at: 0)
    }

    mutating func failCurrent() {
        guard let url = current?.url else { return }
        remaining.removeAll { $0.url == url }
    }
}
