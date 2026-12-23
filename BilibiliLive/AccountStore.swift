import Foundation
import Security

struct LoginToken: Codable, Equatable {
    let mid: Int
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    var expireDate: Date?
}

struct StoredCookie: Codable, Equatable {
    let name: String
    let value: String
    let domain: String
    let path: String
    let expiresDate: Date?
    let isSecure: Bool
    let isHTTPOnly: Bool

    init(cookie: HTTPCookie) {
        name = cookie.name
        value = cookie.value
        domain = cookie.domain
        path = cookie.path
        expiresDate = cookie.expiresDate
        isSecure = cookie.isSecure
        isHTTPOnly = cookie.isHTTPOnly
    }

    func makeHTTPCookie() -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .domain: domain,
            .name: name,
            .path: path,
            .value: value,
        ]
        if let expiresDate {
            properties[.expires] = expiresDate
        }
        if isSecure {
            properties[.secure] = "TRUE"
        }
        properties[HTTPCookiePropertyKey("HttpOnly")] = isHTTPOnly ? "TRUE" : "FALSE"
        return HTTPCookie(properties: properties)
    }
}

struct AccountStore {
    struct Profile: Codable, Equatable {
        let mid: Int
        var username: String
        var avatar: String
    }

    struct Account: Codable, Equatable {
        var token: LoginToken
        var profile: Profile
        var cookies: [StoredCookie]
        var lastActiveAt: Date
    }

    private let legacyKey = "app.multiple.accounts"
    private let removedKey = "app.multiple.accounts.removed"
    private let defaults: UserDefaults
    private let vault: AccountVault

    init(defaults: UserDefaults = .standard, vault: AccountVault = KeychainAccountVault()) {
        self.defaults = defaults
        self.vault = vault
    }

    func load() throws -> [Account] {
        // 迁移中断可能同时留下两份数据，已写入的钥匙串优先。读取失败不能视作空账号列表。
        let secure = try vault.read()
        guard let data = secure ?? defaults.data(forKey: legacyKey) else { return [] }
        var accounts = try JSONDecoder().decode([Account].self, from: data)
        let removed = defaults.array(forKey: removedKey) as? [Int] ?? []
        accounts.removeAll { removed.contains($0.profile.mid) }
        if secure == nil || !removed.isEmpty {
            // 写入失败时保留旧记录，本次仍可使用已解码的账号，下次启动重试。
            try? save(accounts)
        } else {
            defaults.removeObject(forKey: legacyKey)
        }
        return accounts
    }

    func save(_ accounts: [Account]) throws {
        let data = accounts.isEmpty ? nil : try JSONEncoder().encode(accounts)
        try vault.write(data)
        guard try vault.read() == data else { throw CocoaError(.fileWriteUnknown) }
        defaults.removeObject(forKey: legacyKey)
        defaults.removeObject(forKey: removedKey)
    }

    func remove(_ mids: [Int], keeping accounts: [Account]) throws {
        // 删除失败或进程中断时，已登出的账号也不能在下次启动时恢复。
        let pending = defaults.array(forKey: removedKey) as? [Int] ?? []
        defaults.set(pending + mids, forKey: removedKey)
        try save(accounts)
    }
}

protocol AccountVault {
    func read() throws -> Data?
    func write(_ data: Data?) throws
}

struct KeychainAccountVault: AccountVault {
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "BilibiliLive",
            kSecAttrAccount as String: "app.multiple.accounts",
        ]
    }

    func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    func write(_ data: Data?) throws {
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
            return
        }
        // 原位更新，避免先删后写导致失败时丢失所有账号。
        let values = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
