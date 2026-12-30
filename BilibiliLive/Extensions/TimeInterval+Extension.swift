//
//  TimeInterval+Extension.swift
//  BilibiliLive
//
//  Created by AI on 2025/11/21.
//

import Foundation

extension TimeInterval {
    enum DurationStyle {
        case positional // 位置样式: "1:23:45" 或 "12:34"
        case brief // 简短样式: "1h 23m 45s"
    }

    // 列表每张卡片都显示时长。只有系统使用相同的数字、补零和分隔符时才直接拼接整秒。
    private static let usesPaddedClock = TimeInterval(83).localizedTimeString(.positional) == "01:23"
        && TimeInterval(3723).localizedTimeString(.positional) == "01:02:03"

    /// 将时间间隔格式化为时长字符串
    /// - Parameter style: 格式化样式,默认为 .positional
    /// - Returns: 格式化后的时长字符串
    func timeString(style: DurationStyle = .positional) -> String {
        guard style == .positional, let seconds = Int(exactly: self), seconds >= 0, Self.usesPaddedClock else {
            return localizedTimeString(style)
        }
        func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : String(value) }
        let minutes = padded(seconds / 60 % 60)
        let remainder = padded(seconds % 60)
        if seconds < 3600 { return "\(minutes):\(remainder)" }
        return "\(padded(seconds / 3600)):\(minutes):\(remainder)"
    }

    private func localizedTimeString(_ style: DurationStyle) -> String {
        let formatter = DateComponentsFormatter()

        switch style {
        case .positional:
            if self >= 3600 {
                formatter.allowedUnits = [.hour, .minute, .second]
            } else {
                formatter.allowedUnits = [.minute, .second]
            }
            formatter.zeroFormattingBehavior = .pad
            formatter.unitsStyle = .positional
        case .brief:
            formatter.allowedUnits = [.hour, .minute, .second]
            formatter.unitsStyle = .brief
        }

        return formatter.string(from: self) ?? ""
    }
}
