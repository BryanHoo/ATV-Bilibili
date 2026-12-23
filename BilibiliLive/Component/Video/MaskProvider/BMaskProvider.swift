//
//  BMaskProvider.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/11/9.
//

import Alamofire
import AVFoundation
import Foundation
import Gzip
import PocketSVG
import UIKit

class BMaskProvider: MaskProvider {
    let info: PlayerInfo.MaskInfo
    private var maskFrames = [MaskFrame]()
    private let maskFramesLock = NSLock()
    private lazy var shapeLayer: CAShapeLayer = {
        let layer = CAShapeLayer()
        layer.fillColor = UIColor.white.cgColor
        layer.strokeColor = UIColor.white.cgColor
        return layer
    }()

    private var displayedTime: UInt32?
    private var downloadTask: Task<Void, Never>?

    init(info: PlayerInfo.MaskInfo, videoSize: CGSize) {
        self.info = info
        downloadTask = Task(priority: .utility) { [weak self] in
            // 下载和 SVG 解析期间不持有播放器的蒙版提供者，退出时 deinit 可以立即取消任务。
            try? await Self.download(info: info, videoSize: videoSize) { frames in
                self?.appendMaskFrames(frames)
            }
            if !Task.isCancelled { self?.sortMaskFrames() }
        }
    }

    deinit {
        downloadTask?.cancel()
    }

    private static func download(info: PlayerInfo.MaskInfo, videoSize: CGSize, append: ([MaskFrame]) -> Void) async throws {
        guard let url = info.mask_url?.addSchemeIfNeed() else { return }
        var lastTime: UInt32?
        let data = try await AF.request(url).validate(statusCode: 200..<300).serializingData().value
        guard let ranges = MaskData.segmentRanges(in: data),
              videoSize.width > 0, videoSize.height > 0 else { return }

        guard let size = await AppDelegate.shared.sceneWindow?.bounds.size else { return }
        let videoSize = CGSize.aspectFit(aspectRatio: videoSize, boundingSize: size)
        let x = (size.width - videoSize.width) / 2.0
        let y = (size.height - videoSize.height) / 2.0

        var paddingPaths = [UIBezierPath]()
        if x > 0 {
            paddingPaths.append(UIBezierPath(rect: CGRect(x: 0, y: 0, width: x, height: size.height)))
            paddingPaths.append(UIBezierPath(rect: CGRect(x: size.width - x, y: 0, width: x, height: size.height)))
        } else if y > 0 {
            paddingPaths.append(UIBezierPath(rect: CGRect(x: 0, y: 0, width: size.width, height: y)))
            paddingPaths.append(UIBezierPath(rect: CGRect(x: 0, y: size.height - y, width: size.width, height: y)))
        }

        for range in ranges {
            try Task.checkCancellation()
            // 坏分段不影响其余蒙版和视频播放。只复制当前压缩段，逐帧消费切片。
            guard var bytes = try? data.subdata(in: range).gunzipped() else { continue }
            var segmentFrames = [MaskFrame]()
            autoreleasepool {
                while !Task.isCancelled, let (time, payload) = MaskData.readFrame(from: &bytes) {
                    guard time != lastTime, let text = String(data: payload, encoding: .utf8),
                          let base64 = text.components(separatedBy: ";base64,").last,
                          let svg = Data(base64Encoded: base64.replacingOccurrences(of: "\n", with: "")),
                          let decodedString = String(data: svg, encoding: .utf8) else { continue }
                    lastTime = time

                    let paths = SVGBezierPath.paths(fromSVGString: decodedString)

                    let mergedPath = paths.first ?? UIBezierPath(rect: CGRect(x: 0, y: 0, width: size.width, height: size.height))
                    for path in paths.dropFirst() {
                        mergedPath.append(path)
                    }

                    guard mergedPath.bounds.width > 0, mergedPath.bounds.height > 0 else { continue }
                    let coordTransform = CGAffineTransform(translationX: x, y: y).scaledBy(x: videoSize.width / mergedPath.bounds.width, y: videoSize.height / mergedPath.bounds.height)
                    let finalTransform = coordTransform.scaledBy(x: 1, y: -1).translatedBy(x: 0, y: 0 - mergedPath.bounds.height - mergedPath.bounds.origin.y)
                    mergedPath.apply(finalTransform)
                    paddingPaths.forEach { mergedPath.append($0) }
                    let reversedPath = mergedPath.reversing()
                    let cgPath = reversedPath.cgPath.copy() ?? reversedPath.cgPath
                    segmentFrames.append(MaskFrame(time: time, path: cgPath))
                }
            }
            append(segmentFrames)

            SVGBezierPath.resetCache()
        }
    }

    func getMask(for time: CMTime, frame: CGRect, onGet: (CALayer?) -> Void) {
        let time = time.seconds + 0.1
        guard time.isFinite, time >= 0, time * 1000 <= Double(UInt32.max) else { return }
        guard let current = getLatestMaskFrame(byMiliSeconds: UInt32(time * 1000)) else {
            // 跳转到尚未解码的分段时，不能让上一段的人物轮廓继续遮挡弹幕。
            if displayedTime != nil {
                reset()
                onGet(nil)
            }
            return
        }
        guard displayedTime != current.time || shapeLayer.frame != frame else { return }
        displayedTime = current.time
        shapeLayer.path = current.path
        shapeLayer.frame = frame
        onGet(shapeLayer)
    }

    func reset() {
        displayedTime = nil
    }

    private func getLatestMaskFrame(byMiliSeconds time: UInt32) -> MaskFrame? {
        maskFramesLock.lock()
        defer { maskFramesLock.unlock() }
        guard !maskFrames.isEmpty else { return nil }
        // using bisect to find the latest. The methods returns an index to the maskFrames array
        // where every frame in the array with a smaller index will have a smaller timestamp.
        func bisectLeft(_ target: UInt32, _ min: Int = 0, _ max: Int? = nil) -> Int {
            // This implementation is modified from https://gist.github.com/joanromano/adc55ea8a2115e905c19d28fed14bc68
            precondition(min >= 0, "min must be non-negative")
            let max = max ?? maskFrames.count
            guard min < max else { return min }

            let mid = min + (max - min) / 2

            if maskFrames[mid].time < target { return bisectLeft(target, mid + 1, max) }
            else { return bisectLeft(target, min, mid) }
        }
        let idx = bisectLeft(time) - 1
        // Checking for stale mask frame. We only want the data if it's within 1 seonds.
        // This is because we are using the mask frames while they are still being generated,
        // and if the video starts playing from the middle, we need to wait for the processing to catch up
        if idx >= 0 && time - maskFrames[idx].time < 1000 {
            return maskFrames[idx]
        } else {
            return nil
        }
    }

    private func appendMaskFrames(_ frames: [MaskFrame]) {
        guard !frames.isEmpty else { return }
        maskFramesLock.lock()
        maskFrames.append(contentsOf: frames)
        maskFramesLock.unlock()
    }

    private func sortMaskFrames() {
        maskFramesLock.lock()
        maskFrames.sort(by: { $0.time < $1.time })
        maskFramesLock.unlock()
    }

    func needVideoOutput() -> Bool {
        return false
    }

    func setVideoOutout(ouput: AVPlayerItemVideoOutput) {}
    func preferFPS() -> Int {
        return info.fps
    }
}

extension BMaskProvider {
    struct MaskFrame {
        let time: UInt32
        let path: CGPath
    }
}

extension CGSize {
    static func aspectFit(aspectRatio: CGSize, boundingSize: CGSize) -> CGSize {
        var boundingSize = boundingSize
        let mW = boundingSize.width / aspectRatio.width
        let mH = boundingSize.height / aspectRatio.height

        if mH < mW {
            boundingSize.width = boundingSize.height / aspectRatio.height * aspectRatio.width
        } else if mW < mH {
            boundingSize.height = boundingSize.width / aspectRatio.width * aspectRatio.height
        }

        return boundingSize
    }
}
