//
//  PlayInfoResolver.swift
//  BilibiliLive
//
//  Created by OpenAI on 2026/4/6.
//

import Foundation

enum PlayInfoResolver {
    static func resolve(_ playInfo: PlayInfo) async throws -> PlayInfo {
        if let epid = playInfo.epid, epid > 0 {
            return try await WebRequest.requestBangumiInfo(epid: epid).resolve(playInfo)
        }
        if let season = playInfo.seasonId, season > 0 {
            return try await WebRequest.requestBangumiInfo(seasonID: season).resolve(playInfo)
        }
        guard !playInfo.isCidVaild else { return playInfo }
        guard playInfo.aid > 0 else {
            throw ValidationError.argumentInvalid(message: "缺少视频 aid，无法解析播放信息")
        }
        var resolved = playInfo
        resolved.cid = try await WebRequest.requestCid(aid: playInfo.aid)
        return resolved
    }
}
