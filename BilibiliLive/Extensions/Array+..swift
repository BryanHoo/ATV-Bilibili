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

extension Array {
    // 要求谓词结果先全为 false 再全为 true。返回首个 true 的位置，未命中时返回 endIndex。
    func partitioningIndex(where predicate: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let mid = low + (high - low) / 2
            if predicate(self[mid]) {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }
}
