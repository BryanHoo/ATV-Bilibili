//
//  Int.swift
//  BilibiliLive
//
//  Created by whw on 2022/11/4.
//

extension Int {
    func numberString() -> String {
        if self > 10000 {
            // 截断到千位，避免大整数转换成浮点数时向上舍入。
            return "\(self / 10000).\(self / 1000 % 10) 万"
        }
        return String(self)
    }
}
