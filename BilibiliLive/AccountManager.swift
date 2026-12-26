import Foundation
import SwiftyJSON
import Synchronization

@MainActor
final class AccountManager {
    typealias Account = AccountStore.Account
    typealias Profile = AccountStore.Profile

    // 请求签名也在后台执行，仅向它暴露当前令牌的同步快照。
    private nonisolated static let token = Mutex<LoginToken?>(nil)
    nonisolated static var currentToken: LoginToken? { token.withLock { $0 } }

    static let shared = AccountManager()
    static let didUpdateNotification = Notification.Name("AccountManagerDidUpdate")

    private let store = AccountStore()
    private let activeKey = "app.multiple.accounts.active"
    private let storage = UserDefaults.standard

    private var storedAccounts: [Account] = []
    private(set) var watchProgress = WatchProgressStore()
    private var activeMID: Int? {
        didSet {
            // 切换账号时连同进度缓存一起换掉，旧请求和画中画播放器仍只持有原来的缓存。
            if activeMID != oldValue { watchProgress = WatchProgressStore() }
        }
    }

    private init() {}

    // MARK: - Public

    var accounts: [Account] {
        storedAccounts.sorted(by: { $0.lastActiveAt > $1.lastActiveAt })
    }

    var activeAccount: Account? {
        guard let activeMID else { return nil }
        return storedAccounts.first(where: { $0.profile.mid == activeMID })
    }

    var isLoggedIn: Bool { activeAccount != nil }

    func bootstrap() async throws {
        // 先在后台读取并迁移，读取异常交给启动页重试，不能用空数组覆盖旧数据。
        storedAccounts = try await Task.detached { try AccountStore().load() }.value
        activeMID = storage.object(forKey: activeKey) as? Int
        if activeAccount == nil { activeMID = accounts.first?.profile.mid }
        persistActiveMID()
        applyActiveAccountCookies()
    }

    func registerAccount(token: LoginToken, cookies: [HTTPCookie], completion: @escaping (Bool) -> Void) {
        let storedCookies = cookies.map(StoredCookie.init)
        fetchProfile(using: token) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                let profile: Profile
                switch result {
                case let .success(json):
                    profile = Profile(mid: token.mid,
                                      username: json["uname"].stringValue,
                                      avatar: json["face"].stringValue)
                case .failure:
                    profile = Profile(mid: token.mid,
                                      username: "UID \(token.mid)",
                                      avatar: "")
                }
                let account = Account(token: token, profile: profile, cookies: storedCookies, lastActiveAt: Date())
                let previous = self.storedAccounts
                self.upsert(account: account)
                do {
                    try self.store.save(self.storedAccounts)
                } catch {
                    self.storedAccounts = previous
                    CookieHandler.shared.removeCookie()
                    self.applyActiveAccountCookies()
                    completion(false)
                    return
                }
                self.activeMID = profile.mid
                self.persistActiveMID()
                self.applyActiveAccountCookies()
                self.notifyChange()
                completion(true)
            }
        }
    }

    func setActiveAccount(_ account: Account) {
        let mid = account.profile.mid
        guard storedAccounts.contains(where: { $0.profile.mid == mid }) else { return }
        activeMID = mid
        updateAccount(mid: mid) { $0.lastActiveAt = Date() }
        applyActiveAccountCookies()
        persistAll()
        notifyChange()
    }

    func updateActiveAccount(token: LoginToken, cookies: [HTTPCookie]? = nil) {
        guard let mid = activeAccount?.profile.mid else { return }
        updateAccount(mid: mid) { account in
            account.token = token
            account.lastActiveAt = Date()
            if let cookies {
                account.cookies = cookies.map(StoredCookie.init)
            }
        }
        persistAll()
        notifyChange()
    }

    func updateActiveProfile(username: String, avatar: String) {
        guard let mid = activeAccount?.profile.mid else { return }
        updateAccount(mid: mid) { account in
            account.profile.username = username
            account.profile.avatar = avatar
        }
        persistAll()
        notifyChange()
    }

    func refreshActiveAccountProfile() {
        guard let mid = activeMID else { return }
        fetchProfile { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.activeMID == mid else { return }
                switch result {
                case let .success(json):
                    self.updateActiveProfile(username: json["uname"].stringValue,
                                             avatar: json["face"].stringValue)
                case .failure:
                    break
                }
            }
        }
    }

    func syncActiveAccountCookies() {
        guard let mid = activeAccount?.profile.mid else { return }
        let cookies = CookieHandler.shared.currentStoredCookies()
        updateAccount(mid: mid) { account in
            account.cookies = cookies
        }
        persistAll()
    }

    @discardableResult
    func removeAccount(_ account: Account) -> Bool {
        storedAccounts.removeAll { $0.profile.mid == account.profile.mid }
        persistRemoval([account.profile.mid])
        if activeMID == account.profile.mid {
            activeMID = accounts.first?.profile.mid
            persistActiveMID()
            if activeMID == nil {
                CookieHandler.shared.removeCookie()
            } else {
                applyActiveAccountCookies()
            }
        }
        notifyChange()
        return !storedAccounts.isEmpty
    }

    func removeAllAccounts() {
        let mids = storedAccounts.map { $0.profile.mid }
        storedAccounts.removeAll()
        persistRemoval(mids)
        activeMID = nil
        persistActiveMID()
        CookieHandler.shared.removeCookie()
        notifyChange()
    }

    func handleAuthenticationFailure() {
        guard let account = activeAccount else { return }
        _ = removeAccount(account)
    }

    // MARK: - Private helpers

    private func fetchProfile(using token: LoginToken? = nil, completion: @escaping (Result<JSON, RequestError>) -> Void) {
        WebRequest.requestLoginInfo(accessKey: token?.accessToken, complete: completion)
    }

    private func applyActiveAccountCookies() {
        guard let cookies = activeAccount?.cookies else { return }
        CookieHandler.shared.replaceCookies(with: cookies)
    }

    private func persistRemoval(_ mids: [Int]) {
        do {
            try store.remove(mids, keeping: storedAccounts)
        } catch {
            Logger.warn("钥匙串删除失败，已记录待清理账号")
        }
    }

    private func persistAll() {
        do {
            try store.save(storedAccounts)
        } catch {
            Logger.warn("钥匙串更新失败，本次账号变更仅在内存中生效")
        }
        persistActiveMID()
    }

    private func persistActiveMID() {
        Self.token.withLock { $0 = activeAccount?.token }
        if let activeMID {
            storage.set(activeMID, forKey: activeKey)
        } else {
            storage.removeObject(forKey: activeKey)
        }
    }

    private func upsert(account: Account) {
        if let index = storedAccounts.firstIndex(where: { $0.profile.mid == account.profile.mid }) {
            storedAccounts[index] = account
        } else {
            storedAccounts.append(account)
        }
    }

    private func updateAccount(mid: Int, update: (inout Account) -> Void) {
        guard let index = storedAccounts.firstIndex(where: { $0.profile.mid == mid }) else { return }
        update(&storedAccounts[index])
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: AccountManager.didUpdateNotification, object: self)
    }
}
