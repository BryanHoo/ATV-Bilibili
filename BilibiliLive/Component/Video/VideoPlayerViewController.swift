//
//  VideoPlayerViewController.swift
//  BilibiliLive
//
//  Created by yicheng on 2024/5/23.
//

import AVKit
import Combine
import UIKit

enum VideoPlayerMode {
    case regular
    case preview
    case feedFlow
}

class VideoPlayerViewController: CommonPlayerViewController {
    var data: VideoDetail? {
        didSet { viewModel.useInitialVideoDetail(data) }
    }

    var sequenceProvider: VideoSequenceProvider?
    var onLoadFailure: ((String) -> Void)?
    var onPlayInfoChanged: ((PlayInfo) -> Void)?
    var onDismissWithPlayInfo: ((PlayInfo) -> Void)?

    private let playMode: VideoPlayerMode
    private let playContextCache: PlayContextCache?
    private let mediaWarmupManager: PlayerMediaWarmupManager?
    private let previewMuted: Bool
    private let viewModel: VideoPlayerViewModel
    private var cancelable = Set<AnyCancellable>()
    private var neighborPreloadTask: Task<Void, Never>?
    private var currentRetryKey: String
    private var hasRetriedCurrentItem = false
    private var isStopping = false
    private var feedNavigationTask: Task<Void, Never>?

    init(playInfo: PlayInfo,
         initialPlayerInfo: InitialPlayerInfo? = nil,
         playMode: VideoPlayerMode = .regular,
         playContextCache: PlayContextCache? = nil,
         mediaWarmupManager: PlayerMediaWarmupManager? = nil,
         previewMuted: Bool = true,
         startTimeOverride: Int? = nil)
    {
        self.playMode = playMode
        self.playContextCache = playContextCache
        self.mediaWarmupManager = mediaWarmupManager
        self.previewMuted = previewMuted
        viewModel = VideoPlayerViewModel(playInfo: playInfo,
                                         initialPlayerInfo: initialPlayerInfo,
                                         playMode: playMode,
                                         playContextCache: playContextCache,
                                         mediaWarmupManager: mediaWarmupManager,
                                         previewMuted: previewMuted,
                                         startTimeOverride: startTimeOverride)
        currentRetryKey = playInfo.sequenceKey
        super.init(nibName: nil, bundle: nil)
        if playMode == .preview {
            showsPlaybackControls = false
            allowsPictureInPicturePlayback = false
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var currentPlayInfo: PlayInfo {
        viewModel.currentPlayInfo
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        viewModel.sequenceProvider = sequenceProvider
        viewModel.onPlayInfoChanged = { [weak self] info in
            self?.handlePlayInfoChanged(info)
        }
        viewModel.onShowDetail = { [weak self] info in
            self?.showDetail(for: info)
        }
        viewModel.loadResult.receive(on: DispatchQueue.main).sink { [weak self] result in
            switch result {
            case let .failure(err):
                self?.handleLoadFailure(message: err)
            case let .success(plugins):
                self?.neighborPreloadTask?.cancel()
                self?.removeAllPlugins()
                plugins.forEach { self?.addPlugin(plugin: $0) }
                self?.neighborPreloadTask = Task { [weak self] in
                    await self?.viewModel.preloadNeighborsIfNeeded()
                }
            }
        }.store(in: &cancelable)

        if playMode == .regular {
            viewModel.onExit = { [weak self] in
                self?.dismiss(animated: true)
            }
        }

        if playMode == .feedFlow {
            let press = FeedNavigationPressRecognizer(target: self, action: #selector(handleFeedNavigationPress(_:)))
            press.allowedPressTypes = [UIPress.PressType.upArrow, .downArrow].map { NSNumber(value: $0.rawValue) }
            press.delegate = self
            view.addGestureRecognizer(press)
        }

        if playMode != .preview {
            let center = NotificationCenter.default
            center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] notification in
                    guard let item = notification.object as? AVPlayerItem else { return }
                    self?.handlePlaybackFailure(item)
                }.store(in: &cancelable)
            // tvOS 在场景失活后、应用失活前就会暂停 AVPlayer，必须在场景通知中读取播放意图。
            center.addObserver(self, selector: #selector(willDeactivate(_:)), name: UIScene.willDeactivateNotification, object: nil)
            center.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
            center.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        }
        viewModel.load()
    }

    private var canRestorePlayback: Bool {
        !isStopping && !isBeingDismissed && view.window != nil && presentedViewController == nil &&
            !PipRecorder.shared.playingPipViewController.contains { $0 === self }
    }

    @objc private func willDeactivate(_ notification: Notification) {
        guard let scene = notification.object as? UIScene, scene === view.window?.windowScene,
              canRestorePlayback, !viewModel.isLoading, let player = playerVC.player else { return }
        viewModel.recovery.resignActive(playing: player.timeControlStatus != .paused, time: player.currentTime().seconds)
    }

    @objc private func didEnterBackground() {
        viewModel.recovery.enterBackground()
    }

    @objc private func didBecomeActive() {
        guard viewModel.recovery.becomeActive(), canRestorePlayback else { return }
        // 系统已恢复画面和播放时保留现有缓冲，否则重新取流并从退到桌面前的位置起播。
        if playerVC.player?.timeControlStatus == .playing && playerVC.isReadyForDisplay { return }
        viewModel.retryCurrent()
    }

    override func viewDidDisappear(_ animated: Bool) {
        let isExiting = isBeingDismissed || isMovingFromParent || navigationController?.isBeingDismissed == true
        let dismissPlayInfo = playMode == .feedFlow ? viewModel.currentPlayInfo : nil
        super.viewDidDisappear(animated)
        guard isExiting else { return }
        if playMode == .feedFlow {
            if let dismissPlayInfo {
                onDismissWithPlayInfo?(dismissPlayInfo)
            }
        }
        stopAsyncWork()
    }

    override func stopPlayback() {
        stopAsyncWork()
        super.stopPlayback()
    }

    override func playerDidStall(player: AVPlayer) {
        guard playMode == .feedFlow, UIApplication.shared.applicationState == .active else { return }
        attemptRetryOrShowRecovery(message: "播放卡住了，请选择重试或切换下一条。")
    }

    override func playerDidFail(player: AVPlayer) {
        if playMode == .preview {
            onLoadFailure?("预览加载失败")
            return
        }
        guard playMode == .feedFlow, UIApplication.shared.applicationState == .active else { return }
        attemptRetryOrShowRecovery(message: "当前视频加载失败，请选择重试或切换下一条。")
    }

    private func handlePlayInfoChanged(_ info: PlayInfo) {
        neighborPreloadTask?.cancel()
        neighborPreloadTask = nil
        if currentRetryKey != info.sequenceKey {
            currentRetryKey = info.sequenceKey
            hasRetriedCurrentItem = false
        }
        onPlayInfoChanged?(info)
    }

    private func stopAsyncWork() {
        guard !isStopping else { return }
        isStopping = true
        feedNavigationTask?.cancel()
        neighborPreloadTask?.cancel()
        neighborPreloadTask = nil
        viewModel.cancelLoading()
        cancelable.removeAll()
        Task { [mediaWarmupManager] in
            await mediaWarmupManager?.cancelAll()
        }
    }

    private func handleLoadFailure(message: String) {
        switch playMode {
        case .preview:
            onLoadFailure?(message)
        case .feedFlow:
            attemptRetryOrShowRecovery(message: message)
        case .regular:
            guard viewModel.recovery.seconds != nil else {
                showErrorAlertAndExit(message: message)
                return
            }
            showRecoveryAlert(message: message)
        }
    }

    private func attemptRetryOrShowRecovery(message: String) {
        guard !viewModel.isLoading else { return }
        guard !hasRetriedCurrentItem else {
            showRecoveryAlert(message: message)
            return
        }
        hasRetriedCurrentItem = true
        viewModel.retryCurrent()
    }

    private func showRecoveryAlert(message: String) {
        guard !isStopping, presentedViewController == nil else { return }
        let alert = UIAlertController(title: "播放异常", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "重试", style: .default) { [weak self] _ in
            self?.hasRetriedCurrentItem = true
            self?.viewModel.retryCurrent()
        })
        if playMode == .feedFlow {
            alert.addAction(UIAlertAction(title: "下一条", style: .default) { [weak self] _ in
                Task { [weak self] in
                    if await self?.viewModel.playNextFromSequence() == false {
                        self?.dismiss(animated: true)
                    }
                }
            })
            alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        } else {
            alert.addAction(UIAlertAction(title: "退出播放", style: .cancel) { [weak self] _ in
                self?.dismiss(animated: true)
            })
        }
        present(alert, animated: true)
    }

    private func showDetail(for info: PlayInfo) {
        guard playMode != .preview else { return }
        let detailVC: VideoDetailViewController
        if let seasonId = info.seasonId, seasonId > 0 {
            detailVC = VideoDetailViewController.create(seasonId: seasonId)
        } else {
            detailVC = VideoDetailViewController.create(aid: info.aid, cid: info.cid, epid: info.epid)
        }
        detailVC.present(from: self, direatlyEnterVideo: false)
    }

    private var canNavigateFeedWithRemote: Bool {
        playMode == .feedFlow && presentingViewController != nil && view.window != nil &&
            !isStopping && !isBeingDismissed && presentedViewController == nil &&
            isPlayingWithHiddenTransportBar
    }

    @objc private func handleFeedNavigationPress(_ gesture: FeedNavigationPressRecognizer) {
        guard gesture.state == .began, let direction = gesture.direction,
              canNavigateFeedWithRemote, feedNavigationTask == nil
        else { return }

        feedNavigationTask = Task { [weak self] in
            guard let self else { return }
            defer { self.feedNavigationTask = nil }

            if direction == .downArrow {
                _ = await self.viewModel.playNextFromSequence()
            } else {
                _ = await self.viewModel.playPreviousFromSequence()
            }
        }
    }
}

extension VideoPlayerViewController: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
        canNavigateFeedWithRemote
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive _: UIPress) -> Bool {
        canNavigateFeedWithRemote
    }
}

private final class FeedNavigationPressRecognizer: UIGestureRecognizer {
    private(set) var direction: UIPress.PressType?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        guard state == .possible,
              let press = presses.first(where: { $0.type == .upArrow || $0.type == .downArrow })
        else { return }
        direction = press.type
        state = .began
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        // Remain active until the direction that started the gesture is released.
        guard state == .began, let direction, presses.contains(where: { $0.type == direction }) else { return }
        state = .ended
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        state = .cancelled
    }

    override func reset() {
        super.reset()
        direction = nil
    }
}
