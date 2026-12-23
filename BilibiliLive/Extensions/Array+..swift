//
//  Array+..swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/21.
//

import Foundation

extension Sequence where Element: Hashable {
    func uniqued(excluding existing: [Element] = []) -> [Element] {
        var set = Set(existing)
        return filter { set.insert($0).inserted }
    }
}
