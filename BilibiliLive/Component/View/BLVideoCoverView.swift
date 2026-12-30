import Kingfisher
import UIKit

/// 三种列表封面共用图层顺序，进度始终位于统计文字的渐变遮罩之上。
final class BLVideoCoverView: UIImageView {
    static let thumbnailProcessor = DownsamplingImageProcessor(size: CGSize(width: 360, height: 202))
    private weak var cell: UICollectionViewCell?
    private let store = AccountManager.shared.watchProgress
    private var watchID: WatchID?
    private var historyDuration: Int?
    private var progress: WatchProgress?
    private let track = UIView()
    private let fill = UIView()

    private(set) lazy var overlayView: BLOverlayView = {
        let overlay = BLOverlayView(frame: bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(overlay, belowSubview: track)
        return overlay
    }()

    init(cell: UICollectionViewCell) {
        self.cell = cell
        super.init(frame: .zero)
        cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
        clipsToBounds = true
        contentMode = .scaleAspectFill
        backgroundColor = BLTheme.Color.mediaPlaceholder

        track.isHidden = true
        track.backgroundColor = BLTheme.Color.onMediaText.withAlphaComponent(0.38)
        fill.backgroundColor = BLTheme.Color.accent
        track.addSubview(fill)
        addSubview(track)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshProgress),
                                               name: WatchProgressStore.didChange, object: store)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func loadThumbnail(_ url: URL?) {
        kf.cancelDownloadTask()
        let original = url?.videoCoverURL
        var options: KingfisherOptionsInfo = [.processor(Self.thumbnailProcessor)]
        if let original, let thumbnail = original.videoThumbnailURL {
            // 缩略图沿用原图的键和列表处理器，详情页可直接命中首帧，高清原图仍单独缓存。
            let resource = KF.ImageResource(downloadURL: thumbnail, cacheKey: original.cacheKey)
            options.append(.alternativeSources([.network(original)]))
            kf.setImage(with: resource, options: options)
        } else {
            kf.setImage(with: original, options: options)
        }
    }

    func configure(with data: any DisplayData) {
        let overlay = data.overlay
        overlayView.isHidden = overlay == nil
        if let overlay, overlay.historyDuration == nil { overlayView.configure(overlay) }
        setProgress(for: data.watchID, initial: data.watchProgress, historyDuration: overlay?.historyDuration)
    }

    func setProgress(for id: WatchID?, initial: WatchProgress? = nil, historyDuration: Int? = nil) {
        watchID = id
        self.historyDuration = historyDuration
        display(id.flatMap { store[$0] } ?? initial)
    }

    @objc private func refreshProgress() {
        guard let watchID, let progress = store[watchID], progress != self.progress else { return }
        display(progress)
    }

    private func display(_ progress: WatchProgress?) {
        self.progress = progress
        track.isHidden = progress == nil
        cell?.accessibilityValue = progress.map {
            $0.fraction == 1 ? "已看完" : "已观看 \(max(1, Int($0.fraction * 100)))%"
        }
        // 历史页原有的时间文字也跟随本地播放位置，避免刚返回时与进度条不一致。
        if let historyDuration {
            let current = TimeInterval(progress?.position ?? 0).timeString()
            let total = TimeInterval(progress?.duration ?? max(0, historyDuration)).timeString()
            overlayView.configure(DisplayOverlay(leftItems: [], rightItems: [.init(text: "\(current)/\(total)")]))
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let progress else { return }
        // 在圆角之间的直边上计算比例，刚开始观看的短进度也不会被封面裁掉。
        let inset = BLTheme.Radius.mediaCard
        let width = max(0, bounds.width - 2 * inset)
        let height: CGFloat = 5
        track.frame = CGRect(x: inset, y: bounds.height - height, width: width, height: height)
        fill.frame = CGRect(x: 0, y: 0, width: min(width, max(height, width * progress.fraction)), height: height)
    }
}
