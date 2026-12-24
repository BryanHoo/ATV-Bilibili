//
//  FeedFlowListCell.swift
//  BilibiliLive
//

import Kingfisher
import SnapKit
import UIKit

final class FeedFlowListCell: BLControlCollectionViewCell {
    static let reuseID = String(describing: FeedFlowListCell.self)

    var onLongPress: (() -> Void)?

    // 列表浮在播放画面上，非焦点行保留稳定的压暗底板，避免白色画面冲淡文字。
    override var surfaceRole: SurfaceRole { .overlayRow }

    private let currentIndicator = UIImageView(image: UIImage(systemName: "play.fill"))
    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let overlayView = BLOverlayView()

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.tileScale
        let longpress = UILongPressGestureRecognizer(target: self, action: #selector(actionLongPress(sender:)))
        addGestureRecognizer(longpress)

        overrideUserInterfaceStyle = .dark
        contentView.addSubview(imageView)
        imageView.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview().inset(14)
            make.width.equalTo(170)
        }
        imageView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
        imageView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.backgroundColor = BLTheme.Color.mediaPlaceholder

        imageView.addSubview(overlayView)
        overlayView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        overlayView.fontSize = 18

        contentView.addSubview(titleLabel)
        currentIndicator.tintColor = BLTheme.Color.primaryText
        currentIndicator.contentMode = .scaleAspectFit
        currentIndicator.setContentHuggingPriority(.required, for: .horizontal)
        currentIndicator.preferredSymbolConfiguration = .init(pointSize: 16, weight: .semibold)
        let metaRow = UIStackView(arrangedSubviews: [currentIndicator, metaLabel])
        metaRow.alignment = .center
        metaRow.spacing = 8
        contentView.addSubview(metaRow)

        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(16)
            make.leading.equalTo(imageView.snp.trailing).offset(18)
            make.trailing.equalToSuperview().offset(-18)
        }
        BLTheme.Typography.apply(BLTheme.Typography.cardTitleCompact, to: titleLabel, color: BLTheme.Color.primaryText)
        titleLabel.numberOfLines = 2

        metaRow.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.trailing.equalTo(titleLabel)
            make.bottom.equalToSuperview().offset(-16)
        }
        BLTheme.Typography.apply(BLTheme.Typography.caption, to: metaLabel, color: BLTheme.Color.secondaryText)
        metaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    func configure(with item: FeedFlowItem) {
        titleLabel.text = item.title
        metaLabel.text = item.listMetaText
        accessibilityLabel = [item.title, item.listMetaText].filter { !$0.isEmpty }.joined(separator: "，")

        // 侧栏封面宽 170pt，沿用首页的双倍尺寸和处理器，复用同一份缩略图缓存。
        imageView.kf.cancelDownloadTask()
        imageView.kf.setImage(with: item.coverURL, options: [
            .processor(DownsamplingImageProcessor(size: CGSize(width: 360, height: 202))),
        ])

        var leftItems = [DisplayOverlay.DisplayOverlayItem]()
        var rightItems = [DisplayOverlay.DisplayOverlayItem]()
        if !item.viewCountText.isEmpty && !item.viewCountText.contains(":") {
            leftItems.append(DisplayOverlay.DisplayOverlayItem(icon: "play.rectangle",
                                                               text: item.viewCountText.replacingOccurrences(of: "观看", with: "")))
        } else if !item.danmakuCountText.isEmpty && !item.danmakuCountText.contains(":") {
            leftItems.append(DisplayOverlay.DisplayOverlayItem(icon: "play.rectangle",
                                                               text: item.danmakuCountText.replacingOccurrences(of: "观看", with: "")))
        }
        if !item.durationText.isEmpty {
            rightItems.append(DisplayOverlay.DisplayOverlayItem(icon: nil, text: item.durationText))
        }

        overlayView.configure(DisplayOverlay(leftItems: leftItems, rightItems: rightItems))
        overlayView.isHidden = leftItems.isEmpty && rightItems.isEmpty
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        // 离开列表时保留当前预览标记，玻璃始终只跟随真实焦点。
        currentIndicator.isHidden = !state.isSelected || state.isFocused
    }

    @objc private func actionLongPress(sender: UILongPressGestureRecognizer) {
        guard sender.state == .began else { return }
        onLongPress?()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.kf.cancelDownloadTask()
        onLongPress = nil
    }
}
