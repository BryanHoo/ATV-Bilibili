import Foundation

extension Data {
    // 网络字段按大端紧密排列，切片的起点不一定为零，也不保证内存对齐。
    mutating func readBigEndian<T: FixedWidthInteger & BitwiseCopyable>(_ type: T.Type) -> T? {
        guard count >= MemoryLayout<T>.size else { return nil }
        let value = withUnsafeBytes { $0.loadUnaligned(as: type) }
        self = dropFirst(MemoryLayout<T>.size)
        return T(bigEndian: value)
    }
}
