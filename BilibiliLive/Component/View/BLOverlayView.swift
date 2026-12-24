//
//  BLOverlayView.swift
//  BilibiliLive
//
//  Created by bitxeno on 2025/11/24.
//

import SnapKit
import UIKit

class BLOverlayView: UIView {
    // MARK: - UI Elements

    var fontSize: CGFloat = 21

    // 1. 底部三段平滑渐变遮罩，仅增强画面上的文字可读性，不引入玻璃模糊。
    private let gradientLayer: CAGradientLayer = {
        let layer = CAGradientLayer()
        layer.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.28).cgColor,
            UIColor.black.withAlphaComponent(0.72).cgColor,
        ]
        layer.locations = [0.0, 0.48, 1.0]
        return layer
    }()

    // 2. 左侧容器
    private let leftStackView: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 12
        stack.alignment = .center
        return stack
    }()

    // 3. 右侧容器
    private let rightStackView: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 12
        stack.alignment = .center
        return stack
    }()

    // 4. 右上角角标容器
    private let badgeContainer: UIView = {
        let view = UIView()
        view.backgroundColor = BLTheme.Color.accent
        view.layer.cornerRadius = BLTheme.Radius.badge
        view.layer.cornerCurve = .continuous
        view.layer.maskedCorners = [.layerMinXMaxYCorner]
        view.layer.masksToBounds = true
        view.isHidden = true
        return view
    }()

    private let badgeLabel: UILabel = {
        let label = UILabel()
        BLTheme.Typography.apply(BLTheme.Typography.badge, to: label, color: BLTheme.Color.onMediaText)
        label.textAlignment = .center
        return label
    }()

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
        setupConstraints()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Lifecycle

    override func layoutSubviews() {
        super.layoutSubviews()
        let gradientHeight = min(bounds.height * 0.55, 72)
        gradientLayer.frame = CGRect(
            x: 0,
            y: bounds.height - gradientHeight,
            width: bounds.width,
            height: gradientHeight
        )
    }

    // MARK: - Setup

    private func setupUI() {
        layer.addSublayer(gradientLayer)

        addSubview(leftStackView)
        addSubview(rightStackView)

        addSubview(badgeContainer)
        badgeContainer.addSubview(badgeLabel)
    }

    private func setupConstraints() {
        leftStackView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12)
            make.bottom.equalToSuperview().offset(-10)
        }

        rightStackView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-12)
            make.bottom.equalToSuperview().offset(-10)
            make.leading.greaterThanOrEqualTo(leftStackView.snp.trailing).offset(8)
        }

        badgeContainer.snp.makeConstraints { make in
            make.top.equalToSuperview()
            make.trailing.equalToSuperview()
        }

        badgeLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12))
        }
    }

    // MARK: - Public API

    /// 设置角标
    func setBadge(text: String?, color: UIColor = BLTheme.Color.accent) {
        if let text = text, !text.isEmpty {
            badgeLabel.text = text
            badgeContainer.backgroundColor = color
            badgeContainer.isHidden = false
        } else {
            badgeContainer.isHidden = true
        }
    }

    /// 配置显示数据
    func configure(_ overlay: DisplayOverlay) {
        leftStackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rightStackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        for item in overlay.leftItems {
            leftStackView.addArrangedSubview(createInfoItem(icon: item.icon, text: item.text))
        }

        for item in overlay.rightItems {
            rightStackView.addArrangedSubview(createInfoItem(icon: item.icon, text: item.text))
        }

        gradientLayer.isHidden = overlay.leftItems.isEmpty && overlay.rightItems.isEmpty

        if let badgeText = overlay.badge?.text, !badgeText.isEmpty {
            badgeLabel.text = badgeText
            badgeContainer.backgroundColor = overlay.badge?.color ?? BLTheme.Color.accent
            badgeContainer.isHidden = false
        } else {
            badgeContainer.isHidden = true
        }
    }

    // MARK: - Helper Methods

    private func createInfoItem(icon: String?, text: String) -> UIView {
        let container = UIView()

        let label = UILabel()
        label.textColor = BLTheme.Color.onMediaText
        label.font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
        label.text = text

        container.addSubview(label)

        if let iconName = icon {
            // 按实际字号渲染 SF Symbol，避免小尺寸位图拉伸发糊。
            let symbolPointSize = max(14, fontSize * 0.85)
            let config = UIImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .semibold)
            let image = UIImage(systemName: iconName, withConfiguration: config)?
                .withTintColor(BLTheme.Color.onMediaText, renderingMode: .alwaysOriginal)
            let imageView = UIImageView(image: image)
            imageView.contentMode = .scaleAspectFit

            container.addSubview(imageView)

            imageView.snp.makeConstraints { make in
                make.leading.centerY.equalToSuperview()
                make.size.equalTo(fontSize)
            }

            label.snp.makeConstraints { make in
                make.leading.equalTo(imageView.snp.trailing).offset(4)
                make.trailing.top.bottom.equalToSuperview()
            }
        } else {
            label.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }
        }

        return container
    }
}
