import Foundation

enum MaskData {
    // 文件头和每条索引各占 16 字节，分段位置是文件内的绝对偏移。
    static func segmentRanges(in data: Data) -> [Range<Int>]? {
        var bytes = data.dropFirst(12)
        guard let count = bytes.readBigEndian(UInt32.self), count > 0,
              Int(count) <= bytes.count / 16 else { return nil }
        let tableEnd = 16 + Int(count) * 16
        var offsets = [Int]()
        for _ in 0..<count {
            bytes = bytes.dropFirst(8)
            guard let raw = bytes.readBigEndian(UInt64.self), let offset = Int(exactly: raw),
                  offset >= tableEnd, offset > (offsets.last ?? 0), offset < data.count else { return nil }
            offsets.append(offset)
        }
        offsets.append(data.count)
        return zip(offsets, offsets.dropFirst()).map { (data.startIndex + $0)..<(data.startIndex + $1) }
    }

    static func readFrame(from bytes: inout Data) -> (time: UInt32, payload: Data)? {
        guard let length = bytes.readBigEndian(UInt32.self),
              bytes.readBigEndian(UInt32.self) != nil,
              let time = bytes.readBigEndian(UInt32.self), Int(length) <= bytes.count else { return nil }
        defer { bytes = bytes.dropFirst(Int(length)) }
        return (time, bytes.prefix(Int(length)))
    }
}
