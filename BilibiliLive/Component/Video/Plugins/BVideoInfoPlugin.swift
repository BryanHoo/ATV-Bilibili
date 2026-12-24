//
//  BVideoInfoPlugin.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/5/25.
//

import AVKit
import Kingfisher

class BVideoInfoPlugin: NSObject, CommonPlayerPlugin {
    let title: String?
    let subTitle: String?
    let desp: String?
    let pic: URL?
    let viewPoints: [PlayerInfo.ViewPoint]?

    init(title: String?, subTitle: String?, desp: String?, pic: URL?, viewPoints: [PlayerInfo.ViewPoint]?) {
        self.title = title
        self.subTitle = subTitle
        self.desp = desp
        self.pic = pic
        self.viewPoints = viewPoints
    }

    private var metadataTask: Task<Void, Never>?

    func playerWillStart(player: AVPlayer) {
        metadataTask?.cancel()
        guard let item = player.currentItem else { return }
        metadataTask = Task { [title, subTitle, desp, pic, viewPoints] in
            async let info: () = AVPlayerMetaUtils.setPlayerInfo(title: title, subTitle: subTitle, desp: desp, pic: pic, player: player, item: item)
            if let viewPoints {
                await Self.updateChapters(viewPoints, player: player, item: item)
            }
            await info
        }
    }

    func playerDidCleanUp(player: AVPlayer) {
        metadataTask?.cancel()
        metadataTask = nil
    }

    private static func updateChapters(_ points: [PlayerInfo.ViewPoint], player: AVPlayer, item: AVPlayerItem) async {
        // 每完成一张再补一个任务，限制下载和 PNG 编码并发。图片只归本次播放所有，避免随播放上下文长期缓存。
        let limit = 4
        var images = [Data?](repeating: nil, count: points.count)
        await withTaskGroup(of: (Int, Data?).self) { group in
            var submitted = 0
            for (index, point) in points.enumerated() {
                guard let pic = point.imgUrl?.addSchemeIfNeed() else { continue }
                if Task.isCancelled { return }
                if submitted >= limit, let (finished, data) = await group.next() {
                    images[finished] = data
                }
                submitted += 1
                group.addTask {
                    guard !Task.isCancelled,
                          let result = try? await KingfisherManager.shared.retrieveImage(
                              with: Kingfisher.KF.ImageResource(downloadURL: pic),
                              options: [
                                  .onlyLoadFirstFrame,
                                  .processor(DownsamplingImageProcessor(size: CGSize(width: 320, height: 180))),
                              ]
                          ), !Task.isCancelled else { return (index, nil) }
                    return (index, result.image.pngData())
                }
            }
            while let (index, data) = await group.next() {
                images[index] = data
            }
        }
        guard !Task.isCancelled else { return }
        let metas = points.indices.map { convertTimedMetadataGroup(viewPoint: points[$0], imageData: images[$0]) }
        await MainActor.run {
            guard !Task.isCancelled, player.currentItem === item else { return }
            item.navigationMarkerGroups = [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: metas)]
        }
    }

    private static func convertTimedMetadataGroup(viewPoint: PlayerInfo.ViewPoint, imageData: Data?) -> AVTimedMetadataGroup {
        let mapping: [AVMetadataIdentifier: Any?] = [
            .commonIdentifierTitle: viewPoint.content,
        ]
        var metadatas = mapping.compactMap { AVPlayerMetaUtils.createMetadataItem(for: $0, value: $1) }
        let timescale: Int32 = 600
        let cmStartTime = CMTimeMakeWithSeconds(viewPoint.from, preferredTimescale: timescale)
        let cmEndTime = CMTimeMakeWithSeconds(viewPoint.to, preferredTimescale: timescale)
        let timeRange = CMTimeRangeFromTimeToTime(start: cmStartTime, end: cmEndTime)
        if let imageData,
           let item = AVPlayerMetaUtils.createMetadataItem(for: .commonIdentifierArtwork, value: imageData)
        {
            metadatas.append(item)
        }

        return AVTimedMetadataGroup(items: metadatas, timeRange: timeRange)
    }
}

extension KingfisherManager {
    func retrieveImage(with resource: Resource,
                       options: KingfisherOptionsInfo? = nil) async throws -> RetrieveImageResult
    {
        try await withCheckedThrowingContinuation { conf in
            retrieveImage(with: resource, options: options) { result in
                switch result {
                case let .success(result):
                    conf.resume(returning: result)
                case let .failure(err):
                    conf.resume(throwing: err)
                }
            }
        }
    }
}
