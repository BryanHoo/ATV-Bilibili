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
            if let duration = segments.map({ Double($0.duration) / Double(timescale) }).max() {
                return Int(duration + 1)
            }
            return nil
        }

        // 同一文件内的 first_offset 相对 SIDX 盒尾，不能假定盒尾就是整个索引区间的末尾。
        func mediaPlaylist(indexStart: Int, url: String) -> String? {
            guard indexStart >= 0, boxEnd <= Int.max - indexStart,
                  firstOffset <= Int.max - indexStart - boxEnd else { return nil }
            var offset = indexStart + boxEnd + firstOffset
            var result = ""
            for segment in segments {
                guard segment.size <= Int.max - offset else { return nil }
                result += "#EXTINF:\(Double(segment.duration) / Double(timescale)),\n"
                result += "#EXT-X-BYTERANGE:\(segment.size)@\(offset)\n\(url)\n"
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
        var segments = [Sidx.SegmentInfo]()
        for _ in 0..<count {
            // 嵌套索引不能直接当作媒体分片，交给已有的备用线路和直连降级处理。
            guard let size = bytes.readBigEndian(UInt32.self), size > 0, size < 0x80000000,
                  let duration = bytes.readBigEndian(UInt32.self), duration > 0,
                  let sap = bytes.readBigEndian(UInt32.self) else { return nil }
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
