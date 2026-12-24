import Foundation

struct MaskData {
    private let starts: [UInt64]
    let ranges: [Range<Int>]

    // 文件头和每条索引各占 16 字节，分段位置是文件内的绝对偏移。
    init?(_ data: Data) {
        var bytes = data.dropFirst(12)
        guard let count = bytes.readBigEndian(UInt32.self), count > 0,
              Int(count) <= bytes.count / 16 else { return nil }
        let tableEnd = 16 + Int(count) * 16
        var offsets = [Int]()
        var times = [UInt64]()
        for _ in 0..<count {
            guard let time = bytes.readBigEndian(UInt64.self), time >= (times.last ?? 0),
                  let raw = bytes.readBigEndian(UInt64.self), let offset = Int(exactly: raw),
                  offset >= tableEnd, offset > (offsets.last ?? 0), offset < data.count else { return nil }
            times.append(time)
            offsets.append(offset)
        }
        offsets.append(data.count)
        starts = times
        ranges = zip(offsets, offsets.dropFirst()).map { (data.startIndex + $0)..<(data.startIndex + $1) }
    }

    // 索引记录每个压缩段的起始毫秒。窗口左边界可能落在段中，右边界不包含。
    func segmentIndices(for window: Range<UInt64>) -> Range<Int> {
        func lowerBound(_ time: UInt64) -> Int {
            var low = 0
            var high = starts.count
            while low < high {
                let mid = (low + high) / 2
                if starts[mid] < time { low = mid + 1 } else { high = mid }
            }
            return low
        }
        let first = lowerBound(window.lowerBound)
        let end = lowerBound(window.upperBound)
        guard !window.isEmpty, first > 0, first == starts.count || starts[first] != window.lowerBound else {
            return first..<end
        }
        // 多个分段可以有相同的起始时间，不能只取其中最后一段。
        return lowerBound(starts[first - 1])..<end
    }

    static func readFrame(from bytes: inout Data) -> (time: UInt32, payload: Data)? {
        guard let length = bytes.readBigEndian(UInt32.self),
              bytes.readBigEndian(UInt32.self) != nil,
              let time = bytes.readBigEndian(UInt32.self), Int(length) <= bytes.count else { return nil }
        defer { bytes = bytes.dropFirst(Int(length)) }
        return (time, bytes.prefix(Int(length)))
    }
}
