//
//  DanmakuTextCell.swift
//  DanmakuKit_Example
//
//  Created by Q YiZhong on 2020/8/29.
//  Copyright © 2020 CocoaPods. All rights reserved.
//

import UIKit

class DanmakuTextCell: DanmakuCell {
    required init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func cancelDisplay() {
        super.cancelDisplay()
        // setNeedsDisplay 可能已提交但尚未执行，回收时也要清掉待绘制内容。
        model = nil
        (layer as? DanmakuAsyncLayer)?.displaying = nil
    }

    override func willDisplay() {
        guard let layer = layer as? DanmakuAsyncLayer else { return }
        guard let model = model as? DanmakuTextCellModel else {
            layer.displaying = nil
            return
        }
        // 仅捕获本条弹幕的不可变内容，排队期间单元可能已离屏或绑定其他模型。
        layer.displaying = { [text = model.text, style = model.style, color = model.color] context, _, isCancelled in
            guard !isCancelled() else { return }
            let text = NSString(string: text)
            context.setAlpha(style.alpha)
            if style.strokeColor.cgColor.alpha > 0 {
                context.setLineWidth(style.strokeWidth)
                context.setLineJoin(.round)
                context.saveGState()
                context.setTextDrawingMode(.stroke)

                let strokeColor = style.strokeColor
                let attributes: [NSAttributedString.Key: Any] = [.font: style.font, .foregroundColor: strokeColor]
                context.setStrokeColor(strokeColor.cgColor)
                text.draw(at: .zero, withAttributes: attributes)
                context.restoreGState()
            }

            guard !isCancelled() else { return }
            let attributes1: [NSAttributedString.Key: Any] = [.font: style.font, .foregroundColor: color]
            context.setTextDrawingMode(.fill)
            context.setStrokeColor(UIColor.white.cgColor)
            text.draw(at: .zero, withAttributes: attributes1)
        }
    }
}
