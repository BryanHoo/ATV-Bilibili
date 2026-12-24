//
// Created by Yam on 2024/6/9.
//

import Alamofire
import Combine
import Kingfisher
import SnapKit
import UIKit

class ReplyDetailViewController: UIViewController {
    private var scrollView: UIScrollView!
    private var contentView: UIView!
    private var titleLabel: UILabel!
    private var replyLabel: UIButton!
    private var replyCollectionView: UICollectionView!
    private var replyCollectionHeightConstraint: Constraint?
    private var imageStackView: UIStackView!
    private var buttonStackView: UIStackView!
    private var subscriptions = Set<AnyCancellable>()

    private let reply: Replys.Reply

    init(reply: Replys.Reply) {
        self.reply = reply
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        setUpViews()
        replyLabel.setTitle(reply.content.message, for: .normal)
        replyLabel.setTitleColor(BLTheme.Color.primaryText, for: .normal)
        if let attr = reply.createAttributedString(displayView: replyLabel) {
            replyLabel.setAttributedTitle(attr, for: .normal)
        }

        reply.content.pictures?.compactMap { URL(string: $0.img_src) }.forEach { url in
            let imageView = UIImageView()
            imageView.kf.setImage(with: url)
            imageView.contentMode = .scaleAspectFit
            imageView.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.mediaCard))
            imageView.clipsToBounds = true
            imageView.snp.makeConstraints { make in
                make.height.lessThanOrEqualTo(500)
            }
            imageStackView.addArrangedSubview(imageView)
        }

        reply.content.jump_url?.forEach { url, jump in
            Task { [self] in
                guard let bvId = await ReplyUrlBVParser.parser(url: url) else { return }
                let button = BLCustomTextButton()
                button.title = jump.title
                button.onPrimaryAction = { [weak self] _ in
                    self?.jumpLink(bvid: bvId)
                }
                buttonStackView.addArrangedSubview(button)
            }
        }
    }

    // MARK: - Private

    private func jumpLink(bvid: String) {
        let aid = BvidConvertor.bv2av(bvid: bvid)
        let detailVC = VideoDetailViewController.create(aid: Int(aid), cid: nil)
        detailVC.present(from: self)
    }

    private func makeReplyLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0 / 3.0),
                                                  heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0),
                                                   heightDimension: .absolute(320))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, repeatingSubitem: item, count: 3)
            group.interItemSpacing = .fixed(BLTheme.Spacing.gridColumnGapCompact)
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 12,
                leading: BLTheme.Spacing.screenHorizontal,
                bottom: BLTheme.Spacing.screenVertical,
                trailing: BLTheme.Spacing.screenHorizontal
            )
            section.interGroupSpacing = BLTheme.Spacing.gridRowGapCompact
            return section
        }
    }

    private func setUpViews() {
        scrollView = {
            let scroll = UIScrollView()
            view.addSubview(scroll)
            scroll.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }
            return scroll
        }()

        contentView = {
            let view = UIView()
            scrollView.addSubview(view)
            view.snp.makeConstraints { make in
                make.edges.equalToSuperview()
                make.width.equalToSuperview()
            }
            return view
        }()

        titleLabel = {
            let label = UILabel()
            contentView.addSubview(label)
            BLTheme.Typography.apply(BLTheme.Typography.pageTitle, to: label, color: BLTheme.Color.primaryText)
            label.text = "评论"

            label.snp.makeConstraints { make in
                make.centerX.equalToSuperview()
                make.top.equalToSuperview().offset(BLTheme.Spacing.screenVertical)
            }

            return label
        }()

        replyLabel = {
            let label = UIButton()
            contentView.addSubview(label)
            label.titleLabel?.numberOfLines = 0
            label.titleLabel?.textAlignment = .left
            label.titleLabel?.font = BLTheme.Typography.body
            label.titleLabel?.adjustsFontForContentSizeCategory = true
            label.contentHorizontalAlignment = .left
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            label.snp.makeConstraints { make in
                make.top.equalTo(self.titleLabel.snp.bottom).offset(BLTheme.Spacing.sectionGap)
                make.leading.equalToSuperview().offset(BLTheme.Spacing.screenHorizontal)
                make.trailing.equalToSuperview().offset(-BLTheme.Spacing.screenHorizontal)
            }
            label.titleLabel?.snp.makeConstraints { make in
                make.top.bottom.equalToSuperview()
            }

            return label
        }()

        imageStackView = {
            let stackView = UIStackView()
            stackView.axis = .horizontal
            stackView.distribution = .fillEqually
            stackView.spacing = 24
            contentView.addSubview(stackView)

            stackView.snp.makeConstraints { make in
                make.top.equalTo(self.replyLabel.snp.bottom).offset(BLTheme.Spacing.sectionGap)
                make.leading.equalToSuperview().offset(BLTheme.Spacing.screenHorizontal)
                make.trailing.equalToSuperview().offset(-BLTheme.Spacing.screenHorizontal)
            }
            return stackView
        }()

        buttonStackView = {
            let stackView = UIStackView()
            stackView.axis = .horizontal
            stackView.alignment = .leading
            stackView.spacing = 20
            stackView.distribution = .equalSpacing
            contentView.addSubview(stackView)
            stackView.snp.makeConstraints { make in
                make.top.equalTo(self.imageStackView.snp.bottom).offset(32)
                make.leading.equalToSuperview().offset(BLTheme.Spacing.screenHorizontal)
                make.trailing.lessThanOrEqualToSuperview().offset(-BLTheme.Spacing.screenHorizontal)
            }
            return stackView
        }()

        replyCollectionView = {
            let collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeReplyLayout())
            collectionView.backgroundColor = .clear
            collectionView.clipsToBounds = false
            collectionView.isScrollEnabled = false
            contentView.addSubview(collectionView)
            collectionView.dataSource = self
            collectionView.delegate = self
            collectionView.register(ReplyCell.self, forCellWithReuseIdentifier: ReplyCell.identifier)

            collectionView.snp.makeConstraints { make in
                make.leading.trailing.equalToSuperview()
                make.top.equalTo(self.buttonStackView.snp.bottom).offset(BLTheme.Spacing.sectionGap)
                self.replyCollectionHeightConstraint = make.height.equalTo(360).constraint
                make.bottom.equalToSuperview()
            }

            collectionView.publisher(for: \.contentSize)
                .sink { [weak self] newSize in
                    self?.replyCollectionHeightConstraint?.update(offset: max(newSize.height, 0))
                }
                .store(in: &subscriptions)

            return collectionView
        }()
    }
}

extension ReplyDetailViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return reply.replies?.count ?? 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ReplyCell.identifier, for: indexPath) as? ReplyCell else {
            fatalError("cell not found")
        }

        guard let reply = reply.replies?[indexPath.row] else {
            fatalError("reply not found")
        }

        cell.config(replay: reply)

        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let reply = reply.replies?[indexPath.item] else { return }
        let detail = ReplyDetailViewController(reply: reply)
        present(detail, animated: true)
    }
}

enum ReplyUrlBVParser {
    static func parser(url: String) async -> String? {
        if url.hasPrefix("BV"), url.count == 12 {
            return url
        }

        if url.hasPrefix("https://www.bilibili.com/video/") {
            guard let urlComponents = URLComponents(string: url)
            else { return nil }
            let path = urlComponents.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let bvid = path.split(separator: "/").filter({ !$0.isEmpty }).last {
                return await parser(url: String(bvid))
            }
            return nil
        }

        // need to get 302 for real url
        if url.hasPrefix("https://b23.tv/") {
            if let realUrl = await AF.request(url, method: .head).serializingData().response.response?.url {
                return await parser(url: realUrl.absoluteString)
            }
        }

        return nil
    }
}
