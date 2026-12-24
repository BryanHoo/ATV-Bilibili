//
//  VideoDetailViewController.swift
//  BilibiliLive
//
//  Created by yicheng on 2021/4/17.
//

import AVKit
import Combine
import Foundation
import UIKit

import Alamofire
import Kingfisher
import MarqueeLabel
import SnapKit
import TVUIKit

private struct PageRange {
    let startIndex: Int
    let endIndex: Int

    var title: String {
        "\(startIndex + 1) - \(endIndex + 1)"
    }
}

class VideoDetailViewController: UIViewController {
    @IBOutlet var backgroundImageView: UIImageView!
    @IBOutlet var effectContainerView: UIVisualEffectView!
    @IBOutlet var titleLabel: UILabel!
    @IBOutlet var upButton: BLCustomTextButton!
    @IBOutlet var followButton: BLCustomButton!
    @IBOutlet var coverImageView: UIImageView!
    @IBOutlet var playButton: BLCustomButton!
    @IBOutlet var likeButton: BLCustomButton!
    @IBOutlet var coinButton: BLCustomButton!
    @IBOutlet var noteView: NoteDetailView!
    @IBOutlet var dislikeButton: BLCustomButton!
    @IBOutlet var actionButtonSpaceView: UIView!
    @IBOutlet var durationLabel: UILabel!
    @IBOutlet var playCountLabel: UILabel!
    @IBOutlet var danmakuLabel: UILabel!
    @IBOutlet var uploadTimeLabel: UILabel!
    @IBOutlet var bvidLabel: UILabel!
    @IBOutlet var followersLabel: UILabel!
    @IBOutlet var avatarImageView: UIImageView!
    @IBOutlet var favButton: BLCustomButton!
    @IBOutlet var pageCollectionView: UICollectionView!
    @IBOutlet var recommandCollectionView: UICollectionView!
    @IBOutlet var replysCollectionView: UICollectionView!
    @IBOutlet var repliesCollectionViewHeightConstraints: NSLayoutConstraint!
    @IBOutlet var ugcCollectionView: UICollectionView!
    @IBOutlet var pageView: UIView!
    @IBOutlet var ugcLabel: UILabel!
    @IBOutlet var ugcView: UIView!

    private var previewData: (any DisplayData)?

    private var pageCollectionViewTopToTitleConstraint: Constraint?
    private var pageCollectionViewTopToRangeConstraint: Constraint?
    private let pageRangeSize = 20
    private var pageRanges = [PageRange]()
    private lazy var pageRangeCollectionView: UICollectionView = {
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: makePageRangeCollectionViewLayout())
        collectionView.register(BLTextOnlyCollectionViewCell.self, forCellWithReuseIdentifier: String(describing: BLTextOnlyCollectionViewCell.self))
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.backgroundColor = .clear
        collectionView.clipsToBounds = false
        collectionView.isHidden = true
        return collectionView
    }()

    private var epid = 0
    private var seasonId = 0
    private var aid = 0
    private var cid = 0
    private var startsPlaybackImmediately = false
    private var initialPlayerInfo: InitialPlayerInfo?
    private var lastPlayCid: Int?
    private var lastPlayTitle: String?
    private var playTimeInSecond: Int?
    private var subType: Int?
    private var data: VideoDetail?
    @IBOutlet var scrollView: UIScrollView!
    private var didSentCoins = 0 {
        didSet {
            if didSentCoins > 0 {
                coinButton.isOn = true
            }
        }
    }

    private var isBangumi = false
    private var startTime = 0
    private var pages = [VideoPage]()
    private var replys: Replys?
    private var subTitles: [SubtitleData]?

    private var allUgcEpisodes = [VideoDetail.Info.UgcSeason.UgcVideoInfo]()

    private var subscriptions = [AnyCancellable]()

    static func create(aid: Int, cid: Int?, epid: Int? = nil, preview: (any DisplayData)? = nil) -> VideoDetailViewController {
        let vc = UIStoryboard(name: "Main", bundle: .main).instantiateViewController(identifier: String(describing: self)) as! VideoDetailViewController
        vc.aid = aid
        vc.cid = cid ?? 0
        vc.epid = epid ?? 0
        vc.previewData = preview
        return vc
    }

    static func create(epid: Int, preview: (any DisplayData)? = nil) -> VideoDetailViewController {
        let vc = UIStoryboard(name: "Main", bundle: .main).instantiateViewController(identifier: String(describing: self)) as! VideoDetailViewController
        vc.epid = epid
        vc.previewData = preview
        return vc
    }

    static func create(seasonId: Int, preview: (any DisplayData)? = nil) -> VideoDetailViewController {
        let vc = UIStoryboard(name: "Main", bundle: .main).instantiateViewController(identifier: String(describing: self)) as! VideoDetailViewController
        vc.seasonId = seasonId
        vc.previewData = preview
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        // 数量会替换按钮标题，保留读屏时的操作名称。
        followButton.accessibilityLabel = "关注"
        likeButton.accessibilityLabel = "点赞"
        coinButton.accessibilityLabel = "投币"
        favButton.accessibilityLabel = "收藏"
        configureTheme()

        pageCollectionView.register(BLTextOnlyCollectionViewCell.self, forCellWithReuseIdentifier: String(describing: BLTextOnlyCollectionViewCell.self))
        pageCollectionView.collectionViewLayout = makePageCollectionViewLayout()
        pageCollectionView.clipsToBounds = false
        // Lets a focused comment card's shadow spill past the row.
        replysCollectionView.register(ReplyCell.self, forCellWithReuseIdentifier: ReplyCell.identifier)
        replysCollectionView.collectionViewLayout = makeReplyCollectionViewLayout()
        replysCollectionView.clipsToBounds = false
        setupPageRangeCollectionView()
        recommandCollectionView.register(RelatedVideoCell.self, forCellWithReuseIdentifier: String(describing: RelatedVideoCell.self))
        ugcCollectionView.register(RelatedVideoCell.self, forCellWithReuseIdentifier: String(describing: RelatedVideoCell.self))
        recommandCollectionView.collectionViewLayout = makeRelatedVideoCollectionViewLayout()
        ugcCollectionView.collectionViewLayout = makeRelatedVideoCollectionViewLayout()
        noteView.onPrimaryAction = {
            [weak self] note in
            let detail = ContentDetailViewController.createDesp(content: note.label.text ?? "")
            self?.present(detail, animated: true)
        }

        var focusGuide = UIFocusGuide()
        view.addLayoutGuide(focusGuide)
        NSLayoutConstraint.activate([
            focusGuide.topAnchor.constraint(equalTo: upButton.topAnchor),
            focusGuide.leftAnchor.constraint(equalTo: followButton.rightAnchor),
            focusGuide.rightAnchor.constraint(equalTo: coverImageView.leftAnchor),
            focusGuide.bottomAnchor.constraint(equalTo: upButton.bottomAnchor),
        ])
        focusGuide.preferredFocusEnvironments = [followButton]

        focusGuide = UIFocusGuide()
        view.addLayoutGuide(focusGuide)
        NSLayoutConstraint.activate([
            focusGuide.topAnchor.constraint(equalTo: actionButtonSpaceView.topAnchor),
            focusGuide.leftAnchor.constraint(equalTo: actionButtonSpaceView.leftAnchor),
            focusGuide.rightAnchor.constraint(equalTo: actionButtonSpaceView.rightAnchor),
            focusGuide.bottomAnchor.constraint(equalTo: actionButtonSpaceView.bottomAnchor),
        ])
        focusGuide.preferredFocusEnvironments = [dislikeButton]

        replysCollectionView.publisher(for: \.contentSize).sink { [weak self] newSize in
            // 隐藏或清空时 contentSize 会归零。保留有效高度，否则组合布局无法重新计算首行。
            guard newSize.height > 0 else { return }
            self?.repliesCollectionViewHeightConstraints.constant = newSize.height
            self?.view.setNeedsLayout()
        }.store(in: &subscriptions)

        // 首帧前同步填充列表已有的封面/标题/UP主缓存，直接进入详情界面而不展示 loading 转圈。
        applyPreviewState()

        Task { await fetchData(loadPlayerInfo: !startsPlaybackImmediately, resetPreview: false) }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        guard let playButton else { return super.preferredFocusEnvironments }
        return [playButton]
    }

    private func configureTheme() {
        view.backgroundColor = BLTheme.Color.canvasBackground
        backgroundImageView.contentMode = .scaleAspectFill
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = BLTheme.Color.mediaPlaceholder

        // 播放是详情页唯一主 CTA，使用 prominentGlass 与次级互动按钮拉开层级。
        playButton.style = .prominentGlass

        BLTheme.Typography.apply(BLTheme.Typography.heroTitle, to: titleLabel, color: BLTheme.Color.primaryText)
        BLTheme.Typography.apply(BLTheme.Typography.sectionTitle, to: ugcLabel, color: BLTheme.Color.primaryText)

        for label in [durationLabel, playCountLabel, danmakuLabel, uploadTimeLabel, bvidLabel, followersLabel] {
            if let label {
                BLTheme.Typography.apply(BLTheme.Typography.captionMono, to: label, color: BLTheme.Color.secondaryText)
            }
        }
    }

    private func updatePlayProgressIfNeeded(progress: BangumiInfo.UserStatus.Progress?, episode: BangumiInfo.Episode) {
        guard let lastEpId = progress?.last_ep_id,
              let lastTime = progress?.last_time,
              lastEpId == episode.id
        else {
            return
        }
        playTimeInSecond = lastTime
        lastPlayCid = episode.cid
        lastPlayTitle = episode.title + " " + episode.long_title
    }

    private func setupPageRangeCollectionView() {
        let titleLabel = pageView.subviews.compactMap { $0 as? UILabel }.first { $0.text == "视频选集" }!

        pageView.addSubview(pageRangeCollectionView)

        let storyboardTopConstraints = pageView.constraints.filter { constraint in
            (constraint.firstItem as? UICollectionView) === pageCollectionView && constraint.firstAttribute == .top
        }
        storyboardTopConstraints.forEach { $0.isActive = false }

        let storyboardHeightConstraints = (pageView.constraints + pageCollectionView.constraints).filter { constraint in
            (constraint.firstItem as? UICollectionView) === pageCollectionView && constraint.firstAttribute == .height
        }
        storyboardHeightConstraints.forEach { $0.isActive = false }

        pageRangeCollectionView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(titleLabel.snp.bottom).offset(30)
            make.height.equalTo(90)
        }
        pageCollectionView.snp.makeConstraints { make in
            pageCollectionViewTopToTitleConstraint = make.top.equalTo(titleLabel.snp.bottom).offset(30).constraint
            pageCollectionViewTopToRangeConstraint = make.top.equalTo(pageRangeCollectionView.snp.bottom).offset(30).constraint
            make.height.equalTo(120)
        }
        pageCollectionViewTopToRangeConstraint?.deactivate()
    }

    private func updatePageRanges() {
        guard pages.count >= pageRangeSize else {
            pageRanges = []
            setPageRangeCollectionViewHidden(true)
            return
        }

        pageRanges = stride(from: 0, to: pages.count, by: pageRangeSize).map { startIndex in
            PageRange(startIndex: startIndex, endIndex: min(startIndex + pageRangeSize, pages.count) - 1)
        }
        setPageRangeCollectionViewHidden(false)
    }

    private func setPageRangeCollectionViewHidden(_ isHidden: Bool) {
        pageRangeCollectionView.isHidden = isHidden
        if isHidden {
            pageCollectionViewTopToRangeConstraint?.deactivate()
            pageCollectionViewTopToTitleConstraint?.activate()
        } else {
            pageCollectionViewTopToTitleConstraint?.deactivate()
            pageCollectionViewTopToRangeConstraint?.activate()
        }
    }

    private var metadataFadeViews: [UIView] {
        [followersLabel, durationLabel?.superview, playCountLabel?.superview?.superview, followButton].compactMap { $0 }
    }

    private func applyPreviewState() {
        effectContainerView.isHidden = false
        pageView.isHidden = true
        setPageRangeCollectionViewHidden(true)
        ugcView.isHidden = true
        recommandCollectionView.superview?.isHidden = true
        replysCollectionView.superview?.isHidden = true

        // 清空 Storyboard 占位文案并先隐藏待接口补全的统计项，避免闪现假数据。
        for view in metadataFadeViews {
            view.alpha = 0
        }
        followersLabel.text = nil
        durationLabel.text = nil
        playCountLabel.text = nil
        danmakuLabel.text = nil
        uploadTimeLabel.text = nil
        bvidLabel.text = nil
        noteView.label.text = nil
        playButton.title = "播放"
        likeButton.title = "点赞"
        coinButton.title = "投币"
        favButton.title = "收藏"
        likeButton.isOn = false
        coinButton.isOn = false
        favButton.isOn = false
        dislikeButton.isOn = false
        followButton.isOn = false

        guard let preview = previewData else {
            titleLabel.text = nil
            upButton.title = nil
            avatarImageView.image = nil
            coverImageView.image = nil
            backgroundImageView.image = nil
            backgroundImageView.alpha = 0
            scrollView.alpha = 0
            return
        }

        scrollView.alpha = 1
        titleLabel.text = preview.title
        upButton.title = preview.ownerName
        upButton.isHidden = preview.ownerName.isEmpty

        let cover = preview.pic.flatMap { url in
            url.scheme == nil ? URL(string: "https:\(url.absoluteString)") : url
        }
        // 列表页已将 360x202 封面缓存在内存中，同步命中可直接作为首帧封面与模糊底图。
        let thumbProcessor = DownsamplingImageProcessor(size: CGSize(width: 360, height: 202))
        let cachedCover = cover.flatMap {
            ImageCache.default.retrieveImageInMemoryCache(forKey: $0.cacheKey, options: [.processor(thumbProcessor)])
        }
        if let cachedCover {
            coverImageView.image = cachedCover
            backgroundImageView.image = cachedCover
            backgroundImageView.alpha = 1
        } else {
            coverImageView.image = nil
            backgroundImageView.image = nil
            backgroundImageView.alpha = 0
        }
        if let cover {
            coverImageView.kf.setImage(with: cover, placeholder: cachedCover, options: [.keepCurrentImageWhileLoading])
            if cachedCover == nil {
                backgroundImageView.kf.setImage(with: cover) { [weak self] result in
                    guard case .success = result else { return }
                    let duration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.2
                    UIView.animate(withDuration: duration) {
                        self?.backgroundImageView.alpha = 1
                    }
                }
            }
        }

        let avatar = preview.avatar(size: 240)
        let avatarProcessor = DownsamplingImageProcessor(size: CGSize(width: 80, height: 80))
            .append(another: RoundCornerImageProcessor(radius: .widthFraction(0.5)))
        let cachedAvatar = avatar.flatMap {
            ImageCache.default.retrieveImageInMemoryCache(forKey: $0.cacheKey, options: [.processor(avatarProcessor)])
        }
        avatarImageView.image = cachedAvatar
        if cachedAvatar == nil, let avatar {
            avatarImageView.kf.setImage(with: avatar, options: [.processor(avatarProcessor), .cacheSerializer(FormatIndicatedCacheSerializer.png)])
        }
    }

    func present(from vc: UIViewController, direatlyEnterVideo: Bool = Settings.direatlyEnterVideo) {
        startsPlaybackImmediately = direatlyEnterVideo
        if !direatlyEnterVideo {
            vc.present(self, animated: true)
        } else {
            vc.present(self, animated: false) { [weak self] in
                guard let self else { return }
                let player = VideoPlayerViewController(playInfo: PlayInfo(aid: self.aid, cid: self.cid, epid: self.epid, seasonId: isBangumi ? self.seasonId : nil, lastPlayCid: self.lastPlayCid, playTimeInSecond: self.playTimeInSecond))
                self.present(player, animated: true)
            }
        }
    }

    private func exit(with error: Error) {
        Logger.warn(error)
        let alertVC = UIAlertController(title: "获取失败", message: error.localizedDescription, preferredStyle: .alert)
        alertVC.addAction(UIAlertAction(title: "Ok", style: .cancel, handler: { [weak self] action in
            self?.dismiss(animated: true)
        }))
        present(alertVC, animated: true, completion: nil)
    }

    private func fetchData(loadPlayerInfo: Bool = true, resetPreview: Bool = true) async {
        initialPlayerInfo = nil
        scrollView.setContentOffset(.zero, animated: false)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        if resetPreview {
            applyPreviewState()
        }
        do {
            if seasonId > 0 {
                isBangumi = true
                let info = try await WebRequest.requestBangumiInfo(seasonID: seasonId)
                subType = info.type
                if let epi = info.episodes.first(where: { $0.id == info.user_status?.progress?.last_ep_id }) ?? info.episodes.first ?? info.section?.first?.episodes.first {
                    aid = epi.aid
                    cid = epi.cid
                    epid = epi.id
                    updatePlayProgressIfNeeded(progress: info.user_status?.progress, episode: epi)
                }
                pages = info.episodes.map({ VideoPage(cid: $0.cid, page: $0.aid, epid: $0.id, from: "", part: $0.title + " " + $0.long_title) })
            } else if epid > 0 {
                isBangumi = true
                let info = try await WebRequest.requestBangumiInfo(epid: epid)
                seasonId = info.season_id
                subType = info.type
                if let epi = info.findEpisodeById(epid) ?? info.episodes.first {
                    aid = epi.aid
                    cid = epi.cid
                    updatePlayProgressIfNeeded(progress: info.user_status?.progress, episode: epi)
                } else {
                    throw NSError(domain: "get epi fail", code: -1)
                }
                pages = info.episodes.map({ VideoPage(cid: $0.cid, page: $0.aid, epid: $0.id, from: "", part: $0.title + " " + $0.long_title) })
            }
            let data = try await WebRequest.requestDetailVideo(aid: aid)
            self.data = data

            if let redirect = data.View.redirect_url?.lastPathComponent, redirect.starts(with: "ep"), let id = Int(redirect.dropFirst(2)), !isBangumi {
                isBangumi = true
                epid = id
                let info = try await WebRequest.requestBangumiInfo(epid: epid)
                seasonId = info.season_id
                subType = info.type
                pages = info.episodes.map({ VideoPage(cid: $0.cid, page: $0.aid, epid: $0.id, from: "", part: $0.title + " " + $0.long_title) })
                if let epi = info.episodes.first(where: { $0.id == epid }) {
                    updatePlayProgressIfNeeded(progress: info.user_status?.progress, episode: epi)
                }
            }
            if !isBangumi, loadPlayerInfo {
                let requestedAid = aid
                let requestedCid = cid == 0 ? data.View.cid : cid
                let playInfo = try await WebRequest.requestPlayerInfo(aid: requestedAid, cid: requestedCid)
                initialPlayerInfo = InitialPlayerInfo(aid: requestedAid, cid: requestedCid, info: playInfo)
                if cid == 0 {
                    cid = playInfo.last_play_cid > 0 ? playInfo.last_play_cid : data.View.cid
                }
                if playInfo.last_play_cid == cid, let page = data.View.pages?.first(where: { $0.cid == cid }) {
                    playTimeInSecond = playInfo.playTimeInSecond
                    lastPlayCid = playInfo.last_play_cid
                    lastPlayTitle = page.part
                }
            } else if !isBangumi, cid == 0 {
                cid = data.View.cid
            }
            update(with: data)
        } catch let err {
            if case let .statusFail(code, _) = err as? RequestError, code == -404 {
                // 解锁港澳台番剧处理
                if let ok = await fetchAreaLimitBangumiData(), !ok {
                    self.exit(with: err)
                }
            } else {
                self.exit(with: err)
            }
        }

        WebRequest.requestReplys(aid: aid) { [weak self, aid] replys in
            guard let self, self.aid == aid else { return }
            self.replys = replys
            self.replysCollectionView.superview?.isHidden = replys.replies?.isEmpty ?? true
            self.replysCollectionView.reloadData()
        }

        WebRequest.requestLikeStatus(aid: aid) { [weak self] isLiked in
            self?.likeButton.isOn = isLiked
        }

        WebRequest.requestCoinStatus(aid: aid) { [weak self] coins in
            self?.didSentCoins = coins
        }

        if isBangumi {
            favButton.isHidden = true
            recommandCollectionView.superview?.isHidden = true
            return
        }

        WebRequest.requestFavoriteStatus(aid: aid) { [weak self] isFavorited in
            self?.favButton.isOn = isFavorited
        }
    }

    private func fetchAreaLimitBangumiData() async -> Bool? {
        guard Settings.areaLimitUnlock else { return false }

        do {
            var info: ApiRequest.BangumiInfo?

            if seasonId > 0 {
                info = try await ApiRequest.requestBangumiInfo(seasonID: seasonId)
            } else if epid > 0 {
                info = try await ApiRequest.requestBangumiInfo(epid: epid)
            }
            guard let info = info else { return false }

            let season = try await WebRequest.requestBangumiSeasonView(seasonID: info.season_id)
            isBangumi = true
            if let epi = season.episodes.first(where: { $0.ep_id == epid }) ?? season.episodes.first {
                aid = epi.aid
                cid = epi.cid
                pages = season.episodes.filter { $0.section_type == 0 }.map({ VideoPage(cid: $0.cid, page: $0.aid, epid: $0.ep_id, from: "", part: $0.index + " " + ($0.index_title ?? "")) })

                let userEpisodeInfo = try await WebRequest.requestUserEpisodeInfo(epid: epi.ep_id)

                let data = VideoDetail(View: VideoDetail.Info(aid: aid, cid: cid, title: info.title, videos: nil, pic: epi.cover, desc: info.evaluate, owner: VideoOwner(mid: season.up_info.mid, name: season.up_info.uname, face: season.up_info.avatar), pages: nil, dynamic: nil, bvid: epi.bvid, duration: epi.durationSeconds, pubdate: epi.pubdate, ugc_season: nil, redirect_url: nil, stat: VideoDetail.Info.Stat(favorite: info.stat.favorites, coin: info.stat.coins, like: info.stat.likes, share: info.stat.share, danmaku: info.stat.danmakus, view: info.stat.views)), Related: [], Card: VideoDetail.Owner(following: userEpisodeInfo.related_up.first?.is_follow == 1, follower: season.up_info.follower))

                self.data = data
                update(with: data)
                return true
            }

        } catch let err {
            print(err)
        }

        return false
    }

    private func update(with data: VideoDetail) {
        playCountLabel.text = data.View.stat.view.numberString()
        danmakuLabel.text = data.View.stat.danmaku.numberString()
        followersLabel.text = (data.Card.follower ?? 0).numberString() + "粉丝"
        uploadTimeLabel.text = data.View.date
        bvidLabel.text = data.View.bvid
        coinButton.title = data.View.stat.coin.numberString()
        favButton.title = data.View.stat.favorite.numberString()
        likeButton.title = data.View.stat.like.numberString()

        durationLabel.text = data.View.durationString
        titleLabel.text = data.title
        upButton.title = data.ownerName
        upButton.isHidden = false
        followButton.isOn = data.Card.following

        // 更新播放按钮标题
        if Settings.continuePlay {
            if let lastPlayCid, lastPlayCid == cid {
                playButton.title = "继续播放"
            } else {
                playButton.title = "播放"
            }
        }

        let avatarProcessor = DownsamplingImageProcessor(size: CGSize(width: 80, height: 80))
            .append(another: RoundCornerImageProcessor(radius: .widthFraction(0.5)))
        avatarImageView.kf.setImage(
            with: data.avatar(size: 240),
            placeholder: avatarImageView.image,
            options: [.processor(avatarProcessor), .cacheSerializer(FormatIndicatedCacheSerializer.png), .keepCurrentImageWhileLoading]
        )

        coverImageView.kf.setImage(with: data.pic, placeholder: coverImageView.image, options: [.keepCurrentImageWhileLoading])
        backgroundImageView.kf.setImage(with: data.pic, placeholder: backgroundImageView.image, options: [.keepCurrentImageWhileLoading])
        recommandCollectionView.superview?.isHidden = data.Related.count == 0

        var notes = [String]()
        let status = data.View.dynamic ?? ""
        if status.count > 1, status != data.View.desc {
            notes.append(status)
        }
        notes.append(data.View.desc ?? "")
        noteView.label.text = notes.joined(separator: "\n")
        if !isBangumi {
            pages = data.View.pages ?? []
        }
        updatePageRanges()
        pageRangeCollectionView.reloadData()
        if pages.count > 1 {
            pageCollectionView.reloadData()
            pageView.isHidden = false
            let index = pages.firstIndex { $0.cid == cid } ?? 0
            pageCollectionView.scrollToItem(at: IndexPath(row: index, section: 0), at: .left, animated: false)
            if cid == 0 {
                cid = pages.first?.cid ?? 0
            }
        }
        effectContainerView.isHidden = false
        let duration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.2
        UIView.animate(withDuration: duration) {
            self.backgroundImageView.alpha = 1
            self.scrollView.alpha = 1
            for view in self.metadataFadeViews {
                view.alpha = 1
            }
        }
        setNeedsFocusUpdate()

        if let season = data.View.ugc_season {
            if season.sections.count > 1 {
                if let section = season.sections.first(where: { section in section.episodes.contains(where: { episode in episode.aid == data.View.aid }) }) {
                    allUgcEpisodes = section.episodes
                }
            } else {
                allUgcEpisodes = season.sections.first?.episodes ?? []
            }
            allUgcEpisodes.sort { $0.arc.ctime < $1.arc.ctime }
        }

        ugcCollectionView.reloadData()
        ugcLabel.text = "合集 \(data.View.ugc_season?.title ?? "")  \(data.View.ugc_season?.sections.first?.title ?? "")"
        ugcView.isHidden = allUgcEpisodes.count == 0
        if allUgcEpisodes.count > 0 {
            ugcCollectionView.scrollToItem(at: IndexPath(item: allUgcEpisodes.map { $0.aid }.firstIndex(of: aid) ?? 0, section: 0), at: .left, animated: false)
        }

        recommandCollectionView.reloadData()
    }

    @IBAction func actionShowUpSpace(_ sender: Any) {
        let upSpaceVC = UpSpaceViewController()
        upSpaceVC.mid = data?.View.owner.mid
        present(upSpaceVC, animated: true)
    }

    @IBAction func actionFollow(_ sender: Any) {
        followButton.isOn.toggle()
        if let mid = data?.View.owner.mid {
            WebRequest.follow(mid: mid, follow: followButton.isOn)
        }
    }

    @IBAction func actionPlay(_ sender: Any) {
        let playInfo = PlayInfo(aid: aid, cid: cid, epid: epid, seasonId: seasonId, subType: subType,
                                lastPlayCid: lastPlayCid, playTimeInSecond: playTimeInSecond, title: data?.title)
        let player = VideoPlayerViewController(playInfo: playInfo, initialPlayerInfo: initialPlayerInfo.take())
        player.data = data
        if pages.count > 0, let index = pages.firstIndex(where: { $0.cid == cid }) {
            let seq = pages.map({ PlayInfo(aid: aid, cid: $0.cid, epid: $0.epid, seasonId: seasonId, subType: subType, title: $0.part) })
            if seq.count > 0 {
                player.sequenceProvider = VideoSequenceProvider(seq: seq, currentIndex: index)
            }
        }
        if allUgcEpisodes.count > 0, let index = allUgcEpisodes.firstIndex(where: { $0.cid == cid }) {
            let seq = allUgcEpisodes.map({ PlayInfo(aid: $0.aid, cid: $0.cid, title: $0.title) })
            if seq.count > 0 {
                player.sequenceProvider = VideoSequenceProvider(seq: seq, currentIndex: index)
            }
        }
        present(player, animated: true, completion: nil)
    }

    @IBAction func actionLike(_ sender: Any) {
        Task {
            if likeButton.isOn {
                likeButton.title? -= 1
            } else {
                likeButton.title? += 1
            }
            likeButton.isOn.toggle()
            let success = await WebRequest.requestLike(aid: aid, like: likeButton.isOn)
            if !success {
                likeButton.isOn.toggle()
            }
        }
    }

    @IBAction func actionCoin(_ sender: Any) {
        guard didSentCoins < 2 else { return }
        let alert = UIAlertController(title: "投币个数", message: nil, preferredStyle: .actionSheet)
        WebRequest.requestTodayCoins { todayCoins in
            alert.message = "今日已投(\(todayCoins / 10)/5)个币"
        }
        let aid = aid
        alert.addAction(UIAlertAction(title: "1", style: .default) { [weak self] _ in
            guard let self else { return }
            self.coinButton.title? += 1
            if !self.likeButton.isOn {
                self.likeButton.title? += 1
                self.likeButton.isOn = true
            }
            self.didSentCoins += 1
            WebRequest.requestCoin(aid: aid, num: 1)
        })
        if didSentCoins == 0 {
            alert.addAction(UIAlertAction(title: "2", style: .default) { [weak self] _ in
                guard let self else { return }
                self.coinButton.title? += 2
                if !self.likeButton.isOn {
                    self.likeButton.title? += 1
                    self.likeButton.isOn = true
                }
                self.likeButton.isOn = true
                self.didSentCoins += 2
                WebRequest.requestCoin(aid: aid, num: 2)
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    @IBAction func actionFavorite(_ sender: Any) {
        Task { [self] in
            guard let favList = try? await WebRequest.requestFavVideosList() else {
                return
            }
            if favButton.isOn {
                favButton.title? -= 1
                favButton.isOn = false
                WebRequest.removeFavorite(aid: aid, mid: favList.map { $0.id })
                return
            }
            let alert = UIAlertController(title: "收藏", message: nil, preferredStyle: .actionSheet)
            let aid = aid
            for fav in favList {
                alert.addAction(UIAlertAction(title: fav.title, style: .default) { [weak self] _ in
                    self?.favButton.title? += 1
                    self?.favButton.isOn = true
                    WebRequest.requestFavorite(aid: aid, mid: fav.id)
                })
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(alert, animated: true)
        }
    }

    @IBAction func actionDislike(_ sender: Any) {
        dislikeButton.isOn.toggle()
        ApiRequest.requestDislike(aid: aid, dislike: dislikeButton.isOn)
    }
}

extension VideoDetailViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch collectionView {
        case pageRangeCollectionView:
            let range = pageRanges[indexPath.item]
            pageCollectionView.scrollToItem(at: IndexPath(item: range.startIndex, section: 0), at: .left, animated: true)
        case pageCollectionView:
            let page = pages[indexPath.item]
            let playInfo = PlayInfo(aid: isBangumi ? page.page : aid, cid: page.cid, epid: page.epid,
                                    seasonId: seasonId, subType: subType, lastPlayCid: lastPlayCid,
                                    playTimeInSecond: playTimeInSecond, title: page.part)
            let player = VideoPlayerViewController(playInfo: playInfo, initialPlayerInfo: initialPlayerInfo.take())
            player.data = isBangumi ? nil : data

            let seq = pages.map({ PlayInfo(aid: isBangumi ? $0.page : aid, cid: $0.cid, epid: $0.epid, seasonId: seasonId, subType: subType, title: $0.part) })
            if seq.count > 0 {
                player.sequenceProvider = VideoSequenceProvider(seq: seq, currentIndex: indexPath.item)
            }
            present(player, animated: true, completion: nil)
        case replysCollectionView:
            guard let reply = replys?.replies?[indexPath.item] else { return }
            let detail = ReplyDetailViewController(reply: reply)
            present(detail, animated: true)
        case ugcCollectionView:
            let video = allUgcEpisodes[indexPath.item]
            if Settings.showRelatedVideoInCurrentVC {
                aid = video.aid
                cid = video.cid
                previewData = video
                Task { await fetchData() }
            } else {
                let detailVC = VideoDetailViewController.create(aid: video.aid, cid: video.cid, preview: video)
                detailVC.present(from: self)
            }
        case recommandCollectionView:
            if let video = data?.Related[indexPath.item] {
                if Settings.showRelatedVideoInCurrentVC {
                    aid = video.aid
                    cid = video.cid
                    previewData = video
                    Task { await fetchData() }
                } else {
                    let detailVC = VideoDetailViewController.create(aid: video.aid, cid: video.cid, preview: video)
                    detailVC.present(from: self)
                }
            }
        default:
            break
        }
    }
}

extension VideoDetailViewController: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        switch collectionView {
        case pageRangeCollectionView:
            return pageRanges.count
        case pageCollectionView:
            return pages.count
        case replysCollectionView:
            return replys?.replies?.count ?? 0
        case ugcCollectionView:
            return allUgcEpisodes.count
        case recommandCollectionView:
            return data?.Related.count ?? 0
        default:
            return 0
        }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        switch collectionView {
        case pageRangeCollectionView:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "BLTextOnlyCollectionViewCell", for: indexPath) as! BLTextOnlyCollectionViewCell
            cell.titleLabel.text = pageRanges[indexPath.item].title
            return cell
        case pageCollectionView:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "BLTextOnlyCollectionViewCell", for: indexPath) as! BLTextOnlyCollectionViewCell
            let page = pages[indexPath.item]
            cell.titleLabel.text = page.part
            return cell
        case replysCollectionView:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: String(describing: ReplyCell.self), for: indexPath) as! ReplyCell
            if let reply = replys?.replies?[indexPath.item] {
                cell.config(replay: reply)
            }
            return cell
        case ugcCollectionView:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: String(describing: RelatedVideoCell.self), for: indexPath) as! RelatedVideoCell
            let record = allUgcEpisodes[indexPath.row]
            cell.update(data: record)
            return cell
        case recommandCollectionView:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: String(describing: RelatedVideoCell.self), for: indexPath) as! RelatedVideoCell
            if let related = data?.Related[indexPath.row] {
                cell.update(data: related)
            }
            return cell
        default:
            return UICollectionViewCell()
        }
    }
}

extension VideoDetailViewController {
    /// 与 Storyboard 详情页安全区内缩对齐（tvOS 80pt 安全区 + 56pt = 136pt）。
    private static let detailSectionHorizontalInset: CGFloat = 56

    func makePageCollectionViewLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout {
            _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0),
                                                  heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(widthDimension: .absolute(270), heightDimension: .absolute(120))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = .init(top: 0, leading: Self.detailSectionHorizontalInset, bottom: 0, trailing: Self.detailSectionHorizontalInset)
            section.orthogonalScrollingBehavior = .continuous
            section.interGroupSpacing = BLTheme.Spacing.gridColumnGap
            return section
        }
    }

    func makePageRangeCollectionViewLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout {
            _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0),
                                                  heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(widthDimension: .absolute(200), heightDimension: .fractionalHeight(1))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = .init(top: 0, leading: Self.detailSectionHorizontalInset, bottom: 0, trailing: Self.detailSectionHorizontalInset)
            section.orthogonalScrollingBehavior = .continuous
            section.interGroupSpacing = BLTheme.Spacing.gridColumnGap
            return section
        }
    }

    func makeRelatedVideoCollectionViewLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout {
            _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0),
                                                  heightDimension: .estimated(240))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.20), heightDimension: .estimated(240))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = .init(top: 28, leading: Self.detailSectionHorizontalInset, bottom: 16, trailing: Self.detailSectionHorizontalInset)
            section.orthogonalScrollingBehavior = .continuous
            section.interGroupSpacing = BLTheme.Spacing.gridColumnGap
            return section
        }
    }

    func makeReplyCollectionViewLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout {
            _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0 / 3.0),
                                                  heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0),
                                                   heightDimension: .absolute(320))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, repeatingSubitem: item, count: 3)
            group.interItemSpacing = .fixed(BLTheme.Spacing.gridColumnGapCompact)
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = .init(top: 12, leading: Self.detailSectionHorizontalInset, bottom: 24, trailing: Self.detailSectionHorizontalInset)
            section.interGroupSpacing = BLTheme.Spacing.gridRowGapCompact
            return section
        }
    }
}

class RelatedVideoCell: BLMotionCollectionViewCell {
    let titleLabel = MarqueeLabel()
    let imageView = UIImageView()

    override var focusShadowRect: CGRect? { imageView.frame }

    override func setup() {
        super.setup()
        scaleFactor = BLTheme.Focus.cardScale
        contentView.addSubview(imageView)
        contentView.addSubview(titleLabel)
        imageView.snp.makeConstraints { make in
            make.top.left.right.equalToSuperview()
            make.height.equalTo(imageView.snp.width).dividedBy(BLTheme.Layout.mediaAspectRatio)
        }
        imageView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
        imageView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.backgroundColor = BLTheme.Color.mediaPlaceholder

        titleLabel.snp.makeConstraints { make in
            make.left.right.bottom.equalToSuperview()
            make.top.equalTo(imageView.snp.bottom).offset(10)
        }
        titleLabel.setContentHuggingPriority(.required, for: .vertical)
        BLTheme.Typography.apply(BLTheme.Typography.cardTitleCompact, to: titleLabel, color: BLTheme.Color.primaryText)
        titleLabel.fadeLength = 60
        stopScroll()
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    func update(data: any DisplayData) {
        titleLabel.text = data.title
        accessibilityLabel = data.title
        imageView.kf.setImage(with: data.pic, options: [.processor(DownsamplingImageProcessor(size: CGSize(width: 360, height: 202))), .cacheOriginalImage])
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

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.kf.cancelDownloadTask()
        imageView.image = nil
        stopScroll()
    }
}

/// 视频简介阅读区：内容层使用柔和底板与焦点高亮，不套用 Liquid Glass。
class NoteDetailView: UIControl {
    let label = UILabel()
    var onPrimaryAction: ((NoteDetailView) -> Void)?
    private let backgroundView = UIView()

    init() {
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    func setup() {
        addSubview(backgroundView)
        backgroundView.backgroundColor = BLTheme.Color.contentCardFocusedSurface
        backgroundView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.contentCard))
        backgroundView.layer.shadowOffset = BLTheme.Focus.shadowOffset
        backgroundView.layer.shadowOpacity = BLTheme.Focus.shadowOpacity
        backgroundView.layer.shadowRadius = BLTheme.Focus.shadowRadius
        backgroundView.alpha = 0
        backgroundView.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview()
            make.leading.equalToSuperview().offset(-20)
            make.trailing.equalToSuperview().offset(20)
        }

        addSubview(label)
        label.numberOfLines = 0
        BLTheme.Typography.apply(BLTheme.Typography.subtitle, to: label, color: BLTheme.Color.secondaryText)
        label.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalToSuperview().offset(14)
            make.bottom.lessThanOrEqualToSuperview().offset(-14)
        }

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "查看完整简介"
    }

    override var accessibilityLabel: String? {
        get { label.text }
        set { super.accessibilityLabel = newValue }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        coordinator.addCoordinatedAnimations {
            self.backgroundView.alpha = self.isFocused ? 1 : 0
            self.label.textColor = self.isFocused ? BLTheme.Color.primaryText : BLTheme.Color.secondaryText
            if self.isFocused, !UIAccessibility.isReduceMotionEnabled {
                self.backgroundView.transform = CGAffineTransform(scaleX: 1.02, y: 1.02)
            } else {
                self.backgroundView.transform = .identity
            }
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesEnded(presses, with: event)
        if presses.first?.type == .select {
            sendActions(for: .primaryActionTriggered)
            onPrimaryAction?(self)
        }
    }
}

class ContentDetailViewController: UIViewController {
    private let titleLabel = UILabel()
    private let contentTextView = UITextView()

    static func createDesp(content: String) -> ContentDetailViewController {
        let vc = ContentDetailViewController()
        vc.titleLabel.text = "简介"
        vc.contentTextView.text = content
        return vc
    }

    static func createReply(content: String) -> ContentDetailViewController {
        let vc = ContentDetailViewController()
        vc.titleLabel.text = "评论"
        vc.contentTextView.text = content
        return vc
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        [contentTextView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(titleLabel)
        view.addSubview(contentTextView)
        BLTheme.Typography.apply(BLTheme.Typography.pageTitle, to: titleLabel, color: BLTheme.Color.primaryText)
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide.snp.top).offset(24)
            make.centerX.equalToSuperview()
        }
        contentTextView.font = BLTheme.Typography.body
        contentTextView.textColor = BLTheme.Color.primaryText
        contentTextView.adjustsFontForContentSizeCategory = true
        contentTextView.backgroundColor = .clear
        contentTextView.textContainerInset = UIEdgeInsets(top: 24, left: 0, bottom: 48, right: 0)
        contentTextView.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        contentTextView.isScrollEnabled = true
        contentTextView.isUserInteractionEnabled = true
        contentTextView.isSelectable = true
        contentTextView.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(24)
            make.leading.equalTo(view.safeAreaLayoutGuide.snp.leading).offset(BLTheme.Spacing.screenHorizontal)
            make.trailing.equalTo(view.safeAreaLayoutGuide.snp.trailing).offset(-BLTheme.Spacing.screenHorizontal)
            make.bottom.equalTo(view.safeAreaLayoutGuide.snp.bottom).offset(-BLTheme.Spacing.screenVertical)
        }
    }
}
