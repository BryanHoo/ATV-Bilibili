//
//  BLButton.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/22.
//

import UIKit

class BLButton: UIButton {
    enum Style {
        case glass
        case prominentGlass
        case clearGlass
    }

    var onPrimaryAction: ((BLButton) -> Void)?

    var style: Style = .glass {
        didSet {
            guard oldValue != style else { return }
            applyStyle()
        }
    }

    @IBInspectable var title: String? {
        get { configuration?.title }
        set { configuration?.title = newValue }
    }

    var titleFont: UIFont = BLTheme.Typography.bodyMedium {
        didSet { applyTitleFont() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    func setup() {
        // 交给系统处理焦点、按压和液态玻璃上的前景色，保留 storyboard 和代码两种事件绑定。
        configuration = makeBaseConfiguration(for: style)
        configuration?.contentInsets = .init(
            top: BLTheme.Spacing.controlInsetVertical,
            leading: BLTheme.Spacing.controlInsetHorizontal,
            bottom: BLTheme.Spacing.controlInsetVertical,
            trailing: BLTheme.Spacing.controlInsetHorizontal
        )
        applyTitleFont()
        addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onPrimaryAction?(self)
        }, for: .primaryActionTriggered)
    }

    private func makeBaseConfiguration(for style: Style) -> UIButton.Configuration {
        switch style {
        case .glass:
            return .glass()
        case .prominentGlass:
            return .prominentGlass()
        case .clearGlass:
            return .clearGlass()
        }
    }

    private func applyStyle() {
        let previous = configuration
        var next = makeBaseConfiguration(for: style)
        if let previous {
            next.title = previous.title
            next.subtitle = previous.subtitle
            next.image = previous.image
            next.imagePlacement = previous.imagePlacement
            next.imagePadding = previous.imagePadding
            next.contentInsets = previous.contentInsets
            next.cornerStyle = previous.cornerStyle
            next.titleAlignment = previous.titleAlignment
            next.titleLineBreakMode = previous.titleLineBreakMode
            next.preferredSymbolConfigurationForImage = previous.preferredSymbolConfigurationForImage
        }
        configuration = next
        applyTitleFont()
        setNeedsUpdateConfiguration()
    }

    private func applyTitleFont() {
        configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [titleFont] attributes in
            var attributes = attributes
            attributes.font = titleFont
            return attributes
        }
    }
}

@IBDesignable
class BLCustomButton: BLButton {
    @IBInspectable var image: UIImage? {
        didSet { setNeedsUpdateConfiguration() }
    }

    @IBInspectable var onImage: UIImage? {
        didSet { setNeedsUpdateConfiguration() }
    }

    @IBInspectable var highLightImage: UIImage? {
        didSet { setNeedsUpdateConfiguration() }
    }

    // tvOS 的 selected 底色接近焦点高亮，业务状态只通过图标和辅助功能传达。
    var isOn = false {
        didSet {
            if isOn {
                accessibilityTraits.insert(.selected)
            } else {
                accessibilityTraits.remove(.selected)
            }
            setNeedsUpdateConfiguration()
        }
    }

    override func setup() {
        super.setup()
        titleFont = BLTheme.Typography.compactButton
        configuration?.imagePlacement = .top
        configuration?.imagePadding = 6
        configuration?.contentInsets = .init(top: 8, leading: 10, bottom: 8, trailing: 10)
        configuration?.cornerStyle = .large
    }

    override func updateConfiguration() {
        super.updateConfiguration()
        // 聚焦图标是临时反馈，移开焦点后仍要显示点赞、关注等真实状态。
        let stateImage = isOn ? onImage ?? image : image
        configuration?.image = isFocused ? highLightImage ?? stateImage : stateImage
        configuration?.preferredSymbolConfigurationForImage = .init(pointSize: title == nil ? 28 : 30, weight: .medium)
    }
}

@IBDesignable
class BLCustomTextButton: BLButton {
    var object: Any?
}
