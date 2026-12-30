//
//  FeaturedContentSafetyFilter.swift
//  BilibiliLive
//
//  Created by OpenAI on 2026/4/6.
//

import Foundation

enum FeaturedContentSafetyFilter {
    private static let rawKeywords = [
        "擦边",
        "纯欲",
        "甜欲",
        "纯御",
        "御姐",
        "姐感",
        "妻感",
        "钓系",
        "辣妹",
        "魅魔",
        "小妈",
        "女仆",
        "兔女郎",
        "黑丝",
        "白丝",
        "灰丝",
        "肉丝",
        "油丝",
        "厚黑",
        "厚白",
        "亮丝",
        "丝袜",
        "网袜",
        "连裤袜",
        "过膝袜",
        "吊带袜",
        "渔网袜",
        "美腿",
        "腿控",
        "玉足",
        "足控",
        "包臀",
        "超短裙",
        "低胸",
        "深v",
        "抹胸",
        "露腰",
        "露背",
        "泳装",
        "比基尼",
        "写真",
        "私房",
        "热舞",
        "扭胯",
        "扭臀",
        "抖臀",
        "摇臀",
        "口腔音",
        "舔耳",
        "掏耳",
        "耳骚",
        "吸吮",
        "娇喘",
        "喘息",
        "哄睡",
        "电子女友",
        "女秘书",
    ]

    private static let rules = makeRules(rawKeywords)

    private static let styleOrPersonaRules = makeRules([
        "试穿",
        "休息区",
        "养眼",
        "纯享",
        "放松一下眼睛",
        "甜妹",
        "学姐",
        "姐姐",
        "秘书",
        "猫娘",
        "jk",
        "制服",
    ])

    private static let clothingRules = makeRules([
        "红底高跟",
        "透明高跟",
        "细高跟",
        "微透",
    ])

    static func allows(_ texts: [String?]) -> Bool {
        // 各字段只清洗一次。单条规则不能跨字段拼接，组合规则的两个条件则可以分别命中。
        var hasClothing = false
        var hasStyleOrPersona = false
        for text in texts {
            let value = normalize(text)
            if containsAny(value, rules: rules) { return false }
            hasClothing = hasClothing || containsAny(value, rules: clothingRules)
            hasStyleOrPersona = hasStyleOrPersona || containsAny(value, rules: styleOrPersonaRules)
            if hasClothing && hasStyleOrPersona { return false }
        }
        return true
    }

    // 按首字符缩小候选集，避免为每个关键词重新搜索整段文字。
    private static func containsAny(_ text: String, rules: [Character: [String]]) -> Bool {
        for index in text.indices {
            guard let candidates = rules[text[index]] else { continue }
            if candidates.contains(where: { text[index...].hasPrefix($0) }) { return true }
        }
        return false
    }

    private static func makeRules(_ keywords: [String]) -> [Character: [String]] {
        var rules = [Character: [String]]()
        for keyword in keywords {
            let value = normalize(keyword)
            guard let first = value.first else { continue }
            rules[first, default: []].append(value)
        }
        return rules
    }

    private static func normalize(_ text: String?) -> String {
        guard let text else { return "" }
        let withoutHTML = text.removingHTMLTags()
        let halfWidth = withoutHTML.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? withoutHTML
        let lowered = halfWidth.lowercased()
        let filteredScalars = lowered.unicodeScalars.filter { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar) &&
                !CharacterSet.punctuationCharacters.contains(scalar) &&
                !CharacterSet.symbols.contains(scalar) &&
                !CharacterSet.controlCharacters.contains(scalar)
        }
        return String(String.UnicodeScalarView(filteredScalars))
    }
}
