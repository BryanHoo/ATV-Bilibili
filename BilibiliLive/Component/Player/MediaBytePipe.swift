import Foundation

// MARK: - 有界数据通道（异步生产者 → 同步 HTTP writer）

/// 私有桥接类型：只有下载器能写入已验证的有序字节，HTTP writer 在后台
/// socket 队列同步读取。容量按字节限制，满时生产者挂起（不阻塞线程）。
/// 禁止用无限缓存或丢弃旧数据实现背压；同一请求最多交付一次且严格递增。
final class MediaBytePipe: @unchecked Sendable {
    enum PipeError: Error {
        case closed
        case failed(Error)
        case readTimeout
    }

    private let condition = NSCondition()
    // 每个 Range 只有一个按序写入的生产者和一个同步消费者。切片直接传给 socket，
    // 不再把所有子块拼入同一块 Data，也不在每次读取时复制剩余字节。
    private var chunks = [Data]()
    private var bufferedBytes = 0
    private var writer: (required: Int, continuation: CheckedContinuation<Void, Never>)?
    private let capacityBytes: Int
    private var closed = false
    private var failure: Error?

    init(capacityBytes: Int = 2 * 1024 * 1024) {
        self.capacityBytes = max(64 * 1024, capacityBytes)
    }

    /// 异步写入。满时挂起直到消费者读取腾出空间；关闭/失败/取消时抛出。
    func write(_ data: Data) async throws {
        let step = min(capacityBytes, 256 * 1024)
        var start = data.startIndex
        while start < data.endIndex {
            try Task.checkCancellation()
            let end = min(start + step, data.endIndex)
            // 超大单路响应单独分配，避免最后一片长期引用整段响应。
            let chunk = data.count > capacityBytes ? data.subdata(in: start..<end) : data[start..<end]
            while try !appendIfPossible(chunk) {
                await waitForSpace(chunk.count)
                try Task.checkCancellation()
            }
            start = end
        }
    }

    private func appendIfPossible(_ chunk: Data) throws -> Bool {
        try condition.withLock {
            if let failure { throw PipeError.failed(failure) }
            if closed { throw PipeError.closed }
            guard chunk.count <= capacityBytes - bufferedBytes else { return false }
            chunks.append(chunk)
            bufferedBytes += chunk.count
            condition.signal()
            return true
        }
    }

    private func waitForSpace(_ required: Int) async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                condition.withLock {
                    // 检查与登记必须同锁，防止读取、取消或关闭发生在挂起前，丢失唤醒。
                    if Task.isCancelled || closed || failure != nil || required <= capacityBytes - bufferedBytes {
                        continuation.resume()
                    } else {
                        writer = (required, continuation)
                    }
                }
            }
        } onCancel: {
            self.condition.withLock { self.wakeWriter() }
        }
    }

    // 仅在持有 condition 锁时调用，恢复前先清空，避免与取消或关闭重复唤醒。
    private func wakeWriter() {
        let waiting = writer
        writer = nil
        waiting?.continuation.resume()
    }

    /// 同步读取（供 Swifter writer 在后台队列调用，可阻塞该队列线程）。
    /// 返回 nil 表示 EOF（生产者已 close 且缓冲排空）。
    func readSync(maxLength: Int, timeout: TimeInterval = 30) throws -> Data? {
        lazy var deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while chunks.isEmpty {
            if let failure {
                throw PipeError.failed(failure)
            }
            if closed {
                return nil
            }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                throw PipeError.readTimeout
            }
            condition.wait(until: deadline)
        }
        let first = chunks[0]
        let chunk = first.prefix(maxLength)
        if chunk.count == first.count {
            chunks.removeFirst()
        } else {
            chunks[0] = first.dropFirst(chunk.count)
        }
        bufferedBytes -= chunk.count
        if let writer, writer.required <= capacityBytes - bufferedBytes { wakeWriter() }
        return chunk
    }

    func close() {
        condition.lock()
        closed = true
        wakeWriter()
        condition.broadcast()
        condition.unlock()
    }

    func fail(_ error: Error) {
        condition.lock()
        if failure == nil {
            failure = error
        }
        wakeWriter()
        condition.broadcast()
        condition.unlock()
    }
}
