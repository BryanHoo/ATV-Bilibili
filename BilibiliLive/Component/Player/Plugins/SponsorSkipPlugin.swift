//
//  SponsorSkipPlugin.swift
//  BilibiliLive
//
//  Created by yicheng on 2/11/2024.
//

import AVKit

class SponsorSkipPlugin: NSObject, CommonPlayerPlugin {
    private var clipInfos: [SponsorBlockRequest.SkipSegment] = []
    private let bvid: String
    private let duration: Double
    private var observers = [Any]()
    private var activeActionID: UIAction.Identifier?
    private weak var playerVC: AVPlayerViewController?

    private weak var readyPlayer: AVPlayer?
    private var loadTask: Task<Void, Never>?

    init(bvid: String, duration: Int) {
        self.bvid = bvid
        self.duration = Double(duration)
    }

    func playerDidLoad(playerVC: AVPlayerViewController) {
        self.playerVC = playerVC
        guard loadTask == nil else { return }
        // 同一插件可能多次收到加载通知。请求和播放器就绪的先后顺序不固定，在主线程汇合。
        loadTask = Task { @MainActor [weak self, bvid] in
            do {
                let clips = try await SponsorBlockRequest.getSkipSegments(bvid: bvid)
                guard let self, !Task.isCancelled else { return }
                clipInfos = clips.filter { abs(self.duration - $0.videoDuration) < 4 }
                installObserversIfReady()
            } catch {
                guard !Task.isCancelled else { return }
                self?.loadTask = nil
                Logger.warn("广告片段加载失败: \(error.localizedDescription)")
            }
        }
    }

    func playerWillStart(player: AVPlayer) {
        readyPlayer = player
        installObserversIfReady()
    }

    private func installObserversIfReady() {
        guard let player = readyPlayer, observers.isEmpty else { return }
        for clip in clipInfos {
            let start: CMTime
            let end: CMTime

            let buttonText: String
            let autoSkip = Settings.enableSponsorBlock == .jump
            if autoSkip {
                start = CMTime(seconds: clip.start - 5, preferredTimescale: 1)
                end = CMTime(seconds: clip.start, preferredTimescale: 1)
                buttonText = "取消跳过广告"
            } else {
                start = CMTime(seconds: clip.start, preferredTimescale: 1)
                end = CMTime(seconds: clip.end - 1, preferredTimescale: 1)
                buttonText = "跳过广告"
            }

            let skipAction = { [weak player, weak self] in
                player?.seek(to: CMTime(seconds: Double(clip.end), preferredTimescale: 1), toleranceBefore: .zero, toleranceAfter: .zero)
                self?.playerVC?.contextualActions = []
            }

            let startObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: start)], queue: .main) {
                [weak self] in
                guard let self = self else { return }
                let action: UIAction
                let identifier = UIAction.Identifier(clip.UUID)
                if autoSkip {
                    action = UIAction(title: buttonText, identifier: identifier) { [weak self] _ in
                        self?.playerVC?.contextualActions = []
                    }
                } else {
                    action = UIAction(title: buttonText, identifier: identifier) { _ in skipAction() }
                }
                activeActionID = identifier
                playerVC?.contextualActions = [action]
            }
            observers.append(startObserver)

            let endObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) {
                [weak self] in
                guard let self = self else { return }
                guard playerVC?.contextualActions.first?.identifier.rawValue == clip.UUID else { return }
                if autoSkip {
                    skipAction()
                } else {
                    playerVC?.contextualActions = []
                }
            }
            observers.append(endObserver)
        }
    }

    func playerWillCleanUp(playerVC: AVPlayerViewController) {
        // 仅在卸载插件时取消。更换 CDN 时复用同一视频的片段数据。
        loadTask?.cancel()
        loadTask = nil
        clipInfos = []
    }

    func playerDidCleanUp(player: AVPlayer) {
        readyPlayer = nil
        for observer in observers {
            player.removeTimeObserver(observer)
        }
        observers.removeAll()
        // 片头和广告共用按钮区域，卸载时只清理当前插件留下的按钮。
        if let activeActionID, playerVC?.contextualActions.first?.identifier == activeActionID {
            playerVC?.contextualActions = []
        }
        activeActionID = nil
    }
}
