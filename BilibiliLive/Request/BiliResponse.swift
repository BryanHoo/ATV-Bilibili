import Foundation

// 直接从响应体解码目标模型，避免把整棵 JSON 对象树再序列化一次。
struct BiliResponse<Value: Decodable>: DecodableWithConfiguration {
    private enum Key: String, CodingKey {
        case code, message, data, result, v_voucher
    }

    let value: Value

    init(from decoder: Decoder, configuration: (dataObj: String, checkVoucher: Bool)) throws {
        let body = try decoder.container(keyedBy: Key.self)
        // 兼容旧接口的字符串状态码。错误响应通常没有业务字段，先处理状态再解码内容。
        let code: Int
        if let number = try? body.decode(Int.self, forKey: .code) {
            code = number
        } else if let text = try body.decodeIfPresent(String.self, forKey: .code) {
            guard let number = Int(text) else { throw RequestError.decodeFail(message: "无效响应状态码") }
            code = number
        } else {
            code = 0
        }
        guard code == 0 else {
            let message = (try? body.decode(String.self, forKey: .message)) ?? ""
            throw RequestError.statusFail(code: code, message: message)
        }
        guard let key = Key(rawValue: configuration.dataObj) else {
            throw RequestError.decodeFail(message: "未知响应字段")
        }
        // 取流可能返回成功状态和验证挑战，不能把它当成缺少 DASH 字段的普通解码错误。
        if configuration.checkVoucher,
           let payload = try? body.nestedContainer(keyedBy: Key.self, forKey: key),
           let voucher = try? payload.decode(String.self, forKey: .v_voucher), !voucher.isEmpty
        {
            throw RequestError.verificationRequired
        }
        value = try body.decode(Value.self, forKey: key)
    }

    static func decode(_ data: Data, decoder: JSONDecoder = JSONDecoder(), dataObj: String = "data",
                       checkVoucher: Bool = false) -> Result<Value, RequestError>
    {
        do {
            let response = try decoder.decode(Self.self, from: data, configuration: (dataObj, checkVoucher))
            return .success(response.value)
        } catch let error as RequestError {
            return .failure(error)
        } catch {
            return .failure(.decodeFail(message: String(describing: error)))
        }
    }
}

extension KeyedDecodingContainer {
    // 动态和推荐接口会混用整数和字符串。只用于允许缺失的字段，响应状态码仍走严格校验。
    func optionalInt(forKey key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) { return value }
        return (try? decode(String.self, forKey: key)).flatMap(Int.init)
    }
}
