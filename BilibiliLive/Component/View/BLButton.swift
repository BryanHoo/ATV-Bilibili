//
//  BLButton.swift
//  BilibiliLive
//
//  Created by yicheng on 2022/10/22.
//

import UIKit

class BLButton: UIButton {
    var onPrimaryAction: ((BLButton) -> Void)?

    @IBInspectable var title: String? {
        get { configuration?.title }
        set { configuration?.title = newValue }
    }

    var titleFont: UIFont = .systemFont(ofSize: 28) {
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
        // 交给系统处理焦点、按压和玻璃上的前景色，保留 storyboard 和代码两种事件绑定。
        configuration = .glass()
        configuration?.contentInsets = .init(top: 10, leading: 24, bottom: 10, trailing: 24)
        applyTitleFont()
        addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onPrimaryAction?(self)
        }, for: .primaryActionTriggered)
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
        titleFont = .systemFont(ofSize: 24, weight: .medium)
        configuration?.imagePlacement = .top
        configuration?.imagePadding = 8
        configuration?.contentInsets = .init(top: 6, leading: 8, bottom: 6, trailing: 8)
        configuration?.cornerStyle = .large
    }

    override func updateConfiguration() {
        super.updateConfiguration()
        // 聚焦图标是临时反馈，移开焦点后仍要显示点赞、关注等真实状态。
        let stateImage = isOn ? onImage ?? image : image
        configuration?.image = isFocused ? highLightImage ?? stateImage : stateImage
        configuration?.preferredSymbolConfigurationForImage = .init(pointSize: title == nil ? 28 : 40, weight: .medium)
    }
}

@IBDesignable
class BLCustomTextButton: BLButton {
    var object: Any?
}
