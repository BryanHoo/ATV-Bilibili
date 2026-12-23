import Foundation

enum RequestError: LocalizedError {
    case networkFail
    case timeout
    case verificationRequired
    case statusFail(code: Int, message: String)
    case decodeFail(message: String)

    var errorDescription: String? {
        switch self {
        case .networkFail:
            return "网络连接失败，请检查网络后重试。"
        case .timeout:
            return "网络连接超时，请重试。"
        case .verificationRequired, .statusFail(-352, _):
            return "当前请求需要验证，请稍后重试或重新登录。"
        case .statusFail(-101, _):
            return "登录已过期，请重新扫码登录。"
        case let .statusFail(code, message):
            if !message.isEmpty && message != String(code) { return "\(message)（\(code)）" }
            if code == -10403 { return "当前账号无播放权限（\(code)）。" }
            return "请求失败（\(code)），请稍后重试。"
        case .decodeFail:
            return "数据解析失败，请稍后重试。"
        }
    }
}
