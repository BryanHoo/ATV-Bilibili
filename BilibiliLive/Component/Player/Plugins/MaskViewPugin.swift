//
//  MaskViewPugin.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/5/25.
//

import AVKit
import UIKit

class MaskViewPugin: NSObject, CommonPlayerPlugin {
    weak var maskView: UIView?
    var maskProvider: MaskProvider
    private var observer: Any?
    private weak var outputItem: AVPlayerItem?
    private var videoOutput: AVPlayerItemVideoOutput?

    init(maskView: UIView, maskProvider: MaskProvider) {
        self.maskView = maskView
        self.maskProvider = maskProvider
    }

    func playerDidChange(player: AVPlayer) {
        if maskProvider.needVideoOutput() {
            setUpOutput(player: player)
        }

        let timePerFrame = CMTime(value: 1, timescale: CMTimeScale(maskProvider.preferFPS()))
        observer = player.addPeriodicTimeObserver(forInterval: timePerFrame, queue: .main) {
            [weak self] time in
            guard let self, let maskView else { return }
            guard !maskView.isHidden else {
                // 关闭弹幕后停止文件蒙版预解码，保留 Vision 的视频输出绑定。
                if let provider = maskProvider as? BMaskProvider {
                    provider.reset()
                    if maskView.layer.mask != nil { maskView.layer.mask = nil }
                }
                return
            }
            maskProvider.getMask(for: time, frame: maskView.frame) {
                [weak maskView] maskLayer in
                maskView?.layer.mask = maskLayer
            }
        }
    }

    func playerDidCleanUp(player: AVPlayer) {
        if let observer {
            player.removeTimeObserver(observer)
        }
        observer = nil
        // 前面的插件可能已清空 currentItem，必须从最初绑定的条目移除视频输出。
        if let videoOutput {
            outputItem?.remove(videoOutput)
            self.videoOutput = nil
            outputItem = nil
        }
        maskProvider.reset()
        maskView?.layer.mask = nil
    }

    private func setUpOutput(player: AVPlayer) {
        guard videoOutput == nil, let videoItem = player.currentItem else { return }
        let pixelBuffAttributes = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ]
        let videoOutput = AVPlayerItemVideoOutput(pixelBufferAttributes: pixelBuffAttributes)
        videoItem.add(videoOutput)
        outputItem = videoItem
        self.videoOutput = videoOutput
        maskProvider.setVideoOutout(ouput: videoOutput)
    }
}
