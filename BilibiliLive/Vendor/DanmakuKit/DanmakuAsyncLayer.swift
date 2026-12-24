//
//  DanmakuAsyncLayer.swift
//  DanmakuKit
//
//  Created by Q YiZhong on 2020/8/16.
//

import Synchronization
import UIKit

// 主线程负责换代，绘制队列只读取版本号，不持有视图或图层。
private final class Sentinel: Sendable {
    private let value = Mutex(0)

    func getValue() -> Int { value.withLock { $0 } }
    @discardableResult
    func increase() -> Int {
        value.withLock {
            $0 &+= 1
            return $0
        }
    }
}

var pool: DanmakuQueuePool!

class DanmakuAsyncLayer: CALayer {
    /// When true, it is drawn asynchronously and is ture by default.
    public var displayAsync = true

    public var willDisplay: ((_ layer: DanmakuAsyncLayer) -> Void)?

    public var displaying: ((_ context: CGContext, _ size: CGSize, _ isCancelled: () -> Bool) -> Void)?

    public var didDisplay: ((_ layer: DanmakuAsyncLayer, _ finished: Bool) -> Void)?

    private let sentinel = Sentinel()

    deinit {
        sentinel.increase()
    }

    override func setNeedsDisplay() {
        sentinel.increase()
        super.setNeedsDisplay()
    }

    func cancelDisplay() {
        sentinel.increase()
        contents = nil
    }

    override func display() {
        willDisplay?(self)
        let size = bounds.size
        guard let displaying, size.width > 0, size.height > 0 else {
            cancelDisplay()
            didDisplay?(self, true)
            return
        }

        // 在主线程固定本帧所有参数，复用后旧任务不能读取新模型，也不能覆盖新图层。
        let opaque = isOpaque
        let scale = contentsScale
        let background = opaque ? backgroundColor : nil
        let sentinel = self.sentinel
        let value = sentinel.increase()
        let isCancelled = { sentinel.getValue() != value }
        let draw = {
            let format = UIGraphicsImageRendererFormat.preferred()
            format.opaque = opaque
            format.scale = scale
            return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
                if format.opaque {
                    let rect = CGRect(origin: .zero, size: size)
                    renderer.cgContext.saveGState()
                    if (background?.alpha ?? 0) < 1 {
                        UIColor.white.setFill()
                        renderer.fill(rect)
                    }
                    if let background {
                        UIColor(cgColor: background).setFill()
                        renderer.fill(rect)
                    }
                    renderer.cgContext.restoreGState()
                }
                displaying(renderer.cgContext, size, isCancelled)
            }
        }

        guard displayAsync else {
            contents = draw().cgImage
            didDisplay?(self, true)
            return
        }
        pool.queue.async { [weak self] in
            guard !isCancelled() else { return }
            let image = draw().cgImage
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let finished = !isCancelled()
                if finished { self.contents = image }
                self.didDisplay?(self, finished)
            }
        }
    }
}
