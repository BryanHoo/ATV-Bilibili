import Kingfisher
import UIKit

final class AccountSwitcherViewController: UIViewController {
    private enum Section: Int, CaseIterable {
        case accounts
        case actions
    }

    private let containerView = UIVisualEffectView(effect: BLTheme.Material.makePanelBlurEffect())
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let closeButton = BLButton()
    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = BLTheme.Spacing.gridRowGap
        layout.minimumInteritemSpacing = BLTheme.Spacing.gridColumnGapCompact
        layout.sectionInset = UIEdgeInsets(top: 32, left: 60, bottom: 40, right: 60)
        layout.itemSize = CGSize(width: 300, height: 320)
        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.remembersLastFocusedIndexPath = true
        collection.register(AccountSwitcherCell.self, forCellWithReuseIdentifier: AccountSwitcherCell.reuseIdentifier)
        collection.register(AccountSwitcherAddCell.self, forCellWithReuseIdentifier: AccountSwitcherAddCell.reuseIdentifier)
        collection.dataSource = self
        collection.delegate = self
        return collection
    }()

    private var accounts: [AccountManager.Account] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = BLTheme.Color.modalBackdrop
        setupContainer()
        setupHeader()
        setupCollectionView()
        reloadData()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAccountUpdate),
                                               name: AccountManager.didUpdateNotification,
                                               object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        return [collectionView]
    }

    private func setupContainer() {
        containerView.overrideUserInterfaceStyle = .dark
        containerView.clipsToBounds = true
        containerView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.panel))
        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)
        NSLayoutConstraint.activate([
            containerView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            containerView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            containerView.widthAnchor.constraint(equalToConstant: 1100),
            containerView.heightAnchor.constraint(equalToConstant: 720),
        ])
    }

    private func setupHeader() {
        let contentView = containerView.contentView
        titleLabel.text = "账号管理"
        BLTheme.Typography.apply(BLTheme.Typography.pageTitle, to: titleLabel, color: BLTheme.Color.primaryText)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.text = "快速切换登录账号或添加新的账号"
        BLTheme.Typography.apply(BLTheme.Typography.subtitle, to: subtitleLabel, color: BLTheme.Color.secondaryText)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        closeButton.title = "关闭"
        closeButton.titleFont = BLTheme.Typography.subtitle
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.onPrimaryAction = { [weak self] _ in
            self?.closeTapped()
        }

        contentView.addSubview(titleLabel)
        contentView.addSubview(subtitleLabel)
        contentView.addSubview(closeButton)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 60),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 50),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),

            closeButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -60),
            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
        ])
    }

    private func setupCollectionView() {
        let contentView = containerView.contentView
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 30),
        ])
    }

    private func reloadData() {
        accounts = AccountManager.shared.accounts
        collectionView.reloadData()
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    @objc private func handleAccountUpdate() {
        reloadData()
    }

    private func presentLogin() {
        dismiss(animated: true) {
            AppDelegate.shared.showLogin()
        }
    }

    private func switchToAccount(_ account: AccountManager.Account) {
        let currentMID = AccountManager.shared.activeAccount?.profile.mid
        AccountManager.shared.setActiveAccount(account)
        dismiss(animated: true) {
            if currentMID == account.profile.mid {
                AccountManager.shared.refreshActiveAccountProfile()
            } else {
                AppDelegate.shared.resetTabBar()
            }
        }
    }
}

extension AccountSwitcherViewController: UICollectionViewDataSource {
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        Section.allCases.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        guard let section = Section(rawValue: section) else { return 0 }
        switch section {
        case .accounts:
            return accounts.count
        case .actions:
            return 1
        }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let section = Section(rawValue: indexPath.section) else { return UICollectionViewCell() }
        switch section {
        case .accounts:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: AccountSwitcherCell.reuseIdentifier, for: indexPath) as! AccountSwitcherCell
            let account = accounts[indexPath.item]
            cell.configure(with: account, active: account.profile.mid == AccountManager.shared.activeAccount?.profile.mid)
            return cell
        case .actions:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: AccountSwitcherAddCell.reuseIdentifier, for: indexPath) as! AccountSwitcherAddCell
            return cell
        }
    }
}

extension AccountSwitcherViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let section = Section(rawValue: indexPath.section) else { return }
        switch section {
        case .accounts:
            let account = accounts[indexPath.item]
            guard account.profile.mid != AccountManager.shared.activeAccount?.profile.mid else { return }
            switchToAccount(account)
        case .actions:
            presentLogin()
        }
    }
}

private final class AccountSwitcherCell: BLControlCollectionViewCell {
    static let reuseIdentifier = "AccountSwitcherCell"

    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    private let badgeLabel = UILabel()

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarView.image = nil
        badgeLabel.isHidden = true
        avatarView.backgroundColor = .clear
        avatarView.tintColor = nil
    }

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.tileScale

        avatarView.translatesAutoresizingMaskIntoConstraints = false
        avatarView.contentMode = .scaleAspectFill
        avatarView.layer.cornerRadius = 80
        avatarView.clipsToBounds = true

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        BLTheme.Typography.apply(BLTheme.Typography.cardTitle, to: nameLabel, color: BLTheme.Color.primaryText)
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 2

        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.text = "当前使用"
        BLTheme.Typography.apply(BLTheme.Typography.badge, to: badgeLabel, color: BLTheme.Color.onMediaText)
        badgeLabel.backgroundColor = BLTheme.Color.accentSecondary
        badgeLabel.cornerConfiguration = .capsule()
        badgeLabel.clipsToBounds = true
        badgeLabel.textAlignment = .center
        badgeLabel.isHidden = true
        isAccessibilityElement = true
        accessibilityTraits = .button

        contentView.addSubview(avatarView)
        contentView.addSubview(nameLabel)
        contentView.addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            avatarView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            avatarView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 36),
            avatarView.widthAnchor.constraint(equalToConstant: 160),
            avatarView.heightAnchor.constraint(equalTo: avatarView.widthAnchor),

            nameLabel.topAnchor.constraint(equalTo: avatarView.bottomAnchor, constant: 24),
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            badgeLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 16),
            badgeLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            badgeLabel.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    func configure(with account: AccountManager.Account, active: Bool) {
        nameLabel.text = account.profile.username
        accessibilityLabel = account.profile.username
        accessibilityValue = active ? "当前使用" : nil
        if let url = URL(string: account.profile.avatar), !account.profile.avatar.isEmpty {
            avatarView.kf.setImage(with: url)
        } else {
            avatarView.image = UIImage(systemName: "person.crop.circle.fill")
            avatarView.tintColor = BLTheme.Color.secondaryText
            avatarView.backgroundColor = BLTheme.Color.mediaPlaceholder
        }
        badgeLabel.isHidden = !active
    }
}

private final class AccountSwitcherAddCell: BLControlCollectionViewCell {
    static let reuseIdentifier = "AccountSwitcherAddCell"

    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.tileScale

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.image = UIImage(systemName: "plus.circle.fill")
        iconView.tintColor = BLTheme.Color.accentSecondary

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "添加账号"
        BLTheme.Typography.apply(BLTheme.Typography.cardTitle, to: titleLabel, color: BLTheme.Color.primaryText)
        titleLabel.textAlignment = .center
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "添加账号"

        contentView.addSubview(iconView)
        contentView.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 80),
            iconView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 120),
            iconView.heightAnchor.constraint(equalTo: iconView.widthAnchor),

            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 24),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }
}
