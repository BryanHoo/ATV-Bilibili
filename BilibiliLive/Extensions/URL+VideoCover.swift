import Foundation

extension URL {
    var videoCoverURL: URL? {
        scheme == nil ? URL(string: "https:\(absoluteString)") : self
    }

    var videoThumbnailURL: URL? {
        // 只改写 B 站图床的静态原图。带签名、已有裁剪参数和动图都保持原地址。
        guard scheme == "https" || scheme == "http",
              host?.lowercased().hasSuffix(".hdslb.com") == true, path.hasPrefix("/bfs/"),
              query == nil, fragment == nil, !lastPathComponent.contains("@"),
              ["jpg", "jpeg", "png", "webp"].contains(pathExtension.lowercased())
        else { return nil }
        var components = URLComponents(url: self, resolvingAgainstBaseURL: false)
        components?.scheme = "https"
        components?.percentEncodedPath += "@360w.jpg"
        return components?.url
    }
}
