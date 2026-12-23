//
//  CookieManager.swift
//  BilibiliLive
//
//  Created by Etan Chen on 2021/3/28.
//

import Foundation

class CookieHandler {
    static let shared: CookieHandler = .init()

    let cookieStorage = HTTPCookieStorage.shared

    func getCookie(forURL url: String) -> [HTTPCookie] {
        let computedUrl = URL(string: url)
        let cookies = cookieStorage.cookies(for: computedUrl!) ?? []
        return cookies
    }

    func currentStoredCookies() -> [StoredCookie] {
        cookieStorage.cookies?.map(StoredCookie.init) ?? []
    }

    func replaceCookies(with cookies: [StoredCookie]) {
        removeCookie()
        cookies.compactMap { $0.makeHTTPCookie() }.forEach { cookieStorage.setCookie($0) }
    }

    func backupCookies() {
        DispatchQueue.main.async { AccountManager.shared.syncActiveAccountCookies() }
    }

    func removeCookie() {
        for cookie in cookieStorage.cookies ?? [] {
            cookieStorage.deleteCookie(cookie)
        }
    }

    func saveCookie(list: [HTTPCookie], syncWithAccount: Bool = true) {
        removeCookie()
        list.forEach({ cookieStorage.setCookie($0) })
        if syncWithAccount {
            backupCookies()
        }
    }

    func csrf() -> String? {
        let cookies = getCookie(forURL: "https://bilibili.com")
        return cookies.first(where: { $0.name == "bili_jct" })?.value
    }

    func buvid3() -> String {
        let cookies = getCookie(forURL: "https://bilibili.com")
        return cookies.first(where: { $0.name == "buvid3" })?.value ?? ""
    }
}
