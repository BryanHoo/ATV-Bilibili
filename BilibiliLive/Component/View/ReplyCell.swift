//
// Created by Yam on 2024/6/9.
//

import Kingfisher
import SnapKit
import UIKit

/// 评论内容卡片：属于内容展示层，使用纯净内容底板与焦点抬升，不套用 Liquid Glass。
class ReplyCell: BLMotionCollectionViewCell {
    class var identifier: String {
        String(describing: Self.self)
    }

    private let cardSurface = UIView()
    private let avatarImageView = UIImageView()
    private let userNameLabel = UILabel()
    private let contenLabel = UILabel()

    override var focusShadowCornerRadius: CGFloat { BLTheme.Radius.contentCard }
    override var focusShadowRect: CGRect? { bounds }

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.tileScale

        cardSurface.backgroundColor = BLTheme.Color.contentCardSurface
        cardSurface.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.contentCard))
        cardSurface.clipsToBounds = true
        contentView.addSubview(cardSurface)
        cardSurface.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.clipsToBounds = true
        avatarImageView.layer.cornerRadius = 26
        avatarImageView.backgroundColor = BLTheme.Color.mediaPlaceholder

        BLTheme.Typography.apply(BLTheme.Typography.subtitle, to: userNameLabel, color: BLTheme.Color.secondaryText)
        userNameLabel.lineBreakMode = .byTruncatingTail

        BLTheme.Typography.apply(BLTheme.Typography.body, to: contenLabel, color: BLTheme.Color.primaryText)
        contenLabel.textAlignment = .left
        contenLabel.numberOfLines = 0
        contenLabel.lineBreakMode = .byTruncatingTail

        let headerStack = UIStackView(arrangedSubviews: [avatarImageView, userNameLabel])
        headerStack.axis = .horizontal
        headerStack.alignment = .center
        headerStack.spacing = 14

        cardSurface.addSubview(headerStack)
        cardSurface.addSubview(contenLabel)

        avatarImageView.snp.makeConstraints { make in
            make.size.equalTo(52)
        }

        headerStack.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview().inset(24)
        }

        contenLabel.snp.makeConstraints { make in
            make.top.equalTo(headerStack.snp.bottom).offset(16)
            make.leading.trailing.equalToSuperview().inset(24)
            make.bottom.lessThanOrEqualToSuperview().inset(24)
        }

        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        cardSurface.backgroundColor = state.isFocused
            ? BLTheme.Color.contentCardFocusedSurface
            : BLTheme.Color.contentCardSurface
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarImageView.kf.cancelDownloadTask()
        avatarImageView.image = nil
        userNameLabel.text = nil
        contenLabel.attributedText = nil
        contenLabel.text = nil
    }

    func config(replay: Replys.Reply) {
        let processor = DownsamplingImageProcessor(size: CGSize(width: 104, height: 104))
            .append(another: RoundCornerImageProcessor(radius: .widthFraction(0.5)))
        avatarImageView.kf.setImage(
            with: URL(string: replay.member.avatar),
            options: [
                .processor(processor),
                .cacheSerializer(FormatIndicatedCacheSerializer.png),
            ]
        )
        userNameLabel.text = replay.member.uname
        if let attr = replay.createAttributedString(displayView: contenLabel) {
            contenLabel.attributedText = attr
        } else {
            contenLabel.text = replay.content.message
        }
        accessibilityLabel = "\(replay.member.uname)：\(replay.content.message)"
    }
}
