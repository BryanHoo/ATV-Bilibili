//
//  FeedCollectionViewCell.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/20.
//

import Kingfisher
import MarqueeLabel
import TVUIKit
import UIKit

/// 内容卡片：保持纯净 16:9 封面与清晰排版层级，绝不对内容卡片套用 Liquid Glass。
class FeedCollectionViewCell: BLMotionCollectionViewCell {
    var onLongPress: (() -> Void)?
    var styleOverride: FeedDisplayStyle? { didSet { if oldValue != styleOverride { updateStyle() } }}

    private let titleLabel = MarqueeLabel()
    private let upLabel = UILabel()
    private let imageView = UIImageView()
    private let infoView = UIView()
    private let avatarView = UIImageView()
    private let overlayView = BLOverlayView()

    override var focusShadowRect: CGRect? { imageView.frame }

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.cardScale
        let longpress = UILongPressGestureRecognizer(target: self, action: #selector(actionLongPress(sender:)))
        addGestureRecognizer(longpress)

        contentView.addSubview(imageView)
        imageView.snp.makeConstraints { make in
            make.leading.trailing.top.equalToSuperview()
            make.height.equalTo(imageView.snp.width).dividedBy(BLTheme.Layout.mediaAspectRatio)
        }
        imageView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
        imageView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.backgroundColor = BLTheme.Color.mediaPlaceholder

        contentView.addSubview(overlayView)
        overlayView.snp.makeConstraints { make in
            make.edges.equalTo(imageView)
        }
        overlayView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
        overlayView.clipsToBounds = true

        contentView.addSubview(infoView)
        infoView.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(imageView.snp.bottom).offset(12)
        }

        let hStackView = UIStackView()
        let stackView = UIStackView()
        infoView.addSubview(hStackView)
        hStackView.addArrangedSubview(avatarView)
        hStackView.addArrangedSubview(stackView)
        hStackView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.bottom.equalToSuperview().priority(.high)
            make.height.equalTo(stackView.snp.height)
        }

        hStackView.alignment = .top
        hStackView.spacing = 12
        avatarView.backgroundColor = .clear
        avatarView.snp.makeConstraints { make in
            make.width.equalTo(avatarView.snp.height)
            make.height.equalTo(stackView.snp.height).multipliedBy(0.72)
        }
        stackView.setContentHuggingPriority(.required, for: .vertical)
        avatarView.setContentHuggingPriority(.defaultLow, for: .vertical)
        avatarView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        avatarView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        avatarView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        stackView.axis = .vertical
        stackView.addArrangedSubview(titleLabel)
        stackView.addArrangedSubview(upLabel)
        stackView.alignment = .leading
        stackView.spacing = 6
        stackView.setContentHuggingPriority(.required, for: .vertical)

        titleLabel.holdScrolling = true
        titleLabel.textColor = BLTheme.Color.primaryText
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.setContentHuggingPriority(.required, for: .vertical)
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        titleLabel.fadeLength = 60

        upLabel.textColor = BLTheme.Color.secondaryText
        upLabel.adjustsFontForContentSizeCategory = true
        upLabel.lineBreakMode = .byTruncatingTail
        upLabel.setContentHuggingPriority(.required, for: .vertical)
        upLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    func setup(data: any DisplayData) {
        titleLabel.text = data.title
        if let overlay = data.overlay {
            overlayView.isHidden = false
            overlayView.configure(overlay)
        } else {
            overlayView.isHidden = true
        }
        let metaText = [data.ownerName, data.date].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        upLabel.text = metaText
        accessibilityLabel = [data.title, metaText].filter { !$0.isEmpty }.joined(separator: "，")

        let cover = data.pic.flatMap { url in
            url.scheme == nil ? URL(string: "https:\(url.absoluteString)") : url
        }
        // 详情页使用相同尺寸的处理结果，列表不再额外缓存原图。
        imageView.kf.setImage(with: cover, options: [.processor(DownsamplingImageProcessor(size: CGSize(width: 360, height: 202)))])
        let avatar = data.avatar(size: 240)
        avatarView.isHidden = avatar == nil
        // 多个独立 processor 选项会互相覆盖，先降采样再裁圆。
        let processor = DownsamplingImageProcessor(size: CGSize(width: 80, height: 80))
            .append(another: RoundCornerImageProcessor(radius: .widthFraction(0.5)))
        avatarView.kf.setImage(with: avatar, options: [.processor(processor), .cacheSerializer(FormatIndicatedCacheSerializer.png)])
        updateStyle()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isFocused {
            startScroll()
        } else {
            stopScroll()
        }
    }

    private func startScroll() {
        titleLabel.holdScrolling = false
        titleLabel.restartLabel()
    }

    private func stopScroll() {
        titleLabel.shutdownLabel()
        titleLabel.holdScrolling = true
    }

    private func updateStyle() {
        let style = styleOverride ?? Settings.displayStyle
        titleLabel.font = style.titleFont
        upLabel.font = style.upFont
    }

    @objc private func actionLongPress(sender: UILongPressGestureRecognizer) {
        guard sender.state == .began else { return }
        onLongPress?()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onLongPress = nil
        imageView.kf.cancelDownloadTask()
        avatarView.kf.cancelDownloadTask()
        imageView.image = nil
        avatarView.image = nil
        stopScroll()
    }
}

extension FeedDisplayStyle {
    var fractionalWidth: CGFloat {
        switch self {
        case .large, .sideBar:
            return 1.0 / 3.0
        case .normal:
            return 0.25
        }
    }

    var fractionalHeight: CGFloat {
        switch self {
        case .large:
            return fractionalWidth / 1.5
        case .normal:
            return fractionalWidth / 1.5
        case .sideBar:
            return fractionalWidth / 1.15
        }
    }

    var heightEstimated: CGFloat {
        switch self {
        case .large:
            return 440
        case .normal, .sideBar:
            return 350
        }
    }

    var titleFont: UIFont {
        switch self {
        case .large:
            return BLTheme.Typography.cardTitleLarge
        case .normal:
            return BLTheme.Typography.cardTitle
        case .sideBar:
            return BLTheme.Typography.cardTitleCompact
        }
    }

    var upFont: UIFont {
        switch self {
        case .large:
            return BLTheme.Typography.subtitle
        case .normal, .sideBar:
            return BLTheme.Typography.caption
        }
    }
}
