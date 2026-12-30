/// 二维码和验证回调都属于同一轮登录。换码或离开页面后，即使旧请求成功也不能提交账号。
struct QRLoginFlow {
    private enum Phase {
        case idle, requesting, waiting(String), checking(String), saving
    }

    private var phase = Phase.idle
    private var generation = 0
    private var attempts = 0

    mutating func begin() -> Int? {
        if case .saving = phase { return nil }
        generation += 1
        attempts = 0
        phase = .requesting
        return generation
    }

    mutating func receive(_ code: String, for id: Int) -> Bool {
        guard generation == id, case .requesting = phase else { return false }
        phase = .waiting(code)
        return true
    }

    mutating func poll(for id: Int) -> String? {
        guard generation == id, case let .waiting(code) = phase else { return nil }
        // 保留旧版超过 200 次时仍执行最后一次验证的边界，每轮换码重新计数。
        guard !exhausted else { return nil }
        attempts += 1
        phase = .checking(code)
        return code
    }

    mutating func finishPoll(for id: Int, authenticated: Bool) -> Bool {
        guard generation == id, case let .checking(code) = phase else { return false }
        phase = authenticated ? .saving : .waiting(code)
        return true
    }

    var exhausted: Bool { attempts >= 201 }

    mutating func stop() {
        phase = .idle
    }
}
