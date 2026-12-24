//
//  VideoDanmuProvider.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/8/19.
//

import Alamofire
import Combine
import Foundation
import SwiftyXMLParser
import UIKit

struct Danmu: Codable {
    var text: String
    var time: TimeInterval
    var mode: Int32 = 1
    var fontSize: Int32 = 25
    var color: UInt32 = 16_777_215
    var isUp: Bool = false
    var aiLevel: Int32 = 0

    init(dm: DanmakuElem) {
        text = dm.content
        time = TimeInterval(dm.progress) / 1000
        mode = dm.mode
        fontSize = dm.fontsize
        color = dm.color
        aiLevel = dm.weight
    }

    init(upDm dm: CommandDm) {
        text = dm.content
        time = TimeInterval(dm.progress) / 1000
        isUp = true
    }
}

class VideoDanmuProvider {
    // Playback time callbacks and asynchronous initial/segment requests can overlap.
    private let stateLock = NSRecursiveLock()
    private var videoGeneration = 0
    private var cid: Int?
    private let enableDanmuFilter: Bool
    private let enableDanmuRemoveDup: Bool

    let observerPlayerTime: Bool = true
    let onSendTextModels = PassthroughSubject<[DanmakuTextCellModel], Never>()

    var onShowDanmu: ((DanmakuTextCellModel) -> Void)?

    private var upDanmus = [Danmu]()
    private enum Segment {
        case loading(Task<Void, Never>?)
        case ready([Danmu])
    }

    private var segments = [Int: Segment]()
    private var windowCenter = 0

    private var lastTime: TimeInterval = 0
    private var lastSegmentIdx: Int = 0
    private var upDanmuIdx: Int = 0
    private var danmuIdx: Int = 0

    private let segmentDuration = 60 * 6
    private func getSegmentIdx(time: TimeInterval) -> Int { Int(time) / segmentDuration + 1 }

    init(enableDanmuFilter: Bool, enableDanmuRemoveDup: Bool) {
        self.enableDanmuFilter = enableDanmuFilter
        self.enableDanmuRemoveDup = enableDanmuRemoveDup
    }

    func initVideo(cid id: Int, startPos: Int) async {
        prepareVideo(cid: id, startPos: startPos)
        await loadInitialDanmu(startPos: startPos)
    }

    func prepareVideo(cid id: Int, startPos: Int) {
        stateLock.withLock {
            stop()
            cid = id
            upDanmus.removeAll()
            lastTime = 0
            lastSegmentIdx = 0
            upDanmuIdx = 0
            danmuIdx = 0
            // 首段先占位，避免时间回调重复发起请求。
            segments[getSegmentIdx(time: TimeInterval(startPos))] = .loading(nil)
        }
    }

    func stop() {
        stateLock.withLock {
            // 后续分段由独立任务加载，卸载时取消并拒绝旧会话的迟到结果。
            videoGeneration += 1
            cid = nil
            windowCenter = 0
            for case let .loading(task) in segments.values {
                task?.cancel()
            }
            segments.removeAll(keepingCapacity: true)
        }
    }

    func loadInitialDanmu(startPos: Int) async {
        guard !Task.isCancelled else { return }
        let idx = getSegmentIdx(time: TimeInterval(startPos))
        let initial = stateLock.withLock { () -> Task<Void, Never>? in
            // 若已跳到远处，不能重新启动被淘汰的首段。
            guard case .loading(nil) = segments[idx] else { return nil }
            return startSegment(idx)
        }
        await withTaskCancellationHandler {
            await fetchDanmuView()
            await initial?.value
        } onCancel: {
            initial?.cancel()
        }
    }

    private var requestContext: (cid: Int, generation: Int)? {
        stateLock.withLock { cid.map { ($0, videoGeneration) } }
    }

    private func fetchDanmuView() async {
        guard let context = requestContext, !Task.isCancelled else { return }
        var reply: DmWebViewReply
        do {
            reply = try await WebRequest.requestDanmuWebView(cid: context.cid)
        } catch let err {
            guard !Task.isCancelled else { return }
            Logger.warn("[dm] cid:\(context.cid) requestDanmuWebView error: \(err)")
            return
        }

        var dms = reply.commandDms
            .filter { $0.command == "#UP#" }
            .map { Danmu(upDm: $0) }
        dms.sort { $0.time < $1.time }
        stateLock.withLock {
            guard !Task.isCancelled, videoGeneration == context.generation else { return }
            upDanmus = dms
        }

        Logger.debug("[dm] cid:\(context.cid) up danmu cnt: \(dms.count)")
    }

    private func fetchDanmuList(_ idx: Int) async {
        guard let context = requestContext, !Task.isCancelled else { return }
        var reply: DmSegMobileReply
        do {
            reply = try await WebRequest.requestDanmuList(cid: context.cid, segmentIdx: idx)
        } catch let err {
            stateLock.withLock {
                // 快进后又回到同一段时，旧任务不能移除新请求。
                guard !Task.isCancelled, videoGeneration == context.generation else { return }
                segments[idx] = nil // 等待下次重试
            }
            guard !Task.isCancelled else { return }
            Logger.warn("[dm] cid:\(context.cid) sidx:\(idx) requestDanmuList error: \(err)")
            return
        }

        guard !Task.isCancelled else { return }
        // 一次遍历完成筛选和转换，保持先去重再应用屏蔽规则的顺序。
        var seen = Set<String>()
        var models = [Danmu]()
        for dm in reply.elems where dm.mode <= 5 {
            guard !Task.isCancelled else { return }
            if enableDanmuRemoveDup, !seen.insert(dm.content).inserted { continue }
            if enableDanmuFilter, !VideoDanmuFilter.shared.accept(dm.content) { continue }
            models.append(Danmu(dm: dm))
        }
        models.sort { $0.time < $1.time }
        stateLock.withLock {
            guard !Task.isCancelled, videoGeneration == context.generation else { return }
            segments[idx] = .ready(models)
        }

        Logger.debug("[dm] cid:\(context.cid) sidx:\(idx) danmu cnt: \(models.count)")
    }

    @discardableResult
    private func startSegment(_ idx: Int) -> Task<Void, Never> {
        let task = Task.detached { await self.fetchDanmuList(idx) }
        segments[idx] = .loading(task)
        return task
    }

    private let advancedDuration = 30 // 提前x秒加载下段弹幕
    private func fetchMoreDanmuInBackground(time: TimeInterval, sidx: Int) {
        // 只在跨段时淘汰。保留相邻两段，边界来回拖动无需重复下载。
        if windowCenter != sidx {
            windowCenter = sidx
            for idx in segments.keys where abs(idx - sidx) > 1 {
                if case let .loading(task) = segments.removeValue(forKey: idx) {
                    task?.cancel()
                }
            }
        }

        if segments[sidx] == nil {
            startSegment(sidx)
        }

        if sidx > 1, segments[sidx - 1] == nil,
           Int(time) % segmentDuration < advancedDuration
        {
            startSegment(sidx - 1)
        }

        if segments[sidx + 1] == nil,
           segmentDuration - Int(time) % segmentDuration < advancedDuration
        {
            startSegment(sidx + 1)
        }
    }

    func playerTimeChange(time: TimeInterval) {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard cid != nil, time.isFinite, time >= 0 else { return }

        let sidx = getSegmentIdx(time: time)
        fetchMoreDanmuInBackground(time: time, sidx: sidx)
        guard case let .ready(dms) = segments[sidx] else { return }

        let diff = time - lastTime
        if diff > 5 || diff < 0 {
            // 两类弹幕均已按时间排序，跳过与目标时间相同的整组弹幕。
            danmuIdx = dms.partitioningIndex { $0.time > time }
            upDanmuIdx = upDanmus.partitioningIndex { $0.time > time }
        } else if sidx == lastSegmentIdx + 1 {
            danmuIdx = 0
        }
        lastTime = time
        lastSegmentIdx = sidx

        guard (upDanmuIdx < upDanmus.count && upDanmus[upDanmuIdx].time < time) ||
            (danmuIdx < dms.count && dms[danmuIdx].time < time) else { return }
        let style = DanmuStyle.current
        var batch = [DanmakuTextCellModel]()
        while upDanmuIdx < upDanmus.count {
            let dm = upDanmus[upDanmuIdx]
            guard dm.time < time else { break }
            upDanmuIdx += 1
            let model = DanmakuTextCellModel(dm: dm, style: style)
            onShowDanmu?(model)
            batch.append(model)
        }

        while danmuIdx < dms.count {
            let dm = dms[danmuIdx]
            guard dm.time < time else { break }
            danmuIdx += 1
            if dm.aiLevel < style.aiLevel { continue }
            let model = DanmakuTextCellModel(dm: dm, style: style)
            onShowDanmu?(model)
            batch.append(model)
        }
        if !batch.isEmpty { onSendTextModels.send(batch) }
    }
}

// 点播弹幕由播放器时间队列发送，单独声明协议遵循，避免发送端继承订阅端的主线程隔离。
extension VideoDanmuProvider: DanmuProviderProtocol {}
