//
//  DebugPlugin.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/5/25.
//

import AVKit
import UIKit

class DebugPlugin: NSObject, CommonPlayerPlugin {
    private var debugContainer: UIView?
    private var debugView: UILabel?
    private weak var containerView: UIView?
    private var debugTimer: Timer?
    private weak var player: AVPlayer?
    private var debugEnable: Bool { debugTimer?.isValid ?? false }

    var customInfo: String = ""
    var additionDebugInfo: (() -> String)?

    func addViewToPlayerOverlay(container: UIView) {
        containerView = container
    }

    func playerDidChange(player: AVPlayer) {
        self.player = player
    }

    func playerWillCleanUp(playerVC: AVPlayerViewController) {
        // 连播复用同一浮层容器，插件卸载时必须同时移除标签和定时器。
        stopDebug()
        debugContainer?.removeFromSuperview()
        debugContainer = nil
        debugView = nil
        player = nil
    }

    func addMenuItems(current: inout [UIMenuElement]) -> [UIMenuElement] {
        let debugEnableImage = UIImage(systemName: "terminal.fill")
        let debugDisableImage = UIImage(systemName: "terminal")
        let debugAction = UIAction(title: "Debug", image: debugEnable ? debugEnableImage : debugDisableImage) {
            [weak self] action in
            guard let self = self else { return }
            if self.debugEnable {
                self.stopDebug()
                action.image = debugDisableImage
            } else {
                action.image = debugEnableImage
                self.startDebug()
            }
        }
        if let setting = current.compactMap({ $0 as? UIMenu })
            .first(where: { $0.identifier == UIMenu.Identifier(rawValue: "setting") })
        {
            var child = setting.children
            child.append(debugAction)
            if let index = current.firstIndex(of: setting) {
                current[index] = setting.replacingChildren(child)
            }
            return []
        }
        return [debugAction]
    }

    deinit {
        debugTimer?.invalidate()
    }

    private func startDebug() {
        if debugContainer == nil, let containerView {
            let panel = UIView()
            panel.backgroundColor = BLTheme.Color.scrim
            panel.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.overlay))
            panel.clipsToBounds = true
            containerView.addSubview(panel)
            panel.snp.makeConstraints { make in
                make.top.equalTo(containerView.safeAreaLayoutGuide.snp.top).offset(16)
                make.trailing.equalTo(containerView.safeAreaLayoutGuide.snp.trailing).offset(-16)
                make.width.equalTo(800)
            }

            let label = UILabel()
            BLTheme.Typography.apply(BLTheme.Typography.captionMono, to: label, color: BLTheme.Color.onMediaText)
            label.numberOfLines = 0
            panel.addSubview(label)
            label.snp.makeConstraints { make in
                make.edges.equalToSuperview().inset(18)
            }

            debugContainer = panel
            debugView = label
        }
        debugContainer?.isHidden = false
        debugTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            let info = self?.fetchDebugInfo()
            self?.debugView?.text = info
        }
    }

    private func stopDebug() {
        debugTimer?.invalidate()
        debugTimer = nil
        debugContainer?.isHidden = true
    }

    private func fetchDebugInfo() -> String {
        let bitrateStr: (Double) -> String = {
            bit in
            String(format: "%.2fMbps", bit / 1024.0 / 1024.0)
        }
        guard let player else { return "Player no init" }

        var logs = """
        time control status: \(player.timeControlStatus.rawValue) \(player.reasonForWaitingToPlay?.rawValue ?? "")
        player status:\(player.status.rawValue)
        """

        guard let log = player.currentItem?.accessLog() else { return logs }
        guard let item = log.events.last else { return logs }
        // 完整 uri 有几百字符，会把浮层其他信息挤掉，只显示 host（完整地址在日志里）
        let host = URLComponents(string: item.uri ?? "")?.host ?? "-"
        let addr = item.serverAddress ?? ""
        let changes = item.numberOfServerAddressChanges
        let dropped = item.numberOfDroppedVideoFrames
        let stalls = item.numberOfStalls
        let averageAudioBitrate = item.averageAudioBitrate
        let averageVideoBitrate = item.averageVideoBitrate
        let indicatedBitrate = item.indicatedBitrate
        let observedBitrate = item.observedBitrate
        logs += """
        host:\(host), ip:\(addr), change:\(changes)
        drop:\(dropped) stalls:\(stalls)
        bitrate audio:\(bitrateStr(averageAudioBitrate)), video: \(bitrateStr(averageVideoBitrate))
        observedBitrate:\(bitrateStr(observedBitrate))
        indicatedAverageBitrate:\(bitrateStr(indicatedBitrate))
        """

        if let additionDebugInfo = additionDebugInfo?(), !additionDebugInfo.isEmpty {
            logs = additionDebugInfo + "\n" + logs
        }
        if customInfo.isEmpty == false {
            logs = logs + "\n" + customInfo
        }
        return logs
    }
}
