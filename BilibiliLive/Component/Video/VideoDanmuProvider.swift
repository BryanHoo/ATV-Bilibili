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
    private let cid: Int
    private let duration: Int
    private var stopped = false
    private var viewTask: Task<Void, Never>?
    private let enableDanmuFilter: Bool
    private let enableDanmuRemoveDup: Bool

    let observerPlayerTime: Bool = true
    let onSendTextModels = PassthroughSubject<[DanmakuTextCellModel], Never>()

    var onShowDanmu: ((DanmakuTextCellModel) -> Void)?

    private var upDanmus = [Danmu]()
    private enum Segment {
        case loading(Task<Void, Never>)
        case retryAfter(TimeInterval)
        case ready([Danmu])
    }

    private var segments = [Int: Segment]()
    private var windowCenter = 0

    private var lastTime: TimeInterval = 0
    private var lastSegmentIdx: Int = 0
    private var upDanmuIdx: Int = 0
    private var danmuIdx: Int = 0

    private let segmentDuration = 60 * 6
    private func getSegmentIdx(seconds: Int) -> Int { seconds / segmentDuration + 1 }

    init(cid: Int, duration: Int, enableDanmuFilter: Bool, enableDanmuRemoveDup: Bool) {
        self.cid = cid
        self.duration = duration
        self.enableDanmuFilter = enableDanmuFilter
        self.enableDanmuRemoveDup = enableDanmuRemoveDup
    }

    func preload(startPos: Int) {
        stateLock.withLock {
            guard !stopped else { return }
            loadCurrentSegment(getSegmentIdx(seconds: startPos))
        }
    }

    // 首段预取与播放时间回调共用锁和在途任务，避免重复下载 UP 主弹幕和普通弹幕。
    private func loadCurrentSegment(_ idx: Int) {
        if viewTask == nil {
            viewTask = Task.detached { await self.fetchDanmuView() }
        }
        startSegmentIfNeeded(idx)
    }

    func stop() {
        stateLock.withLock {
            // 每次切集创建独立的 provider，卸载后所有任务和迟到的时间回调都必须失效。
            stopped = true
            viewTask?.cancel()
            viewTask = nil
            for case let .loading(task) in segments.values {
                task.cancel()
            }
            segments.removeAll()
        }
    }

    private func fetchDanmuView() async {
        guard !Task.isCancelled else { return }
        var reply: DmWebViewReply
        do {
            reply = try await WebRequest.requestDanmuWebView(cid: cid)
        } catch let err {
            guard !Task.isCancelled else { return }
            Logger.warn("[dm] cid:\(cid) requestDanmuWebView error: \(err)")
            return
        }

        var dms = reply.commandDms
            .filter { $0.command == "#UP#" }
            .map { Danmu(upDm: $0) }
        dms.sort { $0.time < $1.time }
        stateLock.withLock {
            guard !Task.isCancelled, !stopped else { return }
            upDanmus = dms
            // UP 主弹幕晚于普通分段到达时，跳过此前已播放的部分，避免一次性补发整段。
            upDanmuIdx = dms.partitioningIndex { $0.time >= lastTime }
        }

        Logger.debug("[dm] cid:\(cid) up danmu cnt: \(dms.count)")
    }

    private func fetchDanmuList(_ idx: Int) async {
        guard !Task.isCancelled else { return }
        var reply: DmSegMobileReply
        do {
            reply = try await WebRequest.requestDanmuList(cid: cid, segmentIdx: idx)
        } catch let err {
            stateLock.withLock {
                // 快进后又回到同一段时，旧任务不能覆盖新请求。
                guard !Task.isCancelled, !stopped else { return }
                // 播放时间每秒回调五次，接口持续失败时不能在每次回调中重发请求。
                segments[idx] = .retryAfter(ProcessInfo.processInfo.systemUptime + 5)
            }
            guard !Task.isCancelled else { return }
            Logger.warn("[dm] cid:\(cid) sidx:\(idx) requestDanmuList error: \(err)")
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
            guard !Task.isCancelled, !stopped else { return }
            segments[idx] = .ready(models)
        }

        Logger.debug("[dm] cid:\(cid) sidx:\(idx) danmu cnt: \(models.count)")
    }

    private func startSegmentIfNeeded(_ idx: Int) {
        // 分段从 1 开始，正好六分钟的视频没有第二段。时长未知时仍允许正常加载。
        guard idx > 0, duration <= 0 || idx <= getSegmentIdx(seconds: duration - 1) else { return }
        if let segment = segments[idx] {
            guard case let .retryAfter(deadline) = segment, ProcessInfo.processInfo.systemUptime >= deadline else { return }
        }
        segments[idx] = .loading(Task.detached { await self.fetchDanmuList(idx) })
    }

    private let advancedDuration = 30 // 提前x秒加载下段弹幕
    private func fetchMoreDanmuInBackground(time: TimeInterval, sidx: Int) {
        // 只在跨段时淘汰。保留相邻两段，边界来回拖动无需重复下载。
        if windowCenter != sidx {
            windowCenter = sidx
            for idx in segments.keys where abs(idx - sidx) > 1 {
                if case let .loading(task) = segments.removeValue(forKey: idx) {
                    task.cancel()
                }
            }
        }

        loadCurrentSegment(sidx)
        let offset = Int(time) % segmentDuration
        if sidx > 1, offset < advancedDuration {
            startSegmentIfNeeded(sidx - 1)
        }
        if segmentDuration - offset < advancedDuration {
            startSegmentIfNeeded(sidx + 1)
        }
    }

    func playerTimeChange(time: TimeInterval) {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !stopped, time.isFinite, time >= 0, time < Double(Int.max) else { return }

        let sidx = getSegmentIdx(seconds: Int(time))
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
