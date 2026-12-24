import Foundation

// MARK: - 全局并发预算（只管理资源数量，不持有 CDN 排名）

/// 所有活动媒体会话共享的总并发预算。
/// 只计数在途子请求数量，不记录任何 CDN 吞吐状态。
/// 许可与释放通过 BudgetPermit token 一一绑定：一次获取最多释放一次，
/// 未持许可的请求不得发送，避免绕过上限或重复释放破坏计数。
actor MediaDownloadBudget {
    static let shared = MediaDownloadBudget()

    /// 同时进行的全局请求上限（内部参数，实测调整）。
    private let globalMax = 12
    /// 同 host 上限（内部参数，实测调整）。
    private let perHostMax = 4

    /// 已发出的有效许可集合；释放时必须持有对应 token，否则忽略。
    private var outstanding = Set<BudgetPermit>()
    private var perHostActive = [String: Int]()

    private struct Waiter {
        let id: UUID
        let host: String
        let continuation: CheckedContinuation<BudgetPermit, Error>
        let timeout: Task<Void, Never>
    }

    private var waiters = [Waiter]()

    func acquire(host: String) async throws -> BudgetPermit {
        try Task.checkCancellation()
        if let permit = tryAcquireNow(host: host) { return permit }

        // 只有满载时才创建超时任务。释放、取消和超时都在本 actor 内先出队再恢复，避免重复恢复。
        let id = UUID()
        let permit: BudgetPermit = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let timeout = Task {
                    do { try await Task.sleep(nanoseconds: 10_000_000_000) }
                    catch { return }
                    failWaiter(id, error: MediaRangeError.budgetExhausted)
                }
                waiters.append(Waiter(id: id, host: host, continuation: continuation, timeout: timeout))
            }
        } onCancel: {
            Task { await self.failWaiter(id, error: CancellationError()) }
        }
        // 取消可能与发放许可同时发生，此时调用方还没有安装 defer。
        if Task.isCancelled {
            release(permit)
            throw CancellationError()
        }
        return permit
    }

    private func failWaiter(_ id: UUID, error: Error) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.timeout.cancel()
        waiter.continuation.resume(throwing: error)
    }

    func tryAcquireNow(host: String) -> BudgetPermit? {
        guard outstanding.count < globalMax,
              (perHostActive[host] ?? 0) < perHostMax
        else { return nil }
        let permit = BudgetPermit(host: host)
        outstanding.insert(permit)
        perHostActive[host, default: 0] += 1
        return permit
    }

    /// 释放许可。同一 token 只生效一次；未知 token 直接忽略。
    func release(_ permit: BudgetPermit) {
        guard outstanding.remove(permit) != nil else { return }
        let host = permit.host
        if let current = perHostActive[host] {
            if current <= 1 {
                perHostActive[host] = nil
            } else {
                perHostActive[host] = current - 1
            }
        }

        // 一次释放仅腾出一个名额，按排队顺序跳过仍达到单站上限的请求。
        for index in waiters.indices {
            guard let next = tryAcquireNow(host: waiters[index].host) else { continue }
            let waiter = waiters.remove(at: index)
            waiter.timeout.cancel()
            waiter.continuation.resume(returning: next)
            break
        }
    }
}

/// 并发预算许可 token。一次获取、最多释放一次，不可伪造（仅预算 actor 可创建）。
struct BudgetPermit: Hashable, Sendable {
    /// 内部记账用的 host（URL host 小写形式）。
    let host: String
    private let id: UUID
    /// 仅 MediaDownloadBudget 可创建。
    fileprivate init(host: String) {
        self.host = host
        id = UUID()
    }
}
