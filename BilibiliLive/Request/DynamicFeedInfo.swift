import Foundation

struct DynamicFeedInfo: Codable {
    let items: [DynamicFeedData]
    let offset: String
    let has_more: Bool

    var videoFeeds: [DynamicFeedData] {
        // 网格与沉浸列表都只接受正数视频或番剧单集 ID。
        items.filter { $0.watchID != nil }
    }
}

struct DynamicFeedData: Codable, Hashable {
    var aid: Int { modules.module_dynamic.major?.archive?.aid.flatMap(Int.init) ?? 0 }
    var epid: Int? { modules.module_dynamic.major?.pgc?.epid }
    var watchID: WatchID? { WatchID(aid: aid, epid: epid) }

    var cid: Int { 0 }

    var title: String {
        modules.module_dynamic.major?.archive?.title ?? modules.module_dynamic.major?.pgc?.title ?? ""
    }

    var ownerName: String {
        modules.module_author.name
    }

    var pic: URL? {
        modules.module_dynamic.major?.archive?.cover.flatMap { URL(string: $0) } ?? modules.module_dynamic.major?.pgc?.cover
    }

    var avatar: URL? {
        URL(string: modules.module_author.face)
    }

    var date: String? {
        modules.module_author.pub_time
    }

    var feedFlowItem: FeedFlowItem? {
        guard let watchID else { return nil }
        let archive = modules.module_dynamic.major?.archive
        let videoID: Int
        let episodeID: Int?
        switch watchID {
        case let .video(id): (videoID, episodeID) = (id, nil)
        case let .episode(id): (videoID, episodeID) = (0, id)
        }
        return FeedFlowItem(aid: videoID, epid: episodeID, title: title, ownerName: ownerName,
                            coverURL: pic, avatarURL: avatar, durationText: archive?.duration_text ?? "",
                            viewCountText: archive?.stat?.play ?? "", danmakuCountText: archive?.stat?.danmaku ?? "",
                            reasonText: date)
    }

    let type: String
    let basic: Basic
    let modules: Modules
    let id_str: String

    struct Basic: Codable, Hashable {
        let comment_id_str: String
        let comment_type: Int
    }

    struct Modules: Codable, Hashable {
        let module_author: ModuleAuthor
        let module_dynamic: ModuleDynamic

        struct ModuleAuthor: Codable, Hashable {
            let face: String
            let mid: Int
            let name: String
            let pub_time: String
        }

        struct ModuleDynamic: Codable, Hashable {
            let major: Major?

            struct Major: Codable, Hashable {
                let archive: Archive?
                let pgc: Pgc?

                struct Archive: Codable, Hashable {
                    let aid: String?
                    let cover: String?
                    let desc: String?
                    let title: String?
                    let duration_text: String?
                    let stat: Stat?

                    struct Stat: Codable, Hashable {
                        let danmaku: String?
                        let play: String?
                    }
                }

                struct Pgc: Codable, Hashable {
                    let epid: Int?
                    let title: String?
                    let cover: URL?
                    let jump_url: URL?

                    enum CodingKeys: String, CodingKey {
                        case epid, title, cover, jump_url
                    }

                    init(from decoder: Decoder) throws {
                        let container = try decoder.container(keyedBy: CodingKeys.self)
                        epid = container.optionalInt(forKey: .epid)
                        title = try container.decodeIfPresent(String.self, forKey: .title)
                        cover = try container.decodeIfPresent(URL.self, forKey: .cover)
                        jump_url = try container.decodeIfPresent(URL.self, forKey: .jump_url)
                    }
                }
            }
        }
    }
}
