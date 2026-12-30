import Foundation

struct SubtitleContent: Codable, Hashable {
    let from: CGFloat
    let to: CGFloat
    let location: Int
    let content: String
}

enum BVideoUrlUtils {
    static func sortUrls(base: String, backup: [String]?) -> [String] {
        guard let backup, !backup.isEmpty else { return [base] }
        // 每个地址只解析一次，两组内部均保留 API 给出的先后顺序。
        var direct = [String]()
        var peers = [String]()
        for url in [base] + backup {
            if isPCDN(url) { peers.append(url) } else { direct.append(url) }
        }
        return direct + peers
    }

    static func isPCDN(_ url: String) -> Bool {
        guard let components = URLComponents(string: url) else { return false }
        if components.port != nil { return true }
        guard let host = components.host?.lowercased() else { return false }
        return host.hasSuffix("szbdyd.com") || host.hasSuffix("mcdn.bilivideo.cn")
    }

    static func convertToVTT(subtitle: [SubtitleContent]) -> String {
        // 先将完整时间舍入到毫秒，再拆分时分秒，避免在分钟边界生成 60.000 秒。
        func timestamp(_ ms: Int) -> String {
            func padded(_ n: Int) -> String { n < 10 ? "0\(n)" : String(n) }
            let digits = String(ms % 1000 + 1000).dropFirst()
            return "\(padded(ms / 3600000)):\(padded(ms / 60000 % 60)):\(padded(ms / 1000 % 60)).\(digits)"
        }

        var vtt = "WEBVTT\n\n"
        for model in subtitle {
            guard let start = Int(exactly: (model.from * 1000).rounded()),
                  let end = Int(exactly: (model.to * 1000).rounded()),
                  start >= 0, end > start else { continue }
            vtt += "\(timestamp(start)) --> \(timestamp(end))\n\(model.content)\n\n"
        }
        return vtt
    }
}
