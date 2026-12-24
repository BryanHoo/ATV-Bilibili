//
//  BLTabBarViewController.swift
//  BilibiliLive
//
//  Created by Etan Chen on 2021/4/5.
//

import UIKit

protocol BLTabBarContentVCProtocol {
    func reloadData()
}

final class MenuSwitchDelay: DelayWork {
    init() {
        super.init(delay: 0.25)
    }

    // 离开侧栏或继续移动都会取消待切换项；等待结束后再次确认焦点，避免加载已离开的页面。
    func focusChanged(in collectionView: UICollectionView, to indexPath: IndexPath?, select: @escaping @MainActor (IndexPath) -> Void) {
        cancel()
        guard Settings.sideMenuAutoSelectChange, let indexPath else { return }
        submit { [weak collectionView] in
            guard Settings.sideMenuAutoSelectChange, let collectionView, collectionView.window != nil,
                  collectionView.cellForItem(at: indexPath)?.isFocused == true else { return }
            select(indexPath)
        }
    }
}

// tvOS 会在焦点停留后选中 Tab。拦截选中再手动切换会使焦点回跳，顶部直接使用系统行为。
class BLTabBarViewController: UITabBarController {
    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Settings.bootstrapTabBarPlacementModelIfNeeded()
        NotificationCenter.default.addObserver(self, selector: #selector(handleTabBarPagesDidChange), name: .tabBarPagesDidChange, object: nil)
        reloadTabs(animated: false)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesEnded(presses, with: event)
        guard let buttonPress = presses.first?.type else { return }
        if buttonPress == .playPause {
            if let reloadVC = topMostViewController() as? BLTabBarContentVCProtocol {
                print("send reload to \(reloadVC)")
                reloadVC.reloadData()
            }
        }
    }

    @objc private func handleTabBarPagesDidChange() {
        reloadTabs(animated: false)
    }

    private func reloadTabs(animated: Bool) {
        // 首次加载优先进入推荐，调整布局时保留当前页。
        let targetPage = selectedViewController?.tabBarItem.accessibilityIdentifier ?? TabBarPage.feed.rawValue
        let pages = Settings.tabBarPages
        let controllers = pages.map { TabBarPageVCFactory.createVC(for: $0) }
        setViewControllers(controllers, animated: animated)
        selectedIndex = pages.firstIndex(where: { $0.rawValue == targetPage }) ?? 0
    }
}
