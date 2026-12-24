//
//  SceneDelegate.swift
//  BilibiliLive
//

import Kingfisher
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        startSession()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // 保留磁盘缓存和界面正在使用的图片，释放其余解码缓存。
        ImageCache.default.clearMemoryCache()
    }

    private func startSession() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await AccountManager.shared.bootstrap()
            } catch {
                let alert = UIAlertController(title: "无法读取账号", message: "账号数据已保留，请稍后重试。", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "重试", style: .default) { [weak self] _ in self?.startSession() })
                window?.rootViewController?.present(alert, animated: true)
                return
            }
            WebRequest.requestIndex()
            if ApiRequest.isLogin() {
                if let expireDate = ApiRequest.getToken()?.expireDate {
                    let now = Date()
                    if expireDate.timeIntervalSince(now) < 60 * 60 * 30 {
                        ApiRequest.refreshToken()
                    }
                } else {
                    ApiRequest.refreshToken()
                }
                showTabBar()
            } else {
                showLogin()
            }
        }
    }

    func showLogin() {
        replaceRootViewController(with: LoginViewController.create(), animated: false)
    }

    func showTabBar() {
        replaceRootViewController(with: BLTabBarViewController(), animated: false)
    }

    func resetTabBar() {
        replaceRootViewController(with: BLTabBarViewController(), animated: true)
    }

    private func replaceRootViewController(with viewController: UIViewController, animated: Bool) {
        guard let window else { return }
        if animated, let snapshot = window.snapshotView(afterScreenUpdates: false) {
            window.rootViewController = viewController
            window.makeKeyAndVisible()
            viewController.view.addSubview(snapshot)
            UIView.animate(withDuration: 0.25, animations: {
                snapshot.alpha = 0
            }, completion: { _ in
                snapshot.removeFromSuperview()
            })
        } else {
            window.rootViewController = viewController
            window.makeKeyAndVisible()
        }
    }
}
