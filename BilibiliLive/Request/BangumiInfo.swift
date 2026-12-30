import Foundation

struct BangumiInfo: Codable, Hashable {
    struct Episode: Codable, Hashable {
        let id: Int
        let aid: Int
        let cid: Int
        let cover: URL
        let long_title: String
        let title: String

        enum CodingKeys: String, CodingKey {
            case id, aid, cid, cover, long_title, title
        }

        init(from decoder: Swift.Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(Int.self, forKey: .id)
            aid = try container.decode(Int.self, forKey: .aid)
            cid = try container.decode(Int.self, forKey: .cid)
            cover = try container.decode(URL.self, forKey: .cover)
            long_title = try container.decodeIfPresent(String.self, forKey: .long_title) ?? ""
            title = try container.decode(String.self, forKey: .title)
        }
    }

    struct UserStatus: Codable, Hashable {
        struct Progress: Codable, Hashable {
            let last_time: Int // 最后观看的时间进度 | 单位为秒
            let last_ep_id: Int
            let last_ep_index: String // 最后观看的标题
        }

        let progress: Progress?
    }

    struct Section: Codable, Hashable {
        let episodes: [Episode]
    }

    let type: Int
    let season_id: Int
    let episodes: [Episode] // 正片剧集列表
    let user_status: UserStatus?
    let section: [Section]?

    // 花絮可能位于任意附加章节。按单集 ID 查找时不能直接回退到第一集正片。
    func findEpisodeById(_ epid: Int) -> Episode? {
        episodes.first { $0.id == epid } ?? section?.lazy.flatMap(\.episodes).first { $0.id == epid }
    }

    func resolve(_ playInfo: PlayInfo) -> PlayInfo {
        var resolved = playInfo
        resolved.seasonId = season_id
        resolved.subType = resolved.subType ?? type

        let requested = playInfo.epid.flatMap { $0 > 0 ? findEpisodeById($0) : nil }
        if let episode = requested ?? episodes.first {
            resolved.epid = episode.id
            resolved.aid = episode.aid
            resolved.cid = episode.cid
            if resolved.coverURL == nil {
                resolved.coverURL = episode.cover
            }
            if resolved.title?.isEmpty != false {
                let combinedTitle = [episode.title, episode.long_title]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                resolved.title = combinedTitle.isEmpty ? resolved.title : combinedTitle
            }
        }

        return resolved
    }
}
