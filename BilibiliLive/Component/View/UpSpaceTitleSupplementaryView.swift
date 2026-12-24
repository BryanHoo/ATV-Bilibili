//
//  UpSpaceTitleSupplementaryView.swift
//  BilibiliLive
//
//  Created by bitxeno on 2025/11/27.
//

import SnapKit
import UIKit

class UpSpaceTitleSupplementaryView: UICollectionReusableView {
    let imageView = UIImageView()
    let nameLabel = UILabel()
    let despLabel = UILabel()
    let followButton = BLCustomButton()
    let blockButton = BLCustomButton()
    let sortButton = BLCustomButton()
    private let focusGuide = UIFocusGuide()

    var onFollowTapped: ((Bool) -> Void)?
    var onBlockTapped: ((Bool) -> Void)?
    var onSortTapped: ((Bool) -> Void)?
    var mid: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    private func setupUI() {
        addSubview(imageView)
        addSubview(nameLabel)
        addSubview(despLabel)

        let actionsStack = UIStackView(arrangedSubviews: [sortButton, followButton, blockButton])
        actionsStack.axis = .horizontal
        actionsStack.alignment = .center
        actionsStack.spacing = 16
        addSubview(actionsStack)
        addLayoutGuide(focusGuide)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 52
        imageView.backgroundColor = BLTheme.Color.mediaPlaceholder

        imageView.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.top.equalToSuperview().offset(8)
            make.bottom.equalToSuperview().offset(-24)
            make.size.equalTo(104)
        }

        nameLabel.snp.makeConstraints { make in
            make.top.equalTo(imageView).offset(6)
            make.leading.equalTo(imageView.snp.trailing).offset(24)
            make.trailing.lessThanOrEqualTo(actionsStack.snp.leading).offset(-32)
        }

        despLabel.snp.makeConstraints { make in
            make.leading.equalTo(nameLabel)
            make.top.equalTo(nameLabel.snp.bottom).offset(12)
            make.trailing.lessThanOrEqualTo(actionsStack.snp.leading).offset(-32)
        }

        actionsStack.snp.makeConstraints { make in
            make.trailing.equalToSuperview()
            make.centerY.equalTo(imageView)
        }

        for button in [sortButton, followButton, blockButton] {
            button.snp.makeConstraints { make in
                make.width.equalTo(88)
                make.height.equalTo(76)
            }
        }

        BLTheme.Typography.apply(BLTheme.Typography.sectionTitle, to: nameLabel, color: BLTheme.Color.primaryText)
        BLTheme.Typography.apply(BLTheme.Typography.caption, to: despLabel, color: BLTheme.Color.secondaryText)
        despLabel.numberOfLines = 2

        followButton.accessibilityLabel = "关注"
        followButton.image = UIImage(systemName: "heart")
        followButton.onImage = UIImage(systemName: "heart.fill")
        followButton.onPrimaryAction = { [weak self] _ in
            self?.followButtonTapped()
        }

        blockButton.accessibilityLabel = "拉黑"
        blockButton.image = UIImage(systemName: "slash.circle")
        blockButton.onImage = UIImage(systemName: "person.crop.circle.badge.minus")
        blockButton.onPrimaryAction = { [weak self] _ in
            self?.blockButtonTapped()
        }

        // isOn = 按播放量排序，off = 按最新发布
        sortButton.accessibilityLabel = "按播放量排序"
        sortButton.image = UIImage(systemName: "clock")
        sortButton.onImage = UIImage(systemName: "flame.fill")
        sortButton.onPrimaryAction = { [weak self] _ in
            self?.sortButtonTapped()
        }

        focusGuide.preferredFocusEnvironments = [sortButton, followButton, blockButton]
        focusGuide.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.top.bottom.equalTo(actionsStack)
            make.trailing.equalTo(actionsStack.snp.leading)
        }
    }

    @objc private func sortButtonTapped() {
        sortButton.isOn.toggle()
        onSortTapped?(sortButton.isOn)
    }

    @objc private func followButtonTapped() {
        followButton.isOn.toggle()
        onFollowTapped?(followButton.isOn)

        if let mid = mid {
            WebRequest.follow(mid: mid, follow: followButton.isOn)
        }
    }

    @objc private func blockButtonTapped() {
        blockButton.isOn.toggle()

        if let mid = mid {
            WebRequest.block(mid: mid, block: blockButton.isOn) { [weak self] _ in
                guard let self else { return }
                self.onBlockTapped?(self.blockButton.isOn)
            }
        }
    }
}
