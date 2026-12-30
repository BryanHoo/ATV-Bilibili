//
//  SidxParseUtil.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/11/13.
//

import Foundation

enum SidxParseUtil {
    struct Sidx {
        let timescale: Int
        let firstOffset: Int
        let earliestPresentationTime: Int
        let segments: [SegmentInfo]
        let boxEnd: Int

        struct SegmentInfo {
            let type: Int
            let size: Int
            let duration: Int
            let sap: Int
            let sap_type: Int
            let sap_delta: Int
        }

        func maxSegmentDuration() -> Int? {
            guard let duration = segments.lazy.map(\.duration).max() else { return nil }
            return Int(Double(duration) / Double(timescale) + 1)
        }

        // 同一文件内的 first_offset 相对 SIDX 盒尾，不能假定盒尾就是整个索引区间的末尾。
        func mediaPlaylist(indexStart: Int, url: String) -> String? {
            guard indexStart >= 0, boxEnd <= Int.max - indexStart,
                  firstOffset <= Int.max - indexStart - boxEnd else { return nil }
            var offset = indexStart + boxEnd + firstOffset
            var result = ""
            // 每段重复一次 URL，另为两行标签、常见长度的数字和换行预估 48 字节。
            result.reserveCapacity(segments.count * (url.utf8.count + 48))
            for segment in segments {
                guard segment.size <= Int.max - offset else { return nil }
                result += "#EXTINF:\(Double(segment.duration) / Double(timescale)),\n#EXT-X-BYTERANGE:\(segment.size)@\(offset)\n"
                result += url
                result += "\n"
                offset += segment.size
            }
            return result
        }
    }

    static func processIndexData(data: Data) -> Sidx? {
        var bytes = data
        while !bytes.isEmpty {
            let start = data.count - bytes.count
            guard let size = bytes.readBigEndian(UInt32.self),
                  let type = bytes.readBigEndian(UInt32.self) else { return nil }
            let length: Int
            if size == 1 {
                guard let large = bytes.readBigEndian(UInt64.self), let value = Int(exactly: large) else { return nil }
                length = value
            } else {
                length = size == 0 ? data.count - start : Int(size)
            }
            let headerSize = data.count - bytes.count - start
            guard length >= headerSize, length <= data.count - start else { return nil }
            let payloadSize = length - headerSize
            if type == 0x73696478 { // sidx
                return processSIDX(bytes.prefix(payloadSize), boxEnd: start + length)
            }
            bytes = bytes.dropFirst(payloadSize)
        }
        return nil
    }

    private static func processSIDX(_ payload: Data, boxEnd: Int) -> Sidx? {
        var bytes = payload
        guard let flags = bytes.readBigEndian(UInt32.self),
              bytes.readBigEndian(UInt32.self) != nil,
              let timescale = bytes.readBigEndian(UInt32.self), timescale > 0 else { return nil }
        let version = flags >> 24
        func readTime() -> Int? {
            switch version {
            case 0: return bytes.readBigEndian(UInt32.self).map(Int.init)
            case 1: return bytes.readBigEndian(UInt64.self).flatMap { Int(exactly: $0) }
            default: return nil
            }
        }
        guard let earliest = readTime(), let firstOffset = readTime(),
              bytes.readBigEndian(UInt16.self) != nil,
              let count = bytes.readBigEndian(UInt16.self), count > 0, Int(count) <= bytes.count / 12 else { return nil }
        // 上方已校验整张表的长度。每项是三个紧排的大端 UInt32，直接按偏移读取，避免逐字段创建 Data 切片。
        let entries = bytes.bytes
        var segments = [Sidx.SegmentInfo]()
        segments.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let offset = i * 12
            let size = UInt32(bigEndian: entries.unsafeLoadUnaligned(fromByteOffset: offset, as: UInt32.self))
            let duration = UInt32(bigEndian: entries.unsafeLoadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))
            let sap = UInt32(bigEndian: entries.unsafeLoadUnaligned(fromByteOffset: offset + 8, as: UInt32.self))
            // 嵌套索引不能直接当作媒体分片，交给已有的备用线路和直连降级处理。
            guard size > 0, size < 0x80000000, duration > 0 else { return nil }
            segments.append(.init(type: 0, size: Int(size), duration: Int(duration),
                                  sap: Int(sap >> 31), sap_type: Int((sap >> 28) & 7),
                                  sap_delta: Int(sap & 0x0fffffff)))
        }
        return Sidx(timescale: Int(timescale), firstOffset: firstOffset, earliestPresentationTime: earliest,
                    segments: segments, boxEnd: boxEnd)
    }
}

protocol UIntToUInt8sConvertable {
    var toUInt8s: [UInt8] { get }
}

extension UIntToUInt8sConvertable {
    func toUInt8Arr<T>(endian: T, count: Int) -> [UInt8] {
        var _endian = endian
        let UInt8Ptr = withUnsafePointer(to: &_endian) {
            $0.withMemoryRebound(to: UInt8.self, capacity: count) {
                UnsafeBufferPointer(start: $0, count: count)
            }
        }
        return [UInt8](UInt8Ptr)
    }
}

extension UInt32: UIntToUInt8sConvertable {
    var toUInt8s: [UInt8] {
        return toUInt8Arr(endian: bigEndian,
                          count: MemoryLayout<UInt32>.size)
    }
}

extension UInt64: UIntToUInt8sConvertable {
    var toUInt8s: [UInt8] {
        return toUInt8Arr(endian: bigEndian,
                          count: MemoryLayout<UInt64>.size)
    }
}
