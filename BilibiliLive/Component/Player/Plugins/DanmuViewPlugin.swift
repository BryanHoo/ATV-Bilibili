//
//  DanmuViewPlugin.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/5/23.
//

import AVKit
import Combine
import UIKit

protocol DanmuProviderProtocol {
    var observerPlayerTime: Bool { get }
    @MainActor var onSendTextModels: PassthroughSubject<[DanmakuTextCellModel], Never> { get }
    func playerTimeChange(time: TimeInterval)
    @MainActor func stop()
}

class DanmuViewPlugin: NSObject {
    let danMuView = DanmakuView()

    @MainActor init(provider: DanmuProviderProtocol) {
        danmuProvider = provider
        super.init()
        danMuView.isHidden = !Defaults.shared.showDanmu
        provider.onSendTextModels
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.shoot($0)
            }.store(in: &cancellable)

        Defaults.shared.$showDanmu
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                self?.danMuView.isHidden = !visible
                // 清掉正在播放或暂停的弹幕，重新开启时只显示新内容。
                if !visible { self?.danMuView.clean() }
            }.store(in: &cancellable)
    }

    private let danmuProvider: DanmuProviderProtocol
    // AVPlayer 时间回调要求串行执行，避免高密度弹幕处理占用主队列。
    private let timeQueue = DispatchQueue(label: "video.danmu.time", qos: .userInitiated)
    private var timeObserver: Any?
    private weak var currentPlayer: AVPlayer? // 保存当前 player 的弱引用
    private var cancellable = Set<AnyCancellable>()

    private func shoot(_ models: [DanmakuTextCellModel]) {
        guard !danMuView.isHidden, danMuView.status == .play else { return }
        let convertBottom = danMuView.displayArea < 1
        let width = danMuView.bounds.width
        var blockedSpeed = CGFloat.infinity
        var topFull = false
        var bottomFull = false
        for model in models {
            if convertBottom, model.type == .bottom { model.type = .floating }
            // 只在本次同步派发中复用满轨结果。新模型成功上屏时由轨道写入 track。
            // 滚动弹幕越快越容易追尾，较慢的仍需单独检查，不能整批丢弃。
            switch model.type {
            case .floating:
                let speed = (width + model.size.width) / CGFloat(model.displayTime)
                if speed >= blockedSpeed { continue }
                danMuView.shoot(danmaku: model)
                if model.track == nil { blockedSpeed = speed }
            case .top:
                if topFull { continue }
                danMuView.shoot(danmaku: model)
                topFull = model.track == nil
            case .bottom:
                if bottomFull { continue }
                danMuView.shoot(danmaku: model)
                bottomFull = model.track == nil
            }
        }
    }
}

extension DanmuViewPlugin: CommonPlayerPlugin {
    func playerDidChange(player: AVPlayer) {
        // 清理旧的 observer（必须用旧的 player 来移除）
        if let timeObserver, let currentPlayer {
            currentPlayer.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }

        // 保存新的 player 引用
        currentPlayer = player

        // 清空当前显示的弹幕，准备重新同步
        danMuView.clean()
    }

    func playerWillStart(player: AVPlayer) {
        guard danmuProvider.observerPlayerTime else {
            return
        }

        // 清理旧的 observer（如果有）
        if let timeObserver, let currentPlayer {
            currentPlayer.removeTimeObserver(timeObserver)
        }

        // 保存新的 player 引用
        currentPlayer = player

        // 添加新的 observer 并保存引用
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5),
                                                      queue: timeQueue)
        { [weak self] time in
            guard let self else { return }
            if !Defaults.shared.showDanmu { return }
            let seconds = time.seconds
            danmuProvider.playerTimeChange(time: seconds)
        }
    }

    func playerWillCleanUp(playerVC: AVPlayerViewController) {
        // 切画质也会替换 AVPlayer，只有卸载插件时才移除共用浮层中的弹幕视图。
        cancellable.removeAll()
        MainActor.callSafely { [danmuProvider] in danmuProvider.stop() }
        danMuView.stop()
        danMuView.removeFromSuperview()
    }

    func playerDidCleanUp(player: AVPlayer) {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        currentPlayer = nil
    }

    func addViewToPlayerOverlay(container: UIView) {
        container.addSubview(danMuView)
        danMuView.makeConstraintsToBindToSuperview()
        danMuView.setNeedsLayout()
        danMuView.layoutIfNeeded()
        danMuView.paddingTop = 5
        danMuView.trackHeight = 50
        danMuView.displayArea = Settings.danmuArea.percent
        danMuView.recaculateTracks()
    }

    func playerDidStart(player: AVPlayer) {
        danMuView.play()
    }

    func playerDidPause(player: AVPlayer) {
        danMuView.pause()
    }

    func addMenuItems(current: inout [UIMenuElement]) -> [UIMenuElement] {
        let danmuImage = UIImage(systemName: "list.bullet.rectangle.fill")
        let danmuImageDisable = UIImage(systemName: "list.bullet.rectangle")
        let danmuAction = UIAction(title: "Show Danmu", image: danMuView.isHidden ? danmuImageDisable : danmuImage) {
            action in
            Defaults.shared.showDanmu.toggle()
            action.image = Defaults.shared.showDanmu ? danmuImage : danmuImageDisable
        }
        let danmuDurationMenu = UIMenu(title: "弹幕展示时长", options: [.displayInline, .singleSelection], children: [4, 6, 8].map { dur in
            UIAction(title: "\(dur) 秒", state: dur == Settings.danmuDuration ? .on : .off) { _ in Settings.danmuDuration = dur }
        })
        let danmuAILevelMenu = UIMenu(title: "弹幕屏蔽等级", options: [.displayInline, .singleSelection], children: [Int32](1...10).map { level in
            UIAction(title: "\(level)", state: level == Settings.danmuAILevel ? .on : .off) { _ in Settings.danmuAILevel = level }
        })
        let danmuSettingMenu = UIMenu(title: "弹幕设置", image: UIImage(systemName: "keyboard.badge.ellipsis"), children: [danmuDurationMenu, danmuAILevelMenu])

        return [danmuAction, danmuSettingMenu]
    }
}
