import Foundation

// 仅替换系统钥匙串边界，使用真实的账号编码、迁移逻辑和独立的偏好域。
private final class TestVault: AccountVault {
    var data: Data?
    var readFails = false
    var writeFails = false
    var ignoreWrite = false

    func read() throws -> Data? {
        if readFails { throw CocoaError(.fileReadNoPermission) }
        return data
    }

    func write(_ value: Data?) throws {
        if writeFails { throw CocoaError(.fileWriteNoPermission) }
        if !ignoreWrite { data = value }
    }
}

@main
enum CoreTests {
    static func main() throws {
        try testAccounts()
        precondition([3, 1, 3, 2].uniqued() == [3, 1, 2])
        precondition([3, 2, 4, 3, 5].uniqued(excluding: [1, 2]) == [3, 4, 5])
        precondition([1, 1].uniqued(excluding: [1]).isEmpty)
        testSIDX()
        print("账号迁移、登出恢复、列表去重和 SIDX 解析测试通过")
    }

    static func testAccounts() throws {
        let suite = "AccountTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "app.multiple.accounts"
        let legacy = Data("""
        [
          {"token":{"mid":1,"accessToken":"a","refreshToken":"r","expiresIn":60},
           "profile":{"mid":1,"username":"one","avatar":""},"lastActiveAt":1,
           "cookies":[{"name":"test","value":"v","domain":"example.org","path":"/","isSecure":true,"isHTTPOnly":true}]},
          {"token":{"mid":2,"accessToken":"b","refreshToken":"s","expiresIn":90},
           "profile":{"mid":2,"username":"two","avatar":""},"lastActiveAt":2,"cookies":[]}
        ]
        """.utf8)
        let vault = TestVault()
        let store = AccountStore(defaults: defaults, vault: vault)
        defaults.set(legacy, forKey: key)
        vault.writeFails = true
        let accounts = try store.load()
        precondition(accounts.count == 2 && accounts[0].cookies.first?.value == "v")
        precondition(defaults.data(forKey: key) == legacy)
        vault.writeFails = false
        vault.ignoreWrite = true
        _ = try store.load()
        precondition(defaults.data(forKey: key) == legacy)
        vault.ignoreWrite = false
        _ = try store.load()
        precondition(defaults.data(forKey: key) == nil)
        let restored = try store.load()
        precondition(restored == accounts)

        // 写入成功后、旧数据清理前中断，重启必须以钥匙串为准。
        try store.save([accounts[1]])
        defaults.set(legacy, forKey: key)
        let latest = try store.load()
        precondition(latest == [accounts[1]] && defaults.data(forKey: key) == nil)
        vault.readFails = true
        do {
            _ = try store.load()
            preconditionFailure("读取错误被当作空账号")
        } catch CocoaError.fileReadNoPermission {}
        vault.readFails = false
        try store.save(accounts)
        vault.writeFails = true
        do {
            try store.remove([1], keeping: [accounts[1]])
            preconditionFailure("删除错误未上报")
        } catch CocoaError.fileWriteNoPermission {}
        let remaining = try store.load()
        precondition(remaining == [accounts[1]])
        vault.writeFails = false
        _ = try store.load()
        try store.remove([2], keeping: [])
        precondition(vault.data == nil)

        let damaged = Data("invalid".utf8)
        defaults.set(damaged, forKey: key)
        do {
            _ = try store.load()
            preconditionFailure("损坏的旧数据未被识别")
        } catch is DecodingError {}
        precondition(defaults.data(forKey: key) == damaged && vault.data == nil)
    }

    static func testSIDX() {
        // 一个 44 字节的版本 0 索引，时间单位为毫秒。
        let words: [UInt32] = [44, 0x73696478, 0, 1, 1000, 200, 16, 1, 4096, 1500, 0x90000000]
        var data = Data()
        for word in words {
            withUnsafeBytes(of: word.bigEndian) { data.append(contentsOf: $0) }
        }
        let index = SidxParseUtil.processIndexData(data: data)
        precondition(index?.timescale == 1000 && index?.firstOffset == 16)
        precondition(index?.segments.count == 1 && index?.segments.first?.size == 4096)
        precondition(index?.segments.first?.duration == 1500 && index?.maxSegmentDuration() == 2)
        precondition(SidxParseUtil.processIndexData(data: data.dropLast()) == nil)
        precondition(SidxParseUtil.processIndexData(data: Data()) == nil)
    }
}
