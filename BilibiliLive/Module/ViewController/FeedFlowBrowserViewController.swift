//
//  FeedFlowBrowserViewController.swift
//  BilibiliLive
//
//  Created by OpenAI on 2026/4/6.
//

import Kingfisher
import SnapKit
import UIKit

class FeedFlowBrowserViewController: UIViewController, BLTabBarContentVCProtocol {
    private let preloadDelayNs: UInt64 = 1_000_000_000
    private let dataSource: FeedFlowDataSource

    private var items = [FeedFlowItem]()
    private var itemIndices = [String: Int]()
    private var focusedIndex = 0
    private var isBrowserVisible = false
    private var canPreview: Bool {
        isBrowserVisible && !isPresentingFeedFlow && presentedViewController == nil &&
            UIApplication.shared.applicationState == .active && viewIfLoaded?.window != nil
    }

    private var previewItem: FeedFlowItem?
    private var previewTask: Task<Void, Never>?
    private var playbackWarmupTask: Task<Void, Never>?
    private var dataLoadTask: Task<Void, Never>?
    private var loadMoreTask: Task<Void, Never>?
    private var loadGeneration = 0
    private let playContextCache = PlayContextCache()
    private lazy var mediaWarmupManager = PlayerMediaWarmupManager(playContextCache: playContextCache)
    private lazy var sequenceProvider = VideoSequenceProvider(seq: [])
    private var lastPlayedItemIdentity: String?
    private var isPresentingFeedFlow = false
    private var activeReloadToken = ""
    private var lastReloadDate = Date.distantPast

    private var previewController: VideoPlayerViewController?

    private lazy var listCollectionView: UICollectionView = {
        let layout = UICollectionViewCompositionalLayout { _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(132))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(132))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: groupSize, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = 16
            section.contentInsets = NSDirectionalEdgeInsets(top: 24, leading: 0, bottom: 24, trailing: 20)
            return section
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.clipsToBounds = false
        collectionView.allowsSelection = true
        collectionView.register(FeedFlowListCell.self, forCellWithReuseIdentifier: FeedFlowListCell.reuseID)
        return collectionView
    }()

    private let listTitleLabel: UILabel = {
        let label = UILabel()
        BLTheme.Typography.apply(BLTheme.Typography.heroTitle, to: label, color: BLTheme.Color.onMediaText)
        return label
    }()

    private let previewHostView: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        return view
    }()

    private let previewPlaceholderView: UIImageView = {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        return iv
    }()

    private let previewLoadingView = UIActivityIndicatorView(style: .large)

    // 视频亮度不可控，提示和加载状态仅在文字、图标下方压暗，避免看起来像焦点按钮。
    static let overlayBackgroundColor = BLTheme.Color.scrim
    private let leftGradient = CAGradientLayer()

    private let previewTitleLabel: UILabel = {
        let label = UILabel()
        BLTheme.Typography.apply(BLTheme.Typography.heroTitle, to: label, color: BLTheme.Color.onMediaText)
        label.numberOfLines = 2
        return label
    }()

    private let previewMetaLabel: UILabel = {
        let label = UILabel()
        BLTheme.Typography.apply(BLTheme.Typography.cardTitleCompact, to: label, color: BLTheme.Color.onMediaSecondaryText)
        label.numberOfLines = 2
        return label
    }()

    private let previewHintLabel: UILabel = {
        let label = UILabel()
        BLTheme.Typography.apply(BLTheme.Typography.caption, to: label, color: BLTheme.Color.onMediaTertiaryText)
        label.numberOfLines = 2
        return label
    }()

    private let emptyStateLabel: UILabel = {
        let label = UILabel()
        BLTheme.Typography.apply(BLTheme.Typography.cardTitle, to: label, color: BLTheme.Color.onMediaSecondaryText)
        label.numberOfLines = 2
        label.textAlignment = .center
        label.isHidden = true
        return label
    }()

    init(dataSource: FeedFlowDataSource) {
        self.dataSource = dataSource
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        [listCollectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        restoresFocusAfterTransition = false
        view.backgroundColor = .black
        setupUI()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
        reloadData()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        previewTask?.cancel()
        playbackWarmupTask?.cancel()
        dataLoadTask?.cancel()
        loadMoreTask?.cancel()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if activeReloadToken != dataSource.reloadToken {
            reloadData()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isBrowserVisible = false
        suspendPreview(cancelWarmups: !isPresentingFeedFlow)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // 转场期间仍需展示封面，等画面完全离开后再释放。
        previewPlaceholderView.kf.setImage(with: nil as URL?)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isBrowserVisible = true
        isPresentingFeedFlow = false
        guard !autoReloadIfNeeded() else { return }
        syncSelectionFromSequenceProvider()
        resumePreviewIfNeeded()
    }

    @objc private func handleAppWillResignActive() {
        guard isBrowserVisible, !isPresentingFeedFlow else { return }
        suspendPreview(cancelWarmups: true)
    }

    @objc private func handleAppDidBecomeActive() {
        guard canPreview else { return }
        guard !autoReloadIfNeeded() else { return }
        resumePreviewIfNeeded()
    }

    func reloadData() {
        loadGeneration += 1
        let generation = loadGeneration
        dataLoadTask?.cancel()
        loadMoreTask?.cancel()
        loadMoreTask = nil
        lastReloadDate = Date()
        activeReloadToken = dataSource.reloadToken
        dataSource.reset()
        suspendPreview(cancelWarmups: true)
        items = []
        itemIndices = [:]
        focusedIndex = 0
        lastPlayedItemIdentity = nil
        configureSequenceProvider(with: [])
        listTitleLabel.text = dataSource.title
        listCollectionView.reloadData()
        emptyStateLabel.isHidden = true
        previewTitleLabel.text = nil
        previewMetaLabel.text = nil
        previewHintLabel.text = dataSource.loadingHintText
        previewLoadingView.startAnimating()
        dataLoadTask = Task { [weak self] in
            await self?.refreshFromStart(generation: generation)
        }
    }

    @discardableResult
    private func autoReloadIfNeeded() -> Bool {
        guard let reloadInterval = dataSource.autoReloadInterval else { return false }
        guard Date().timeIntervalSince(lastReloadDate) > reloadInterval else { return false }
        reloadData()
        return true
    }

    @MainActor
    private func loadMoreItemsIfNeeded(targetCount: Int, maxSourcePages: Int) async {
        // 焦点、滚动与连播共用同一任务。末尾等待者需要等到新条目写入播放序列。
        if let loadMoreTask {
            await loadMoreTask.value
            return
        }
        let activeIndex = max(focusedIndex, sequenceProvider.currentIndex)
        guard items.count < targetCount || items.count - activeIndex - 1 < dataSource.trailingPrefetchTargetCount else { return }
        let generation = loadGeneration
        let task = Task { [weak self, dataSource] in
            defer {
                if self?.loadGeneration == generation { self?.loadMoreTask = nil }
            }
            do {
                let appended = try await dataSource.loadMoreItems(targetCount: targetCount, maxSourcePages: maxSourcePages)
                guard let self, !Task.isCancelled, generation == loadGeneration, !appended.isEmpty else { return }
                appendLoadedItems(appended)
                await playContextCache.trim(keeping: sequenceProvider.neighborItems(radius: 2))
            } catch {
                guard let self, !Task.isCancelled, generation == loadGeneration else { return }
                previewLoadingView.stopAnimating()
                emptyStateLabel.text = dataSource.loadFailureText
                emptyStateLabel.isHidden = false
                previewHintLabel.text = "\(error)"
            }
        }
        loadMoreTask = task
        await task.value
    }

    private func configureSequenceProvider(with items: [FeedFlowItem]) {
        sequenceProvider = VideoSequenceProvider(seq: items.map(\.playInfo))
        sequenceProvider.onNeedMore = { [weak self] in
            await self?.loadMoreItemsIfNeeded(targetCount: self?.dataSource.trailingPrefetchTargetCount ?? 8,
                                              maxSourcePages: self?.dataSource.trailingMaxSourcePages ?? 3)
        }
    }

    @MainActor
    private func refreshFromStart(generation: Int) async {
        do {
            let refreshedItems = try await dataSource.refreshFromStart(targetCount: dataSource.initialTargetCount,
                                                                       maxSourcePages: dataSource.initialMaxSourcePages)
            guard !Task.isCancelled, generation == loadGeneration else { return }
            if refreshedItems.isEmpty {
                guard items.isEmpty else { return }
                restoreEmptyState()
                return
            }
            applyFreshItems(refreshedItems)
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            if items.isEmpty {
                previewLoadingView.stopAnimating()
                emptyStateLabel.text = dataSource.loadFailureText
                emptyStateLabel.isHidden = false
                previewHintLabel.text = "\(error)"
            }
        }
    }

    @MainActor
    private func applyFreshItems(_ refreshedItems: [FeedFlowItem]) {
        items = []
        itemIndices = [:]
        appendUniqueItems(refreshedItems)
        configureSequenceProvider(with: items)
        previewLoadingView.stopAnimating()
        emptyStateLabel.isHidden = true
        listCollectionView.reloadData()
        syncSelectionFromSequenceProvider()
    }

    @MainActor
    private func restoreEmptyState() {
        previewLoadingView.stopAnimating()
        emptyStateLabel.text = dataSource.emptyStateText
        emptyStateLabel.isHidden = false
        previewHintLabel.text = dataSource.emptyHintText
    }

    @MainActor
    private func appendUniqueItems(_ appended: [FeedFlowItem]) {
        // 列表只在末尾追加，去重和全屏返回时的焦点定位共用同一份索引。
        for item in appended where itemIndices[item.identityKey] == nil {
            itemIndices[item.identityKey] = items.count
            items.append(item)
        }
    }

    @MainActor
    private func appendLoadedItems(_ appended: [FeedFlowItem]) {
        let start = items.count
        appendUniqueItems(appended)
        guard items.count > start else { return }
        sequenceProvider.append(items[start...].map(\.playInfo))
        let indexPaths = (start..<items.count).map { IndexPath(item: $0, section: 0) }
        guard listCollectionView.numberOfItems(inSection: 0) == start else {
            listCollectionView.reloadData()
            return
        }
        listCollectionView.performBatchUpdates {
            listCollectionView.insertItems(at: indexPaths)
        }
    }

    private func setupUI() {
        view.addSubview(previewHostView)
        previewHostView.addSubview(previewPlaceholderView)
        view.addSubview(previewLoadingView)

        previewHostView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        previewPlaceholderView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        previewLoadingView.hidesWhenStopped = true
        previewLoadingView.color = .white
        previewLoadingView.backgroundColor = Self.overlayBackgroundColor
        previewLoadingView.cornerConfiguration = .capsule()
        previewLoadingView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(88)
        }

        leftGradient.colors = [Self.overlayBackgroundColor.cgColor, UIColor.clear.cgColor]
        leftGradient.startPoint = CGPoint(x: 0, y: 0.5)
        leftGradient.endPoint = CGPoint(x: 1, y: 0.5)
        view.layer.insertSublayer(leftGradient, above: previewHostView.layer)

        view.addSubview(listTitleLabel)
        view.addSubview(listCollectionView)

        listTitleLabel.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide.snp.top).offset(12)
            make.leading.equalTo(view.safeAreaLayoutGuide)
        }

        listCollectionView.snp.makeConstraints { make in
            make.top.equalTo(listTitleLabel.snp.bottom).offset(18)
            make.leading.equalTo(view.safeAreaLayoutGuide)
            make.bottom.equalTo(view.safeAreaLayoutGuide.snp.bottom).offset(-24)
            make.width.equalTo(470)
        }

        let infoOverlayView = UIStackView(arrangedSubviews: [previewTitleLabel, previewMetaLabel, previewHintLabel])
        infoOverlayView.axis = .vertical
        infoOverlayView.spacing = 8
        infoOverlayView.isUserInteractionEnabled = false
        infoOverlayView.backgroundColor = Self.overlayBackgroundColor
        infoOverlayView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.overlay))
        infoOverlayView.isLayoutMarginsRelativeArrangement = true
        infoOverlayView.directionalLayoutMargins = .init(top: 20, leading: 24, bottom: 20, trailing: 24)
        view.addSubview(infoOverlayView)
        infoOverlayView.snp.makeConstraints { make in
            make.trailing.bottom.equalTo(view.safeAreaLayoutGuide)
            make.width.equalTo(560)
        }

        view.addSubview(emptyStateLabel)
        emptyStateLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.trailing.equalToSuperview().inset(60)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        leftGradient.frame = CGRect(x: 0, y: 0, width: view.bounds.width * 0.5, height: view.bounds.height)
    }

    private func restorePreviewPlaceholder(animated: Bool) {
        let animations = {
            self.previewPlaceholderView.alpha = 1
            self.previewController?.view.alpha = 0
        }
        if animated {
            UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseInOut, animations: animations)
        } else {
            animations()
        }
    }

    private func revealPreview(controller: VideoPlayerViewController) {
        previewLoadingView.stopAnimating()
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseInOut) {
            controller.view.alpha = 1
            self.previewPlaceholderView.alpha = 0
        }
    }

    private func schedulePreview(for item: FeedFlowItem) {
        // 数据回填和焦点同步都可能触发调度。离屏时留给恢复入口处理，同一条目只启动一次。
        guard canPreview, previewItem != item else { return }
        previewItem = item
        previewTask?.cancel()
        playbackWarmupTask?.cancel()
        Task { [mediaWarmupManager] in
            await mediaWarmupManager.cancelAll()
        }
        removePreviewController()
        restorePreviewPlaceholder(animated: false)
        updatePreviewTexts(with: item)
        previewLoadingView.startAnimating()
        emptyStateLabel.isHidden = true
        previewTask = Task { [weak self, preloadDelayNs] in
            try? await Task.sleep(nanoseconds: preloadDelayNs)
            guard let self, !Task.isCancelled else { return }
            previewTask = nil
            guard canPreview, items.indices.contains(focusedIndex),
                  items[focusedIndex] == item
            else {
                previewItem = nil
                return
            }
            // 当前播放器会复用缓存和在途请求。邻居预热留到首帧之后，避免拖慢当前焦点。
            installPreviewController(for: item)
        }
    }

    private func installPreviewController(for item: FeedFlowItem) {
        removePreviewController()
        let controller = VideoPlayerViewController(playInfo: item.playInfo,
                                                   playMode: .preview,
                                                   playContextCache: playContextCache,
                                                   previewMuted: false)
        controller.onLoadFailure = { [weak self, weak controller] _ in
            guard let self, let controller, self.previewController === controller else { return }
            self.previewLoadingView.stopAnimating()
            self.previewItem = nil
            self.previewHintLabel.text = "预览加载失败，按确认键可直接进入播放"
            self.restorePreviewPlaceholder(animated: false)
        }
        controller.onFirstFrameReady = { [weak self, weak controller] in
            guard let self, let controller, self.previewController === controller else { return }
            self.revealPreview(controller: controller)
            self.playbackWarmupTask?.cancel()
            self.playbackWarmupTask = Task { [weak self] in
                await self?.warmupPlaybackMedia(for: item)
            }
        }
        addChild(controller)
        controller.view.alpha = 0
        previewHostView.addSubview(controller.view)
        controller.view.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        controller.didMove(toParent: self)
        controller.view.isUserInteractionEnabled = false
        previewController = controller
    }

    private func removePreviewController() {
        previewController?.onFirstFrameReady = nil
        previewController?.onLoadFailure = nil
        previewController?.stopPlayback()
        previewController?.willMove(toParent: nil)
        previewController?.view.removeFromSuperview()
        previewController?.removeFromParent()
        previewController = nil
    }

    private func suspendPreview(cancelWarmups: Bool = true) {
        previewTask?.cancel()
        previewTask = nil
        previewItem = nil
        previewPlaceholderView.kf.cancelDownloadTask()
        if isBrowserVisible, !isPresentingFeedFlow {
            previewPlaceholderView.kf.setImage(with: nil as URL?)
        }
        previewLoadingView.stopAnimating()
        removePreviewController()
        restorePreviewPlaceholder(animated: false)
        if cancelWarmups {
            playbackWarmupTask?.cancel()
            playbackWarmupTask = nil
            Task { [mediaWarmupManager] in
                await mediaWarmupManager.cancelAll()
            }
        }
    }

    private func updatePreviewTexts(with item: FeedFlowItem) {
        previewTitleLabel.text = item.title
        // 推荐理由属于视频信息，单独保留操作提示，避免长文案挤掉遥控器指引。
        previewMetaLabel.text = [item.metaText, item.reasonText ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        previewHintLabel.text = dataSource.defaultPreviewHintText
        // 空地址也交给 Kingfisher，使上一张封面的迟到回调失效。
        previewPlaceholderView.kf.cancelDownloadTask()
        UIView.transition(with: previewPlaceholderView, duration: 0.25, options: .transitionCrossDissolve) {
            self.previewPlaceholderView.kf.setImage(with: item.coverURL, options: [
                .processor(DownsamplingImageProcessor(size: CGSize(width: 1920, height: 1080))),
            ])
        }
    }

    private func prioritizedPlaybackWarmupInfos(for item: FeedFlowItem) -> [PlayInfo] {
        guard let index = itemIndices[item.identityKey] else { return [item.playInfo] }
        var warmupInfos = [PlayInfo]()
        warmupInfos.append(items[index].playInfo)
        if items.indices.contains(index + 1) {
            warmupInfos.append(items[index + 1].playInfo)
        }
        if items.indices.contains(index - 1) {
            warmupInfos.append(items[index - 1].playInfo)
        }
        return warmupInfos.uniqued()
    }

    private func warmupPlaybackMedia(for item: FeedFlowItem) async {
        let warmupInfos = prioritizedPlaybackWarmupInfos(for: item)
        await playContextCache.trim(keeping: warmupInfos)
        for info in warmupInfos {
            guard !Task.isCancelled else { return }
            guard let resolved = try? await PlayInfoResolver.resolve(info) else { continue }
            if info != item.playInfo {
                await playContextCache.preload(resolved: resolved, mode: .preview)
                guard !Task.isCancelled else { return }
            }
            await playContextCache.preload(resolved: resolved, mode: .regular)
            guard !Task.isCancelled else { return }
            await mediaWarmupManager.preload(resolved: resolved)
        }
    }

    private func resolvedSelectionIndex() -> Int? {
        guard !items.isEmpty else { return nil }
        if let lastPlayedItemIdentity,
           let matchedIndex = itemIndices[lastPlayedItemIdentity]
        {
            return matchedIndex
        }
        return min(sequenceProvider.currentIndex, items.count - 1)
    }

    private func ensureListCollectionViewIsSynced() {
        guard listCollectionView.numberOfItems(inSection: 0) != items.count else { return }
        listCollectionView.reloadData()
        listCollectionView.layoutIfNeeded()
    }

    private func updateSelectionFromPlayInfo(_ playInfo: PlayInfo) {
        let identityKey = FeedFlowItem.identityKey(for: playInfo)
        lastPlayedItemIdentity = identityKey
        guard let matchedIndex = itemIndices[identityKey] else { return }
        focusedIndex = matchedIndex
        sequenceProvider.setCurrentIndex(matchedIndex)
    }

    private func applyReturnedPlaybackSelection(_ playInfo: PlayInfo) {
        updateSelectionFromPlayInfo(playInfo)
        guard isViewLoaded, view.window != nil, presentedViewController == nil else { return }
        syncSelectionFromSequenceProvider()
    }

    private func syncSelectionFromSequenceProvider() {
        guard let targetIndex = resolvedSelectionIndex() else { return }
        ensureListCollectionViewIsSynced()
        guard listCollectionView.numberOfItems(inSection: 0) > targetIndex else { return }
        focusedIndex = targetIndex
        sequenceProvider.setCurrentIndex(targetIndex)
        let targetIndexPath = IndexPath(item: targetIndex, section: 0)
        listCollectionView.selectItem(at: targetIndexPath, animated: false, scrollPosition: .centeredVertically)
        listCollectionView.scrollToItem(at: targetIndexPath, at: .centeredVertically, animated: false)
        schedulePreview(for: items[targetIndex])
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    private func resumePreviewIfNeeded() {
        guard previewController == nil, previewTask == nil, !items.isEmpty else { return }
        let targetIndex = min(focusedIndex, items.count - 1)
        schedulePreview(for: items[targetIndex])
    }

    private func enterFlow(at index: Int) {
        guard items.indices.contains(index) else { return }
        isPresentingFeedFlow = true
        focusedIndex = index
        sequenceProvider.setCurrentIndex(index)
        lastPlayedItemIdentity = items[index].identityKey
        let startTimeOverride = previewStartTimeForFlowEntry(at: index)
        suspendPreview(cancelWarmups: false)
        let player = VideoPlayerViewController(playInfo: items[index].playInfo,
                                               playMode: .feedFlow,
                                               playContextCache: playContextCache,
                                               mediaWarmupManager: mediaWarmupManager,
                                               startTimeOverride: startTimeOverride)
        player.sequenceProvider = sequenceProvider
        player.onPlayInfoChanged = { [weak self] info in
            MainActor.callSafely {
                self?.updateSelectionFromPlayInfo(info)
            }
        }
        player.onDismissWithPlayInfo = { [weak self] info in
            MainActor.callSafely {
                self?.applyReturnedPlaybackSelection(info)
            }
        }
        present(player, animated: true)
    }

    private func previewStartTimeForFlowEntry(at index: Int) -> Int? {
        guard let previewController,
              items.indices.contains(index),
              FeedFlowItem.identityKey(for: previewController.currentPlayInfo) == items[index].identityKey
        else {
            return nil
        }
        return previewController.currentPlaybackTimeInSeconds()
    }
}

extension FeedFlowBrowserViewController: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: FeedFlowListCell.reuseID, for: indexPath) as! FeedFlowListCell
        let item = items[indexPath.item]
        cell.configure(with: item)
        cell.onLongPress = { [weak self] in
            guard let self else { return }
            VideoQuickActionMenu.shared.present(aid: item.aid, title: item.title, from: self)
        }
        return cell
    }

    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
        guard let targetIndex = resolvedSelectionIndex() else { return nil }
        return IndexPath(item: targetIndex, section: 0)
    }
}

extension FeedFlowBrowserViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        enterFlow(at: indexPath.item)
    }

    func collectionView(_ collectionView: UICollectionView,
                        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
                        with coordinator: UIFocusAnimationCoordinator)
    {
        guard let nextIndexPath = context.nextFocusedIndexPath,
              items.indices.contains(nextIndexPath.item)
        else { return }
        focusedIndex = nextIndexPath.item
        collectionView.selectItem(at: nextIndexPath, animated: true, scrollPosition: .centeredVertically)
        sequenceProvider.setCurrentIndex(focusedIndex)
        schedulePreview(for: items[focusedIndex])
        if items.count - focusedIndex - 1 < dataSource.trailingPrefetchTargetCount {
            Task {
                await loadMoreItemsIfNeeded(targetCount: dataSource.trailingPrefetchTargetCount,
                                            maxSourcePages: dataSource.trailingMaxSourcePages)
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard indexPath.item >= items.count - 4 else { return }
        Task {
            await loadMoreItemsIfNeeded(targetCount: dataSource.trailingPrefetchTargetCount,
                                        maxSourcePages: dataSource.trailingMaxSourcePages)
        }
    }
}
