import Foundation

enum LiveWSHeader {
    static func encode(operatorType: OperatorType, data: Data) -> Data {
        // 固定 16 字节协议头，避免依赖 Swift 结构体的内存布局。
        let words: [UInt32] = [UInt32(data.count + 16), 0x00100001, operatorType.rawValue, 1]
        var packet = Data()
        for word in words {
            withUnsafeBytes(of: word.bigEndian) { packet.append(contentsOf: $0) }
        }
        packet.append(data)
        return packet
    }

    static func readPacket(from bytes: inout Data) -> (operation: OperatorType?, version: UInt16, payload: Data)? {
        var header = bytes
        guard let size = header.readBigEndian(UInt32.self), Int(size) <= bytes.count,
              let headerSize = header.readBigEndian(UInt16.self), headerSize >= 16, headerSize <= size,
              let version = header.readBigEndian(UInt16.self),
              let operation = header.readBigEndian(UInt32.self) else { return nil }
        defer { bytes = bytes.dropFirst(Int(size)) }
        return (OperatorType(rawValue: operation), version, bytes.prefix(Int(size)).dropFirst(Int(headerSize)))
    }

    enum OperatorType: UInt32 {
        case heartBeat = 2
        case heartBeatReply = 3
        case normal = 5
        case auth = 7
        case authReply = 8
    }
}
