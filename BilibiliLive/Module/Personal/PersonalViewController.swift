//
//  PersonalViewController.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/8/20.
//

import Kingfisher
import SnapKit
import UIKit

class PersonalViewController: UIViewController, BLTabBarContentVCProtocol {
    struct CellModel {
        let title: String
        let icon: String
        var isDestructive = false
        var contentVC: UIViewController? = nil
        var action: (() -> Void)? = nil
    }

    static func create() -> PersonalViewController {
        return PersonalViewController()
    }

    private let profileButton = BLButton()
    private let avatarImageView = UIImageView()
    private let contentView = UIView()

    private let leftCollectionView: UICollectionView = {
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: BLTheme.Layout.makeSidebarLayout())
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.backgroundColor = .clear
        return collectionView
    }()

    weak var currentViewController: UIViewController?

    var cellModels = [CellModel]()
    private let menuSwitch = MenuSwitchDelay()

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        leftCollectionView.register(BLSettingLineCollectionViewCell.self, forCellWithReuseIdentifier: "cell")
        setupData()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAccountUpdate),
                                               name: AccountManager.didUpdateNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleTabBarPagesDidChange),
                                               name: .tabBarPagesDidChange,
                                               object: nil)
        updateAccountInfo()
        AccountManager.shared.refreshActiveAccountProfile()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupData() {
        menuSwitch.cancel()
        cellModels = [CellModel(title: "设置", icon: "gearshape", contentVC: SettingsViewController())]
        for page in Settings.personalPages {
            let vc = TabBarPageVCFactory.createVC(for: page)
            if page.requirePresentInPersonalPage {
                cellModels.append(CellModel(title: page.title, icon: page.iconName) { [weak self] in
                    self?.present(vc, animated: true)
                })
            } else {
                cellModels.append(CellModel(title: page.title, icon: page.iconName, contentVC: vc))
            }
        }
        cellModels.append(CellModel(title: "登出", icon: "rectangle.portrait.and.arrow.right", isDestructive: true) { [weak self] in
            self?.actionLogout()
        })
        leftCollectionView.reloadData()
        showContent(at: IndexPath(item: 0, section: 0))
    }

    private func showContent(at indexPath: IndexPath) {
        guard let vc = cellModels[indexPath.item].contentVC else { return }
        leftCollectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
        guard currentViewController !== vc else { return }
        currentViewController?.willMove(toParent: nil)
        currentViewController?.view.removeFromSuperview()
        currentViewController?.removeFromParent()

        currentViewController = vc
        addChild(vc)
        contentView.addSubview(vc.view)
        vc.view.makeConstraintsToBindToSuperview()
        vc.didMove(toParent: self)
    }

    func reloadData() {
        (currentViewController as? BLTabBarContentVCProtocol)?.reloadData()
    }

    func actionLogout() {
        let alert = UIAlertController(title: "确定登出？", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "登出", style: .destructive) {
            _ in
            WebRequest.logout {
                ApiRequest.logout { hasRemainingAccount in
                    if hasRemainingAccount {
                        AccountManager.shared.refreshActiveAccountProfile()
                    } else {
                        AppDelegate.shared.showLogin()
                    }
                }
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func handleAccountUpdate() {
        updateAccountInfo()
    }

    @objc private func handleTabBarPagesDidChange() {
        setupData()
    }

    private func updateAccountInfo() {
        let profile = AccountManager.shared.activeAccount?.profile
        profileButton.title = profile?.username ?? "未登录"
        let avatarURL = profile.flatMap { $0.avatar.isEmpty ? nil : URL(string: $0.avatar) }
        avatarImageView.kf.setImage(with: avatarURL,
                                    placeholder: UIImage(systemName: "person.crop.circle.fill"),
                                    options: [.processor(DownsamplingImageProcessor(size: CGSize(width: 80, height: 80)))])
    }

    private func setupUI() {
        view.addSubview(profileButton)
        view.addSubview(leftCollectionView)
        view.addSubview(contentView)
        leftCollectionView.delegate = self
        leftCollectionView.dataSource = self

        // 头像和账号操作共用一个系统按钮，避免同一入口出现两个焦点。
        profileButton.contentHorizontalAlignment = .leading
        profileButton.titleFont = BLTheme.Typography.sidebarTitleSelected
        profileButton.configuration?.titleLineBreakMode = .byTruncatingTail
        profileButton.configuration?.titleAlignment = .leading
        profileButton.configuration?.subtitle = "切换或添加账号"
        profileButton.configuration?.contentInsets = .init(top: 12, leading: 112, bottom: 12, trailing: 24)
        profileButton.onPrimaryAction = { [weak self] _ in
            let controller = AccountSwitcherViewController()
            controller.modalPresentationStyle = .overFullScreen
            self?.present(controller, animated: true)
        }
        profileButton.snp.makeConstraints { make in
            make.leading.equalTo(view.safeAreaLayoutGuide).offset(BLTheme.Layout.sidebarHorizontalPadding)
            make.top.equalTo(view.safeAreaLayoutGuide).offset(16)
            make.width.equalTo(BLTheme.Layout.sidebarWidth - BLTheme.Layout.sidebarHorizontalPadding * 2)
            make.height.equalTo(112)
        }

        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.clipsToBounds = true
        avatarImageView.layer.cornerRadius = 40
        avatarImageView.tintColor = BLTheme.Color.secondaryText
        profileButton.addSubview(avatarImageView)
        avatarImageView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(16)
            make.size.equalTo(80)
            make.centerY.equalToSuperview()
        }

        leftCollectionView.snp.makeConstraints { make in
            make.leading.equalTo(view.safeAreaLayoutGuide)
            make.top.equalTo(profileButton.snp.bottom).offset(12)
            make.width.equalTo(BLTheme.Layout.sidebarWidth)
            make.bottom.equalToSuperview()
        }
        contentView.snp.makeConstraints { make in
            make.leading.equalTo(leftCollectionView.snp.trailing)
            make.top.trailing.bottom.equalToSuperview()
        }
    }
}

extension PersonalViewController: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath) as! BLSettingLineCollectionViewCell
        let model = cellModels[indexPath.item]
        cell.configure(title: model.title, icon: model.icon, destructive: model.isDestructive)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return cellModels.count
    }
}

extension PersonalViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        menuSwitch.cancel()
        if let action = cellModels[indexPath.item].action {
            // UICollectionView 已选中了动作行，弹窗或全屏页面不应改变右侧内容的勾选状态。
            if let index = cellModels.firstIndex(where: { $0.contentVC === currentViewController }) {
                collectionView.selectItem(at: IndexPath(item: index, section: 0), animated: false, scrollPosition: [])
            }
            action()
        } else {
            showContent(at: indexPath)
        }
    }

    func collectionView(_ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        menuSwitch.focusChanged(in: collectionView, to: context.nextFocusedIndexPath) { [weak self] next in
            // 仅切换内嵌页面，全屏入口和登出仍需确认。
            self?.showContent(at: next)
        }
    }
}

class EmptyViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let label = UILabel()
        label.text = "暂无内容"
        BLTheme.Typography.apply(BLTheme.Typography.bodyMedium, to: label, color: BLTheme.Color.secondaryText)
        view.addSubview(label)
        label.makeConstraintsBindToCenterOfSuperview()
    }
}
