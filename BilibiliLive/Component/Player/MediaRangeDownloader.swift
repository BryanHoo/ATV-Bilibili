//
//  MediaRangeDownloader.swift
//  BilibiliLive
//
//  会话级自适应多 CDN 并发 Range 下载器（PR2）。
//  职责：有界并发、子块切分、CDN 健康模型、慢请求竞速、严格校验、有序流式交付。
//  状态限定在当前媒体流/播放会话内，不跨视频持久化，不持有全局 CDN 排名。
//

import Foundation

// MARK: - CDN 健康模型（当前媒体流内有效）

private struct CDNHostStats: Sendable {
    var consecutiveFailures = 0
    var totalBytes: Int64 = 0
    var totalTransferTime: TimeInterval = 0
    var lastTTFB: TimeInterval?
    var isolatedUntil: Date?

    var estimatedMbps: Double? {
        guard totalTransferTime > 0, totalBytes > 0 else { return nil }
        return Double(totalBytes) * 8 / totalTransferTime / 1_000_000
    }

    var isIsolated: Bool {
        if let until = isolatedUntil {
            return Date() < until
        }
        return false
    }
}

// MARK: - 只读诊断快照

struct MediaRangeDiagnostics: Sendable {
    var transportMode: MediaTransportMode
    var activeHosts: Int
    /// 各 host 历史实测吞吐之和：多 host 并行时近似聚合上限，单 host 时即其实测值。
    /// 它是估计值，不是端到端实测的聚合吞吐，不得直接作为性能验收的吞吐结论。
    var estimatedAggregateMbps: Double
    var activeSubrequests: Int
    var failures: Int
    var retries: Int
    var deliveredBytes: Int64
    var extraBytes: Int64
    var downgradedToDirect: Bool

    var redundancyRatio: Double {
        guard deliveredBytes > 0 else { return 0 }
        return Double(extraBytes) / Double(deliveredBytes)
    }
}

// MARK: - 下载器

/// 单个播放会话拥有的 actor。
/// 播放器不需要知道一个 Range 被拆成几个下载任务。
actor MediaRangeDownloader {
    // 内部自适应参数（初始建议值，非最优声明，实测调整）。
    private let subrangeTargetBytes: Int64 = 512 * 1024 // 256KiB–1MiB 区间内
    private let subrangeMaxBytes: Int64 = 1 * 1024 * 1024
    private let subrangeMinBytes: Int64 = 256 * 1024
    private let maxConcurrentPerMedia = 4
    private let maxBufferedBytes: Int64 = 4 * 1024 * 1024
    private let maxRetriesPerSubrange = 2
    private let hedgingDelayNanoseconds: UInt64 = 1_000_000_000 // 1s
    static let singleRequestMemoryCap: Int64 = 16 * 1024 * 1024
    /// 跨 CDN 等价性采样长度：候选 host 首次参与拼接前，与参照源比对该字节数。
    /// 有界（每 host 每媒体一次），新鲜度由调用方轮转保证。
    private let equivalenceSampleBytes: Int64 = 32 * 1024

    private let hosts: [String]
    private let urlsByHost: [String: URL]
    private let referer: String
    private let userAgent: String
    private let mode: MediaTransportMode

    private var hostStats = [String: CDNHostStats]()
    private var knownTotalLength: Int64?
    private var deliveredBytes: Int64 = 0
    private var extraBytes: Int64 = 0
    private var failureCount = 0
    private var retryCount = 0
    private var hedgedCount = 0
    private var activeSubrequests = 0
    /// 当前实际在途的子请求按 host 计数（诊断用，与累计统计 hostStats.keys 区分）。
    private var activeHostCounts = [String: Int]()
    private var downgradedToDirect = false
    /// AIMD 自适应并发上限：成功且无竞速/失败时 +1，失败时减半；
    /// 范围 [1, maxConcurrentPerMedia]，初始 2。仅调节并发数，不共享 CDN 排名。
    private var adaptiveConcurrency = 2
    /// 本媒体流内通过采样的站点。样本相同只能排除采样区间内的差异，不能证明完整文件相同。
    private var equivalenceVerifiedHosts = Set<String>()
    /// 同一 host 的并发验证任务合并：后来者直接并入等待，不重复采样。
    private var verifyTasks = [String: Task<Void, Error>]()
    /// SIDX 锚点：播放列表生成时从 sidx 探测 URL 取回的 (索引区间, 原始字节)，
    /// 作为等价性验证的可信参照（免去第二路采样）。缺失时退化为双边采样。
    private var trustAnchor: (range: MediaByteRange, bytes: Data)?
    /// 锚点过期标记：一旦确认过期则永久丢弃，转双边采样。
    private var anchorDiscarded = false

    private var session: URLSession?

    init(candidates: [String], referer: String, userAgent: String = Keys.userAgent, mode: MediaTransportMode = .accelerated) {
        // 同一媒体的候选地址固定。只在初始化时解析，保留各站点的首条签名 URL 和 API 顺序。
        // 主机名大小写不应拆分同一站点的并发预算，路径和查询参数则必须原样保留。
        var hosts = [String]()
        var urls = [String: URL]()
        for candidate in candidates {
            guard let url = URL(string: candidate), let host = url.host?.lowercased(),
                  !host.isEmpty, urls[host] == nil else { continue }
            hosts.append(host)
            urls[host] = url
        }
        self.hosts = hosts
        urlsByHost = urls
        self.referer = referer
        self.userAgent = userAgent
        self.mode = mode
    }

    deinit {
        session?.invalidateAndCancel()
    }

    // MARK: 对外接口

    /// 流式下载：边下载边按顺序向 pipe 交付已验证字节，完成后 close，失败时 fail。
    /// 同一个请求最多交付一次，每次交付严格递增。
    func stream(range: MediaByteRange, to pipe: MediaBytePipe) async {
        do {
            try Task.checkCancellation()
            guard !hosts.isEmpty else {
                pipe.fail(MediaRangeError.unsatisfiable(total: nil))
                return
            }
            guard range.length <= Self.singleRequestMemoryCap else {
                // 超出安全容量：不做无界缓存，由调用方降级直连
                downgradedToDirect = true
                pipe.fail(MediaRangeError.unsatisfiable(total: knownTotalLength))
                return
            }
            let subranges = try split(range: range)
            if mode == .proxy || subranges.count == 1 {
                await streamSingle(range: range, to: pipe)
                return
            }
            await streamConcurrent(subranges: subranges, to: pipe)
        } catch is CancellationError {
            pipe.fail(MediaRangeError.cancelled)
        } catch {
            pipe.fail(error)
        }
    }

    func diagnostics() -> MediaRangeDiagnostics {
        // activeHosts 必须是当前实际在途的 host 数，而非累计出现过的 host 数。
        let activeHosts = activeHostCounts.count
        // 有效总吞吐按各 host 实测吞吐求和：多 host 并行时体现聚合，
        // 单 host 串行时退化为该 host 的实测值。累计字节/累计时间之比会低估并行吞吐。
        let mbps = hostStats.values.compactMap(\.estimatedMbps).reduce(0, +)
        return MediaRangeDiagnostics(
            transportMode: mode,
            activeHosts: activeHosts,
            estimatedAggregateMbps: mbps,
            activeSubrequests: activeSubrequests,
            failures: failureCount,
            retries: retryCount,
            deliveredBytes: deliveredBytes,
            extraBytes: extraBytes,
            downgradedToDirect: downgradedToDirect
        )
    }

    func knownTotal() -> Int64? {
        knownTotalLength
    }

    /// 设置 SIDX 信任锚点（播放列表生成时调用，幂等覆盖同一值）。
    /// 锚点仅用于等价性验证的参照，不参与媒体数据交付。
    func setTrustAnchor(range: MediaByteRange, bytes: Data) {
        if trustAnchor == nil {
            trustAnchor = (range, bytes)
        }
    }

    // MARK: 切分

    func split(range: MediaByteRange) throws -> [MediaByteRange] {
        let chunk = min(max(subrangeTargetBytes, range.length / Int64(maxConcurrentPerMedia)), subrangeMaxBytes)
        var result = [MediaByteRange]()
        var cursor = range.start
        // 闭区间可能止于 Int64.max。先以差值判断尾块是否需要合并，最后一块不再计算 end + 1。
        while range.end - cursor >= chunk + subrangeMinBytes - 1 {
            let next = cursor + chunk
            try result.append(MediaByteRange(start: cursor, end: next - 1))
            cursor = next
        }
        try result.append(MediaByteRange(start: cursor, end: range.end))
        return result
    }

    // MARK: 单路（proxy 测试模式）

    private func streamSingle(range: MediaByteRange, to pipe: MediaBytePipe) async {
        do {
            let data = try await fetchSubrangeWithHedging(range, allowHedging: false)
            try await pipe.write(data)
            deliveredBytes += Int64(data.count)
            pipe.close()
        } catch is CancellationError {
            pipe.fail(MediaRangeError.cancelled)
        } catch {
            pipe.fail(error)
        }
    }

    // MARK: 并发流式

    //
    //  单一 TaskGroup 协调器：子区间下载工作以内联子任务形式运行，
    //  group.next() 即真正的 first-completion 通知。选出首个完成即交付或继续，
    //  落选者在 cancelAll 后因工作内联、可取消而迅速退出——不存在只取消
    //  Task.value 等待者、底层下载继续跑的情况。

    private func streamConcurrent(subranges: [MediaByteRange], to pipe: MediaBytePipe) async {
        // 有序交付状态（仅本请求内有效）
        var pending = [Int: Data]()
        var pendingBytes: Int64 = 0
        var nextToDeliver = 0
        var nextToStart = 0
        // 本次 stream 的 outcome 快照（AIMD 用）：开始前记录，结束后比较
        let failuresBefore = failureCount
        let hedgesBefore = hedgedCount

        // 子区间初始分配按 host 轮转：无统计时各子区间即分散到不同 CDN，
        // 而非全部挤在首选 host 上等 Hedging 救援。统计出现后 orderedHosts 本身已排序。
        // AIMD 当前上限快照（本请求内固定，避免中途抖动）
        let concurrencyLimit = max(1, min(maxConcurrentPerMedia, adaptiveConcurrency))
        // 本请求的独立在途计数：同一下载器可同时服务多个 Range 请求，
        // 调度槽位必须按请求隔离；共享的 activeSubrequests 仅作诊断，
        // 跨请求的真实网络并发上限由 MediaDownloadBudget 负责。
        var inFlight = 0
        // 异常退出（失败/取消）时把本请求未扣减的诊断计数一次性归还；
        // 成功路径 inFlight 已归零，此处为无操作。
        defer { activeSubrequests = max(0, activeSubrequests - inFlight) }
        do {
            try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                while nextToDeliver < subranges.count {
                    if Task.isCancelled {
                        group.cancelAll()
                        throw CancellationError()
                    }
                    // 优先交付已就绪的最早分块（播放截止时间优先）
                    if let ready = pending[nextToDeliver] {
                        do {
                            try await pipe.write(ready)
                        } catch {
                            group.cancelAll()
                            throw error
                        }
                        deliveredBytes += Int64(ready.count)
                        pendingBytes -= Int64(ready.count)
                        pending[nextToDeliver] = nil
                        nextToDeliver += 1
                        continue
                    }
                    // 按本请求的独立计数补充在途任务（背压：已完成未交付超限则暂停）
                    while nextToStart < subranges.count,
                          inFlight < concurrencyLimit,
                          pendingBytes < maxBufferedBytes
                    {
                        let index = nextToStart
                        let sub = subranges[index]
                        let hosts = hostsForSubrange(index)
                        nextToStart += 1
                        inFlight += 1
                        activeSubrequests += 1
                        group.addTask {
                            let data = try await self.fetchSubrangeWithHedging(sub, allowHedging: true, candidateHosts: hosts)
                            return (index, data)
                        }
                    }
                    // first-completion：工作内联，取消即作用于下载本身。
                    // next() 返回即同步扣减本请求计数，不经延迟的 Task 跳转，
                    // 调度器看到的槽位永远是最新的。
                    guard let (index, data) = try await group.next() else {
                        throw MediaRangeError.truncated
                    }
                    inFlight -= 1
                    activeSubrequests = max(0, activeSubrequests - 1)
                    // 长度校验：必须是请求子区间的准确长度
                    guard Int64(data.count) == subranges[index].length else {
                        group.cancelAll()
                        failureCount += 1
                        throw MediaRangeError.truncated
                    }
                    pending[index] = data
                    pendingBytes += Int64(data.count)
                }
            }
            // 完整覆盖校验
            guard nextToDeliver == subranges.count else {
                pipe.fail(MediaRangeError.truncated)
                adjustConcurrencyAfterStream(failuresBefore: failuresBefore, hedgesBefore: hedgesBefore, succeeded: false)
                return
            }
            adjustConcurrencyAfterStream(failuresBefore: failuresBefore, hedgesBefore: hedgesBefore, succeeded: true)
            pipe.close()
        } catch is CancellationError {
            adjustConcurrencyAfterStream(failuresBefore: failuresBefore, hedgesBefore: hedgesBefore, succeeded: false)
            pipe.fail(MediaRangeError.cancelled)
        } catch {
            // 失败计数已在成因处恰好记一次（recordFailure/isolateHosts/等价性验证），
            // 此处不再重复累加，保证诊断诚实；取消与预算耗尽本就不计入 CDN 失败。
            adjustConcurrencyAfterStream(failuresBefore: failuresBefore, hedgesBefore: hedgesBefore, succeeded: false)
            pipe.fail(error)
        }
    }

    /// 子区间首选 host 轮转：把第 index 个子区间优先分配给第 (index % hosts) 个 host，
    /// 使首轮并发即分散到不同 CDN，实现聚合；之后按实测统计排序。
    private func hostsForSubrange(_ index: Int) -> [String] {
        let base = orderedHosts()
        guard base.count > 1 else { return base }
        let r = index % base.count
        return Array(base[r...] + base[..<r])
    }

    /// AIMD：干净成功（无新增失败、无竞速）则 +1 试探；失败则减半。
    /// 缓冲背压（pendingBytes 上限暂停新任务）独立于该调节，始终生效。
    private func adjustConcurrencyAfterStream(failuresBefore: Int, hedgesBefore: Int, succeeded: Bool) {
        if succeeded, failureCount == failuresBefore, hedgedCount == hedgesBefore {
            adaptiveConcurrency = min(maxConcurrentPerMedia, adaptiveConcurrency + 1)
        } else if !succeeded {
            adaptiveConcurrency = max(1, adaptiveConcurrency / 2)
        }
        // 成功但发生过竞速/失败：保持当前上限不变
    }

    // MARK: 子区间获取（含竞速与重试）

    private enum HedgeOutcome: Sendable {
        case data(Data, host: String)
        case failed(Error, primary: Bool)
        case timer
    }

    private func attempt(_ range: MediaByteRange, hosts: [String], primary: Bool) async throws -> HedgeOutcome {
        do {
            let result = try await fetchSubrangeWithRetry(range, hosts: hosts)
            return .data(result.data, host: result.host)
        } catch {
            try Task.checkCancellation()
            return .failed(error, primary: primary)
        }
    }

    private func fetchSubrangeWithHedging(
        _ subrange: MediaByteRange,
        allowHedging: Bool,
        candidateHosts: [String]? = nil
    ) async throws -> Data {
        try Task.checkCancellation()
        let hosts = candidateHosts ?? orderedHosts()
        let result: (data: Data, host: String)
        if allowHedging, hosts.count > 1, subrange.length >= subrangeMinBytes {
            result = try await race(subrange, hosts: hosts)
        } else {
            result = try await fetchSubrangeWithRetry(subrange, hosts: hosts)
        }
        try Task.checkCancellation()
        try await ensureHostVerified(result.host, hosts: hosts)
        return result.data
    }

    /// 每条线路最多返回一次。先与延迟计时器竞速，只有计时器先到才启动备路。
    private func race(_ range: MediaByteRange, hosts: [String]) async throws -> (Data, String) {
        try await withThrowingTaskGroup(of: HedgeOutcome.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await self.attempt(range, hosts: hosts, primary: true) }
            group.addTask {
                try await Task.sleep(nanoseconds: self.hedgingDelayNanoseconds)
                return .timer
            }
            switch try await group.next() {
            case let .data(data, host): return (data, host)
            case let .failed(error, _): throw error
            case .timer: break
            case nil: throw MediaRangeError.truncated
            }

            retryCount += 1
            hedgedCount += 1
            // 两路都失败时仍报告主路错误，不能取决于返回顺序。
            let alternate = Array(hosts.dropFirst()) + [hosts[0]]
            group.addTask { try await self.attempt(range, hosts: alternate, primary: false) }
            guard let first = try await group.next() else { throw MediaRangeError.truncated }
            switch first {
            case let .failed(error, primary):
                switch try await group.next() {
                case let .data(data, host): return (data, host)
                case let .failed(other, _): throw primary ? error : other
                default: throw MediaRangeError.truncated
                }
            case let .data(data, host):
                // 给另一路 100ms 比对完整字节。超时或另一路失败时，仍需通过外层的等价性验证。
                group.addTask {
                    try await Task.sleep(nanoseconds: 100_000_000)
                    return .timer
                }
                if case let .data(other, _) = try await group.next() {
                    guard data == other else {
                        isolateHosts(hosts)
                        throw MediaRangeError.mismatch
                    }
                    addExtra(Int64(other.count))
                }
                return (data, host)
            case .timer: throw MediaRangeError.truncated
            }
        }
    }

    private func fetchSubrangeWithRetry(_ subrange: MediaByteRange, hosts: [String]) async throws -> (data: Data, host: String) {
        var lastError: Error = MediaRangeError.unsatisfiable(total: knownTotalLength)
        for host in hosts.prefix(maxRetriesPerSubrange + 1) {
            try Task.checkCancellation()
            do {
                let data = try await fetchAttempt(subrange: subrange, host: host)
                return (data, host)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                // 取消不计入 CDN 健康失败（由上层区分）
                continue
            }
        }
        throw lastError
    }

    /// 首次使用时合并同一站点的采样任务。发现冲突即拒绝，无法判定时沿用下方的回退规则。
    private func ensureHostVerified(_ host: String, hosts: [String]) async throws {
        guard mode == .accelerated, hosts.count > 1 else { return }
        if equivalenceVerifiedHosts.contains(host) { return }
        if let existing = verifyTasks[host] {
            return try await existing.value
        }
        let task = Task<Void, Error> {
            try await self.verifyHostEquivalence(host, hosts: hosts)
        }
        verifyTasks[host] = task
        defer { verifyTasks[host] = nil }
        return try await task.value
    }

    /// 小范围重叠采样优先使用 SIDX 锚点（播放列表生成时已从 sidx 探测
    /// URL 取回的索引字节，无需第二次网络往返）；无锚点时退化为与参照源的
    /// 双边采样（已验证者优先，否则为第一个其他候选）。
    /// - 通过：记为已验证，采样流量计入 extra（与后续整取重叠/纯开销）。
    /// - 锚点冲突且尚无已验证 host：视为锚点过期，丢弃锚点后走双边采样。
    /// - 锚点冲突但已有已验证 host，或双边冲突：无法确定正确来源，
    ///   按 mismatch 终止（不隔离任何一方，由播放器级恢复回退直连）；
    ///   失败计数恰好记一次。
    /// - 参照源取样失败：结论不定，允许本次通行但不标记（下次再验）。
    /// - host 自身取样失败：直接透出，由重试循环换 host。
    private func verifyHostEquivalence(_ host: String, hosts: [String]) async throws {
        try Task.checkCancellation()
        if let anchor = trustAnchor, !anchorDiscarded {
            let sample = try await fetchAttempt(subrange: anchor.range, host: host)
            addExtra(Int64(sample.count))
            if sample == anchor.bytes {
                equivalenceVerifiedHosts.insert(host)
                return
            }
            // 锚点冲突：已有已验证 host 说明锚点可信，冲突来自该 host；
            // 否则更可能是锚点过期，丢弃锚点转双边采样。
            if !equivalenceVerifiedHosts.isEmpty {
                failureCount += 1
                throw MediaRangeError.mismatch
            }
            anchorDiscarded = true
        }
        // 双边采样：样本区间固定为文件起始 32KiB（各子区间共享结论）；
        // 文件更小时 416 即结论不定，直接放行不标记。
        let sampleEnd: Int64 = equivalenceSampleBytes - 1
        guard let sampleRange = try? MediaByteRange(start: 0, end: sampleEnd) else { return }
        let reference = hosts.first(where: { $0 != host && equivalenceVerifiedHosts.contains($0) })
            ?? hosts.first(where: { $0 != host })
        guard let refHost = reference else { return }
        // 先取 host 自身样本：失败说明该源不可用，直接透出走换源重试
        let hostSample: Data
        do {
            hostSample = try await fetchAttempt(subrange: sampleRange, host: host)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if isInconclusiveSampleError(error) { return }
            throw error
        }
        // 再取参照样本：失败则结论不定，本次放行但不标记
        let refSample: Data
        do {
            refSample = try await fetchAttempt(subrange: sampleRange, host: refHost)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return
        }
        // 两份样本均为已验证的 206 准确字节，此时比较才有意义
        addExtra(Int64(hostSample.count) + Int64(refSample.count))
        guard hostSample == refSample else {
            failureCount += 1
            throw MediaRangeError.mismatch
        }
        equivalenceVerifiedHosts.insert(host)
        equivalenceVerifiedHosts.insert(refHost)
    }

    /// 采样区间超出文件尾（416/越界）属于结论不定，不应记为失败或冲突。
    private func isInconclusiveSampleError(_ error: Error) -> Bool {
        if let e = error as? MediaRangeError {
            switch e {
            case .unsatisfiable, .upstream(416):
                return true
            default:
                return false
            }
        }
        return false
    }

    private func orderedHosts() -> [String] {
        guard hosts.count > 1, !hostStats.isEmpty else { return hosts }
        // 隔离中的 host 沉底；其余按实测吞吐降序，TTFB 小者优先
        return hosts.sorted { a, b in
            let sa = hostStats[a]
            let sb = hostStats[b]
            let aIso = sa?.isIsolated ?? false
            let bIso = sb?.isIsolated ?? false
            if aIso != bIso { return !aIso }
            let aMbps = sa?.estimatedMbps ?? -1
            let bMbps = sb?.estimatedMbps ?? -1
            if aMbps != bMbps { return aMbps > bMbps }
            let aTTFB = sa?.lastTTFB ?? .greatestFiniteMagnitude
            let bTTFB = sb?.lastTTFB ?? .greatestFiniteMagnitude
            return aTTFB < bTTFB
        }
    }

    private func isolateHosts(_ hosts: [String]) {
        let until = Date().addingTimeInterval(30)
        for host in hosts {
            var stats = hostStats[host] ?? CDNHostStats()
            stats.isolatedUntil = until
            stats.consecutiveFailures += 1
            hostStats[host] = stats
        }
        failureCount += 1
    }

    private func addExtra(_ bytes: Int64) {
        extraBytes += bytes
    }

    // MARK: 单次尝试（含严格校验）

    private func fetchAttempt(subrange: MediaByteRange, host: String) async throws -> Data {
        guard let url = urlsByHost[host] else { throw URLError(.badURL) }
        try Task.checkCancellation()
        // 全局预算：许可 token 一一绑定，defer 恰好释放一次。
        // 有界等待超时直接抛 budgetExhausted，绝不无许可发送。
        let permit = try await MediaDownloadBudget.shared.acquire(host: host)
        // 诊断用实际在途 host 计数（与累计统计区分），退出时配对扣减
        activeHostCounts[host, default: 0] += 1
        defer {
            if let current = self.activeHostCounts[host] {
                self.activeHostCounts[host] = current > 1 ? current - 1 : nil
            }
            Task { await MediaDownloadBudget.shared.release(permit) }
        }

        try Task.checkCancellation()
        let session = ensureSession()
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("bytes=\(subrange.start)-\(subrange.end)", forHTTPHeaderField: "Range")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let startDate = Date()
        let (asyncBytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (asyncBytes, response) = try await session.bytes(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            recordFailure(host: host)
            throw error
        }
        // TTFB：首字节（响应头）到达耗时
        let ttfb = Date().timeIntervalSince(startDate)
        guard let http = response as? HTTPURLResponse else {
            recordFailure(host: host)
            throw MediaRangeError.upstream(status: -1)
        }
        // 取消不计入失败：调用方已取消时直接退出
        if Task.isCancelled {
            throw CancellationError()
        }
        guard http.statusCode == 206 else {
            recordFailure(host: host, isolate: [403, 404, 416].contains(http.statusCode))
            throw MediaRangeError.upstream(status: http.statusCode)
        }
        // 无效或与已知文件冲突的总长不能写入缓存，否则后续正确的备用线路也会失败。
        guard let value = http.value(forHTTPHeaderField: "Content-Range"),
              let parsed = MediaRangeParsing.parseContentRange(value)
        else {
            recordFailure(host: host)
            throw MediaRangeError.mismatch
        }
        guard parsed.range == subrange, subrange.matchesContentLength(http) else {
            recordFailure(host: host, isolate: true)
            throw MediaRangeError.mismatch
        }
        if let total = parsed.total {
            guard subrange.end < total else {
                recordFailure(host: host)
                throw MediaRangeError.unsatisfiable(total: total)
            }
            guard knownTotalLength == nil || knownTotalLength == total else {
                recordFailure(host: host, isolate: true)
                throw MediaRangeError.mismatch
            }
            knownTotalLength = total
        }
        // 读取响应体。逐字节循环放在 nonisolated 函数中执行：若在 actor 内迭代，
        // 每个字节都要切回 actor 执行器，且所有并发子请求在同一 actor 上串行，
        // 吞吐会被压到个位数 Mbps（Apple TV 上实测约 1Mbps），并连锁触发 1s 竞速与重复下载。
        let data: Data
        do {
            data = try await Self.readBody(asyncBytes, expectedLength: subrange.length)
        } catch let error as BodyReadError {
            // 被取消/中断前已传输的字节计入 extra（上游流量真实发生但未交付），
            // 保证诊断的冗余比例可信；取消本身不计入 CDN 健康失败。
            addExtra(error.partialBytes)
            switch error.reason {
            case .cancelled:
                throw CancellationError()
            case .overflow:
                recordFailure(host: host)
                throw MediaRangeError.mismatch
            case .interrupted:
                recordFailure(host: host)
                throw MediaRangeError.truncated
            }
        }
        // 实际数据长度校验
        guard Int64(data.count) == subrange.length else {
            recordFailure(host: host)
            throw MediaRangeError.truncated
        }
        let transferTime = Date().timeIntervalSince(startDate)
        recordSuccess(host: host, bytes: Int64(data.count), ttfb: ttfb, transferTime: transferTime)
        return data
    }

    private struct BodyReadError: Error {
        enum Reason { case cancelled, overflow, interrupted }
        let reason: Reason
        let partialBytes: Int64
    }

    /// 在 actor 之外收集响应体，避免逐字节的 actor 跳转与并发子请求串行化。
    /// 取消检查按 64KiB 粒度进行；超长立即判为 mismatch。
    private nonisolated static func readBody(_ bytes: URLSession.AsyncBytes, expectedLength: Int64) async throws -> Data {
        var data = Data()
        data.reserveCapacity(Int(expectedLength))
        // AsyncBytes 逐字节产出，先在连续数组中聚合再批量写入 Data。
        // 计数包含尚未提交的尾块，超长、取消和中断时仍按实际读取量记账。
        let blockSize = 64 * 1024
        var block = [UInt8]()
        block.reserveCapacity(min(blockSize, Int(expectedLength)))
        var received: Int64 = 0
        do {
            for try await byte in bytes {
                received += 1
                guard received <= expectedLength else {
                    throw BodyReadError(reason: .overflow, partialBytes: received)
                }
                block.append(byte)
                if block.count == blockSize {
                    try Task.checkCancellation()
                    data.append(contentsOf: block)
                    block.removeAll(keepingCapacity: true)
                }
            }
        } catch let error as BodyReadError {
            throw error
        } catch {
            let reason: BodyReadError.Reason = Task.isCancelled || error is CancellationError ? .cancelled : .interrupted
            throw BodyReadError(reason: reason, partialBytes: received)
        }
        if Task.isCancelled {
            throw BodyReadError(reason: .cancelled, partialBytes: received)
        }
        data.append(contentsOf: block)
        return data
    }

    private func ensureSession() -> URLSession {
        if let session { return session }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 4
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let created = URLSession(configuration: config)
        session = created
        return created
    }

    private func recordSuccess(host: String, bytes: Int64, ttfb: TimeInterval, transferTime: TimeInterval) {
        var stats = hostStats[host] ?? CDNHostStats()
        stats.consecutiveFailures = 0
        stats.isolatedUntil = nil
        stats.totalBytes += bytes
        // 有效吞吐按首字节之后的传输耗时近似（total - ttfb，至少 1ms）
        stats.totalTransferTime += max(0.001, transferTime - ttfb)
        stats.lastTTFB = ttfb
        hostStats[host] = stats
    }

    private func recordFailure(host: String, isolate: Bool = false) {
        var stats = hostStats[host] ?? CDNHostStats()
        stats.consecutiveFailures += 1
        failureCount += 1
        // 连续失败 3 次则隔离 30s，避免无限重复同一无效候选
        if isolate || stats.consecutiveFailures >= 3 {
            stats.isolatedUntil = Date().addingTimeInterval(30)
        }
        hostStats[host] = stats
    }
}
