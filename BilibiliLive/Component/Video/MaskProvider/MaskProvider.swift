//
//  MaskProvider.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/6/10.
//
import AVKit

protocol MaskProvider: AnyObject {
    // 回调 nil 清除已过期的遮罩。没有新帧时不回调，保留当前显示。
    func getMask(for time: CMTime, frame: CGRect, onGet: @escaping (CALayer?) -> Void)
    func reset()
    func needVideoOutput() -> Bool
    func setVideoOutout(ouput: AVPlayerItemVideoOutput)
    func preferFPS() -> Int
}
