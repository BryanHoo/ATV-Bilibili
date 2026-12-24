//
//  TabBarPage.swift
//  BilibiliLive
//

import Foundation
import UIKit

enum TabBarPage: String, CaseIterable, Codable {
    case feed
    case hot
    case ranking
    case follows
    case favorite
    case live
    case personal
    case search
    case followBangumi
    case followUps
    case toView
    case history
    case weeklyWatch
    case tvRecommend

    var title: String {
        switch self {
        case .live:
            return "直播"
        case .feed:
            return "推荐"
        case .tvRecommend:
            return "TV推荐"
        case .hot:
            return "热门"
        case .ranking:
            return "排行榜"
        case .follows:
            return "关注"
        case .favorite:
            return "收藏"
        case .personal:
            return "我的"
        case .search:
            return "搜索"
        case .followBangumi:
            return "追番追剧"
        case .followUps:
            return "关注UP"
        case .toView:
            return "稍后再看"
        case .history:
            return "历史记录"
        case .weeklyWatch:
            return "每周必看"
        }
    }

    // 侧栏和标签排序页共用同一组图标，页面移动后仍能通过图形识别。
    var iconName: String {
        switch self {
        case .live: return "dot.radiowaves.left.and.right"
        case .feed: return "house"
        case .hot: return "flame"
        case .ranking: return "chart.bar"
        case .follows: return "heart.text.square"
        case .favorite: return "star"
        case .personal: return "person.crop.circle"
        case .search: return "magnifyingglass"
        case .followBangumi: return "film"
        case .followUps: return "person.2"
        case .toView: return "clock"
        case .history: return "clock.arrow.circlepath"
        case .weeklyWatch: return "calendar"
        case .tvRecommend: return "tv"
        }
    }

    var isFixedInTabBar: Bool {
        self == .personal
    }

    var requirePresentInPersonalPage: Bool {
        switch self {
        case .follows, .favorite, .search, .followBangumi, .tvRecommend:
            return true
        default:
            return false
        }
    }

    static var defaultTabBarPages: [TabBarPage] {
        [.feed, .hot, .ranking, .follows, .favorite, .live, .personal, .search]
    }

    static var allConfigurablePages: [TabBarPage] {
        return allCases
    }
}
