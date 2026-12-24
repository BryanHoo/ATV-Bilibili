import Foundation

struct UpSpaceListData: Codable, Hashable {
    let title: String
    // 部分投稿缺少作者名，仍保留视频和分页游标。
    let author: String?
    let param: String
    let cover: URL?
    let play: Int
    let danmaku: Int
    let duration: Int
    let ctime: Int

    var aid: Int { return Int(param) ?? 0 }
    var cid: Int { return 0 }

    var ownerName: String { author ?? "" }

    var pic: URL? { return cover }
}
