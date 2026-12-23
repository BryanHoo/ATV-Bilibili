//
//  BVideoClipsPlugin.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/5/25.
//

import AVKit

class BVideoClipsPlugin: NSObject, CommonPlayerPlugin {
    let clipInfos: [VideoPlayURLInfo.ClipInfo]

    private var observers = [Any]()
    private var activeActionID: UIAction.Identifier?
    private weak var playerVC: AVPlayerViewController?

    init(clipInfos: [VideoPlayURLInfo.ClipInfo]) {
        self.clipInfos = clipInfos
    }

    func playerDidLoad(playerVC: AVPlayerViewController) {
        self.playerVC = playerVC
    }

    func playerWillStart(player: AVPlayer) {
        guard observers.isEmpty else { return }
        for clip in clipInfos {
            let start = CMTime(seconds: clip.start, preferredTimescale: 1)
            let end = CMTime(seconds: clip.end, preferredTimescale: 1)
            let identifier = UIAction.Identifier("clip.\(clip.a11Tag)")
            let startObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: start)], queue: .main) {
                [weak player, weak self] in
                let action = {
                    clip.skipped = true
                    player?.seek(to: CMTime(seconds: Double(clip.end), preferredTimescale: 1), toleranceBefore: .zero, toleranceAfter: .zero)
                }
                if clip.skipped != true, Settings.autoSkip {
                    action()
                } else {
                    let action = UIAction(title: clip.customText, identifier: identifier) { _ in action() }
                    self?.activeActionID = identifier
                    self?.playerVC?.contextualActions = [action]
                }
            }
            observers.append(startObserver)

            let endObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) {
                [weak self] in
                guard self?.playerVC?.contextualActions.first?.identifier == identifier else { return }
                self?.playerVC?.contextualActions = []
            }
            observers.append(endObserver)
        }
    }

    func playerDidCleanUp(player: AVPlayer) {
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
