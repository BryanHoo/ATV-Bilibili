//
//  CDNDiagnostics.swift
//  BilibiliLive
//

import Alamofire
import Foundation

/// 主动实测各 CDN 候选节点的吞吐。
///
/// 用固定大小的 Range 请求实测各 CDN 候选吞吐。
/// 静态域名分级已不再承担选速职责（仅 PCDN 垫底），起播 sidx 也只验证连通性。
enum CDNDiagnostics {
    struct ProbeResult {
        let url: String
        let bytes: Int
        /// 首字节之后的传输耗时，反映纯下载速度
        let transferTime: TimeInterval
        /// DNS + 建连 + TLS + 首字节等待，跨境链路的高 RTT 主要体现在这里
        let setupTime: TimeInterval
        let error: String?

        var host: String {
            URLComponents(string: url)?.host ?? "unknown"
        }

        var isPCDN: Bool {
            BVideoUrlUtils.isPCDN(url)
        }

        var mbps: Double? {
            guard error == nil, transferTime > 0, bytes > 0 else { return nil }
            return Double(bytes) * 8 / transferTime / 1_000_000
        }
    }

    /// 菜单手动测速 / 运行时切换：较大样本，结果更稳
    private static let fullProbeBytes = 2 * 1024 * 1024
    /// 起播择优：小样本，控制在几百毫秒级，不拖慢起播
    private static let quickProbeBytes = 128 * 1024
    @MainActor private static var recentProbe: (host: String, uptime: TimeInterval)?

    private static let session: Session = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.headers = HTTPHeaders(["User-Agent": Keys.userAgent])
        return Session(configuration: config)
    }()

    private static let quickSession: Session = {
        let config = URLSessionConfiguration.ephemeral
        // 两个候选同时起跑，共用约 400ms 的起播预算，超时后由 SIDX 按原顺序尝试。
        config.timeoutIntervalForRequest = 0.4
        config.timeoutIntervalForResource = 0.4
        config.headers = HTTPHeaders(["User-Agent": Keys.userAgent])
        return Session(configuration: config)
    }()

    /// 逐个实测所有候选，返回原始结果供调用方自行判断（如运行时健康检测比较吞吐）。
    /// 顺序测而非并发：并发会让候选互相抢带宽导致结果失真。
    static func probeAll(urls: [String]) async -> [ProbeResult] {
        await probeAll(urls: urls, bytes: fullProbeBytes, session: session)
    }

    // 只复用近期成功的主机名，签名 URL 和索引仍由本次播放独立获取。
    @MainActor
    static func pickFastestHost(urls: [String]) async -> String? {
        guard urls.count > 1, !Task.isCancelled else { return nil }
        if let recentProbe, ProcessInfo.processInfo.systemUptime - recentProbe.uptime < 120,
           urls.contains(where: { URLComponents(string: $0)?.host == recentProbe.host })
        {
            return recentProbe.host
        }

        // 起播比较完成同一段数据的总耗时，包含建连时间。手动测速仍按顺序测吞吐量。
        let winner = await withTaskGroup(of: String?.self, returning: String?.self) { group in
            for url in urls.prefix(2) {
                group.addTask {
                    let result = await probe(url: url, bytes: quickProbeBytes, session: quickSession)
                    return result.error == nil ? URLComponents(string: url)?.host : nil
                }
            }
            for await host in group {
                if let host {
                    group.cancelAll()
                    return host
                }
            }
            return nil
        }
        guard let winner, !Task.isCancelled else { return nil }
        recentProbe = (winner, ProcessInfo.processInfo.systemUptime)
        return winner
    }

    /// 测速并把结果写进日志，返回适合直接显示的文本。
    static func run(urls: [String], currentHost: String?) async -> String {
        guard !urls.isEmpty else { return "无候选 CDN" }
        let results = await probeAll(urls: urls)
        let text = report(results, currentHost: currentHost, probeBytes: fullProbeBytes)
        Logger.info("\n\(text)")
        return text
    }

    private static func probeAll(urls: [String], bytes: Int, session: Session) async -> [ProbeResult] {
        var results = [ProbeResult]()
        for url in urls {
            if Task.isCancelled { break }
            results.append(await probe(url: url, bytes: bytes, session: session))
        }
        return results
    }

    private static func probe(url: String, bytes: Int, session: Session) async -> ProbeResult {
        let response = await session.request(url, headers: [
            "Range": "bytes=0-\(bytes - 1)",
            "Referer": Keys.referer,
        ]).onHTTPResponse(on: .global(qos: .userInitiated)) { response, finish in
            // CDN 可能忽略 Range 返回整个视频，收到响应头即取消，避免缓存整文件或把错误页当成快节点。
            finish(validProbeLength(response, bytes: bytes) == nil ? .cancel : .allow)
        }.serializingData().response

        var setupTime: TimeInterval = 0
        var transferTime = response.metrics?.taskInterval.duration ?? 0
        if let metrics = response.metrics?.transactionMetrics.last,
           let fetchStart = metrics.fetchStartDate,
           let responseStart = metrics.responseStartDate,
           let responseEnd = metrics.responseEndDate
        {
            setupTime = responseStart.timeIntervalSince(fetchStart)
            transferTime = responseEnd.timeIntervalSince(responseStart)
        }

        switch response.result {
        case let .success(data):
            guard let http = response.response, validProbeLength(http, bytes: bytes) == data.count else {
                return ProbeResult(url: url, bytes: 0, transferTime: transferTime, setupTime: setupTime, error: "测速响应长度不符")
            }
            return ProbeResult(url: url, bytes: data.count,
                               transferTime: transferTime, setupTime: setupTime, error: nil)
        case let .failure(error):
            return ProbeResult(url: url, bytes: 0,
                               transferTime: transferTime, setupTime: setupTime,
                               error: error.localizedDescription)
        }
    }

    private static func validProbeLength(_ response: HTTPURLResponse, bytes: Int) -> Int? {
        guard response.statusCode == 206,
              let value = response.value(forHTTPHeaderField: "Content-Range"),
              let parsed = MediaRangeParsing.parseContentRange(value), parsed.range.start == 0,
              parsed.range.length == min(Int64(bytes), parsed.total ?? Int64(bytes)) else { return nil }
        return Int(parsed.range.length)
    }

    private static func report(_ results: [ProbeResult], currentHost: String?, probeBytes: Int) -> String {
        let ranked = results.sorted { ($0.mbps ?? -1) > ($1.mbps ?? -1) }
        var lines = ["CDN 实测 (\(probeBytes / 1024)KB/节点, 按实测速度排序)"]
        for (index, result) in ranked.enumerated() {
            let speed = result.mbps.map { String(format: "%.1f Mbps", $0) } ?? "失败"
            let setup = String(format: "%.0fms", result.setupTime * 1000)
            var line = "\(index + 1). \(speed)  setup \(setup)  \(result.host)"
            if result.isPCDN {
                line += "  PCDN"
            }
            if result.host == currentHost {
                line += "  <- 正在使用"
            }
            if let error = result.error {
                line += "  (\(error))"
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}
