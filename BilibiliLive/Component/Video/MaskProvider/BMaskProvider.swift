//
//  BMaskProvider.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/11/9.
//

import AVFoundation
import Foundation
import Gzip
import PocketSVG
import UIKit

class BMaskProvider: MaskProvider {
    let info: PlayerInfo.MaskInfo
    private let videoSize: CGSize
    private var decoder: Decoder?
    private var window: UInt64?
    private var decodedSize = CGSize.zero
    private var frames = [UInt64: [MaskFrame]]()
    private var decodeTask: Task<Void, Never>?
    private static let bucket: UInt64 = 5000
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
        self.videoSize = videoSize
    }

    deinit {
        downloadTask?.cancel()
        decodeTask?.cancel()
    }

    // 仅在弹幕可见且播放器提供有效时间后下载。映射临时文件，避免整片压缩数据常驻堆内存。
    private func loadIfNeeded() {
        guard downloadTask == nil, let url = info.mask_url?.addSchemeIfNeed(),
              videoSize.width > 0, videoSize.height > 0 else { return }
        downloadTask = Task { @MainActor [weak self] in
            guard let decoder = try? await Decoder.load(url), !Task.isCancelled else { return }
            self?.decoder = decoder
        }
    }

    private func updateWindow(at time: UInt32, size: CGSize) {
        guard let decoder else {
            loadIfNeeded()
            return
        }
        let current = UInt64(time) / Self.bucket
        guard size.width > 0, size.height > 0 else { return }
        // 轮廓已按画面尺寸变换，尺寸变化时即使时间相同也要重新解码。
        if decodedSize != size {
            frames.removeAll()
            decodedSize = size
        } else if current == window {
            return
        }
        window = current
        decodeTask?.cancel()
        // 每次优先补当前五秒，再预解下一块。上一块只保留已解析的内容供回退。
        frames = frames.filter { $0.key + 1 >= current && $0.key <= current + 1 }
        let missing = [current, current + 1].filter { frames[$0] == nil }
        decodeTask = Task { @MainActor [weak self, videoSize] in
            for key in missing {
                guard !Task.isCancelled else { return }
                let start = key * Self.bucket
                let batch = await decoder.decode(start..<(start + Self.bucket), size: size, videoSize: videoSize)
                guard !Task.isCancelled else { return }
                self?.frames[key] = batch
            }
        }
    }

    // 同一视频串行解码，快速拖动时旧任务在帧边界退出，避免并发堆积 SVG 路径。
    private actor Decoder {
        let data: Data
        let index: MaskData
        private var unpacked: (index: Int, bytes: Data)?

        init(data: Data, index: MaskData) {
            self.data = data
            self.index = index
        }

        static func load(_ url: URL) async throws -> Decoder? {
            let (file, response) = try await URLSession.shared.download(from: url)
            defer { try? FileManager.default.removeItem(at: file) }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            let data = try Data(contentsOf: file, options: .alwaysMapped)
            guard let index = MaskData(data) else { return nil }
            return Decoder(data: data, index: index)
        }

        func decode(_ window: Range<UInt64>, size: CGSize, videoSize: CGSize) -> [MaskFrame] {
            guard !Task.isCancelled else { return [] }
            var lastTime: UInt32?
            var segmentFrames = [MaskFrame]()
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

            for i in index.segmentIndices(for: window) {
                guard !Task.isCancelled else { return [] }
                // 一个压缩段可能跨多个窗口。仅复用最近一段，超大分段用完即释放。
                var bytes: Data
                if let unpacked, unpacked.index == i {
                    bytes = unpacked.bytes
                } else {
                    unpacked = nil
                    guard let decoded = try? data[index.ranges[i]].gunzipped() else { continue }
                    bytes = decoded
                    if decoded.count <= 4 * 1024 * 1024 { unpacked = (i, decoded) }
                }
                autoreleasepool {
                    while !Task.isCancelled, let (time, payload) = MaskData.readFrame(from: &bytes) {
                        guard window.contains(UInt64(time)), time != lastTime, let text = String(data: payload, encoding: .utf8),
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

                SVGBezierPath.resetCache()
            }
            return segmentFrames.sorted { $0.time < $1.time }
        }
    }

    func getMask(for time: CMTime, frame: CGRect, onGet: (CALayer?) -> Void) {
        let time = time.seconds + 0.1
        guard time.isFinite, time >= 0, time * 1000 <= Double(UInt32.max) else { return }
        let milliseconds = UInt32(time * 1000)
        updateWindow(at: milliseconds, size: frame.size)
        guard let current = latestFrame(at: milliseconds) else {
            // 跳转到尚未解码的分段时，不能让上一段的人物轮廓继续遮挡弹幕。
            if displayedTime != nil {
                displayedTime = nil
                shapeLayer.path = nil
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
        guard window != nil else { return }
        displayedTime = nil
        shapeLayer.path = nil
        decodeTask?.cancel()
        decodeTask = nil
        window = nil
        frames.removeAll()
    }

    private func latestFrame(at time: UInt32) -> MaskFrame? {
        let key = UInt64(time) / Self.bucket
        let previous = key > 0 ? frames[key - 1]?.last : nil
        guard let frame = frames[key]?.last(where: { $0.time < time }) ?? previous,
              time - frame.time < 1000 else { return nil }
        return frame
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
