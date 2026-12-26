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
class BLTabBarViewController: UITabBarController, UIGestureRecognizerDelegate {
    private let firstItem = IndexPath(item: 0, section: 0)
    private weak var backFocusTarget: UICollectionViewCell?

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let backFocusTarget { return [backFocusTarget] }
        return super.preferredFocusEnvironments
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let back = UITapGestureRecognizer(target: self, action: #selector(focusFirstItem))
        back.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        back.delegate = self
        view.addGestureRecognizer(back)

        Settings.bootstrapTabBarPlacementModelIfNeeded()
        NotificationCenter.default.addObserver(self, selector: #selector(handleTabBarPagesDidChange), name: .tabBarPagesDidChange, object: nil)
        reloadTabs(animated: false)
        // 推荐、搜索等列表本身不带观看进度。进入主界面时共用一份最近历史，避免逐卡请求。
        if !(selectedViewController is HistoryViewController) {
            WebRequest.requestHistory(complete: nil)
        }
    }

    private var listToReset: UICollectionView? {
        // 仅处理当前 Tab 的内容列表，避免返回时误切侧栏分类或拦截全屏页面的关闭操作。
        guard let cell = UIFocusSystem.focusSystem(for: self)?.focusedItem as? BLMotionCollectionViewCell,
              !(cell is BLSettingLineCollectionViewCell),
              let content = selectedViewController?.viewIfLoaded, cell.isDescendant(of: content),
              let list = cell.superview as? UICollectionView,
              let index = list.indexPath(for: cell), index != firstItem,
              list.numberOfSections > 0, list.numberOfItems(inSection: 0) > 0 else { return nil }
        return list
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // 首项和列表外的返回键仍由 tvOS 处理，让焦点回到当前 Tab。
        listToReset != nil
    }

    @objc private func focusFirstItem() {
        guard let list = listToReset else { return }
        // 首项可能已离屏，先完成布局，再只为本次焦点更新指定目标。
        list.scrollToItem(at: firstItem, at: .top, animated: false)
        list.layoutIfNeeded()
        guard let cell = list.cellForItem(at: firstItem) else { return }
        backFocusTarget = cell
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        backFocusTarget = nil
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
