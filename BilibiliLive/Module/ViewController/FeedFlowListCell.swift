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

    // 列表浮在播放画面上，非焦点行保留稳定的暗底，避免白色画面冲淡文字。
    override var unfocusedBackgroundColor: UIColor { FeedFlowBrowserViewController.overlayBackgroundColor }

    private let currentIndicator = UIImageView(image: UIImage(systemName: "play.fill"))
    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let overlayView = BLOverlayView()

    override func setup() {
        super.setup()
        scaleFactor = 1.06
        let longpress = UILongPressGestureRecognizer(target: self, action: #selector(actionLongPress(sender:)))
        addGestureRecognizer(longpress)

        overrideUserInterfaceStyle = .dark
        contentView.addSubview(imageView)
        imageView.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview().inset(14)
            make.width.equalTo(170)
        }
        imageView.layer.cornerRadius = 14
        imageView.layer.cornerCurve = .continuous
        imageView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill

        imageView.addSubview(overlayView)
        overlayView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        overlayView.fontSize = 14

        contentView.addSubview(titleLabel)
        currentIndicator.tintColor = .label
        currentIndicator.contentMode = .scaleAspectFit
        currentIndicator.setContentHuggingPriority(.required, for: .horizontal)
        currentIndicator.preferredSymbolConfiguration = .init(pointSize: 16)
        let metaRow = UIStackView(arrangedSubviews: [currentIndicator, metaLabel])
        metaRow.alignment = .center
        metaRow.spacing = 8
        contentView.addSubview(metaRow)

        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(18)
            make.leading.equalTo(imageView.snp.trailing).offset(18)
            make.trailing.equalToSuperview().offset(-18)
        }
        titleLabel.font = .systemFont(ofSize: 28, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 2

        metaRow.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.trailing.equalTo(titleLabel)
            make.bottom.equalToSuperview().offset(-18)
        }
        metaLabel.font = .systemFont(ofSize: 22, weight: .medium)
        metaLabel.textColor = UIColor.label.withAlphaComponent(0.85)
        metaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    func configure(with item: FeedFlowItem) {
        titleLabel.text = item.title
        metaLabel.text = item.listMetaText

        imageView.kf.setImage(with: item.coverURL)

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
        onLongPress = nil
    }
}
