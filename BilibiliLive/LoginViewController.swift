//
//  LoginViewController.swift
//  BilibiliLive
//
//  Created by Etan Chen on 2021/3/28.
//

import Alamofire
import Foundation
import SnapKit
import SwiftyJSON
import UIKit

class LoginViewController: UIViewController {
    private let ciContext = CIContext()

    private let qrCardView: UIView = {
        let view = UIView()
        view.backgroundColor = BLTheme.Color.qrCardBackground
        view.cornerConfiguration = .corners(radius: .fixed(BLTheme.Radius.contentCard))
        view.clipsToBounds = true
        return view
    }()

    private let qrcodeImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()

    private let regenerateButton: BLButton = {
        let button = BLButton()
        button.style = .prominentGlass
        button.title = "重新生成二维码"
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 18, leading: 36, bottom: 18, trailing: 36)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    private let leftContainerView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let dividerView: UIView = {
        let view = UIView()
        view.backgroundColor = BLTheme.Color.divider
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.text = "账号登录"
        BLTheme.Typography.apply(BLTheme.Typography.pageTitle, to: label, color: BLTheme.Color.primaryText)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let guideLabel: UILabel = {
        let label = UILabel()
        label.text = "1. 请打开 BiliBili 官方手机客户端扫码登录\n\n2. 如果登录失败，请点击重新生成二维码"
        BLTheme.Typography.apply(BLTheme.Typography.body, to: label, color: BLTheme.Color.secondaryText)
        label.numberOfLines = 0
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private var login = QRLoginFlow()
    private var timer: Timer?

    static func create() -> LoginViewController {
        LoginViewController()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        initValidation()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        qrcodeImageView.image = nil
        stopValidationTimer()
        login.stop()
    }

    func generateQRCode(from string: String) -> UIImage? {
        guard
            let data = string.data(using: .ascii),
            let filter = CIFilter(name: "CIQRCodeGenerator")
        else {
            return nil
        }

        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else { return nil }
        let extent = outputImage.extent.integral
        guard !extent.isEmpty else { return nil }

        let targetSize: CGFloat = 540
        let scale = max(1, floor(targetSize / max(extent.width, extent.height)))
        let width = Int(extent.width * scale)
        let height = Int(extent.height * scale)

        guard
            let cgImage = ciContext.createCGImage(outputImage, from: extent),
            let bitmapContext = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        else {
            return nil
        }

        bitmapContext.interpolationQuality = .none
        bitmapContext.scaleBy(x: scale, y: scale)
        bitmapContext.draw(cgImage, in: extent)

        guard let scaledImage = bitmapContext.makeImage() else { return nil }
        return UIImage(cgImage: scaledImage)
    }

    private func initValidation() {
        guard let id = login.begin() else { return }
        stopValidationTimer()
        qrcodeImageView.image = nil
        ApiRequest.requestLoginQR { [weak self] code, url in
            guard let self, login.receive(code, for: id) else { return }
            qrcodeImageView.image = generateQRCode(from: url)
            timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
                self?.pollLogin(id)
            }
        }
    }

    private func stopValidationTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func pollLogin(_ id: Int) {
        guard let code = login.poll(for: id) else { return }
        ApiRequest.verifyLoginQR(code: code) { [weak self] state in
            guard let self else { return }
            switch state {
            case .expire:
                guard login.finishPoll(for: id, authenticated: false) else { return }
                initValidation()
            case .waiting, .fail:
                guard login.finishPoll(for: id, authenticated: false) else { return }
                if login.exhausted { stopValidationTimer() }
            case let .success(token, cookies):
                guard login.finishPoll(for: id, authenticated: true) else { return }
                stopValidationTimer()
                // 查询新账号资料需要本轮 Cookie。保存失败时 AccountManager 会恢复原账号。
                CookieHandler.shared.saveCookie(list: cookies, syncWithAccount: false)
                AccountManager.shared.registerAccount(token: token, cookies: cookies) { [weak self] saved in
                    guard let self else { return }
                    guard saved else {
                        login.stop()
                        let alert = UIAlertController(title: "无法保存账号", message: "钥匙串写入失败，请重新扫码。", preferredStyle: .alert)
                        alert.addAction(UIAlertAction(title: "重试", style: .default) { [weak self] _ in self?.initValidation() })
                        present(alert, animated: true)
                        return
                    }
                    WebRequest.requestIndex { [weak self] in
                        guard let self, view.window != nil else { return }
                        qrcodeImageView.image = nil
                        AppDelegate.shared.showTabBar()
                    }
                }
            }
        }
    }

    private func setupUI() {
        view.addSubview(leftContainerView)
        view.addSubview(dividerView)
        view.addSubview(titleLabel)
        view.addSubview(guideLabel)

        qrCardView.addSubview(qrcodeImageView)
        let qrStackView = UIStackView(arrangedSubviews: [qrCardView, regenerateButton])
        qrStackView.axis = .vertical
        qrStackView.alignment = .center
        qrStackView.spacing = 44
        qrStackView.translatesAutoresizingMaskIntoConstraints = false
        leftContainerView.addSubview(qrStackView)

        regenerateButton.onPrimaryAction = { [weak self] _ in
            self?.initValidation()
        }

        leftContainerView.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.top.equalTo(view.safeAreaLayoutGuide.snp.top)
            make.bottom.equalToSuperview()
            make.width.equalToSuperview().multipliedBy(0.5)
        }

        qrStackView.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }

        qrcodeImageView.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(24)
            make.width.height.equalTo(480)
        }

        dividerView.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.bottom.equalTo(view.safeAreaLayoutGuide)
            make.width.equalTo(2)
        }

        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(dividerView.snp.trailing).offset(BLTheme.Spacing.screenHorizontal)
            make.top.equalTo(view.safeAreaLayoutGuide.snp.top).offset(120)
        }

        guideLabel.snp.makeConstraints { make in
            make.leading.equalTo(dividerView.snp.trailing).offset(BLTheme.Spacing.screenHorizontal)
            make.top.equalTo(titleLabel.snp.bottom).offset(BLTheme.Spacing.sectionGap)
            make.trailing.lessThanOrEqualTo(view.safeAreaLayoutGuide.snp.trailing).offset(-BLTheme.Spacing.screenHorizontal)
        }
    }
}
