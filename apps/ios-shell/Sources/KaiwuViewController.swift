// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import AVFoundation
import SafariServices
import UIKit
import WebKit

/// 矢量绘制与开物 Web/品牌层完全同源的切面精钢 K 徽标，Retina 全分辨率零失真。
private final class KaiwuMarkView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        // 源坐标系 viewBox="60 60 392 392"
        let scale = min(rect.width, rect.height) / 392.0
        let dx = (rect.width - 392.0 * scale) / 2.0 - 60.0 * scale
        let dy = (rect.height - 392.0 * scale) / 2.0 - 60.0 * scale
        ctx.translateBy(x: dx, y: dy)
        ctx.scaleBy(x: scale, y: scale)

        // 外切裁剪 + 中央圆孔镂空（cx=214, cy=298, r=37，使用奇偶规则）
        let clipPath = CGMutablePath()
        clipPath.addRect(CGRect(x: 60, y: 60, width: 392, height: 392))
        clipPath.addEllipse(in: CGRect(x: 214 - 37, y: 298 - 37, width: 74, height: 74))
        ctx.addPath(clipPath)
        ctx.clip(using: .evenOdd)

        let cs = CGColorSpaceCreateDeviceRGB()

        func fillGradient(_ path: CGPath, colors: [UIColor], locations: [CGFloat], start: CGPoint, end: CGPoint) {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let cgColors = colors.map(\.cgColor) as CFArray
            if let grad = CGGradient(colorsSpace: cs, colors: cgColors, locations: locations) {
                ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
        }

        // 1. 竖干 stem: M90 92 H183 V420 H90 Z
        let stem = UIBezierPath(rect: CGRect(x: 90, y: 92, width: 93, height: 328)).cgPath
        fillGradient(
            stem,
            colors: [
                UIColor(red: 0.96, green: 0.98, blue: 0.99, alpha: 1),
                UIColor(red: 0.80, green: 0.84, blue: 0.88, alpha: 1),
                UIColor(red: 0.55, green: 0.60, blue: 0.66, alpha: 1),
            ],
            locations: [0, 0.55, 1],
            start: CGPoint(x: 90, y: 92),
            end: CGPoint(x: 183, y: 420)
        )

        // 2. 竖干内弧影 arc: M90 310 A110 110 0 0 1 183 201 V420 H90 Z
        let arc = CGMutablePath()
        arc.move(to: CGPoint(x: 90, y: 310))
        arc.addQuadCurve(to: CGPoint(x: 183, y: 201), control: CGPoint(x: 98, y: 212))
        arc.addLine(to: CGPoint(x: 183, y: 420))
        arc.addLine(to: CGPoint(x: 90, y: 420))
        arc.closeSubpath()
        fillGradient(
            arc,
            colors: [
                UIColor(red: 0.29, green: 0.40, blue: 0.49, alpha: 1),
                UIColor(red: 0.50, green: 0.59, blue: 0.67, alpha: 1),
                UIColor(red: 0.71, green: 0.76, blue: 0.82, alpha: 1),
            ],
            locations: [0, 0.55, 1],
            start: CGPoint(x: 183, y: 200),
            end: CGPoint(x: 90, y: 420)
        )

        // 3. 上臂 arm: M311 92 H413 L262 243 L211 192 Z
        let arm = CGMutablePath()
        arm.move(to: CGPoint(x: 311, y: 92))
        arm.addLine(to: CGPoint(x: 413, y: 92))
        arm.addLine(to: CGPoint(x: 262, y: 243))
        arm.addLine(to: CGPoint(x: 211, y: 192))
        arm.closeSubpath()
        fillGradient(
            arm,
            colors: [
                UIColor.white,
                UIColor(red: 0.78, green: 0.82, blue: 0.86, alpha: 1),
            ],
            locations: [0, 1],
            start: CGPoint(x: 413, y: 92),
            end: CGPoint(x: 211, y: 243)
        )

        // 4. 下腿 leg: M211 192 L262 243 L424 420 H304 L183 300 V220 Z
        let leg = CGMutablePath()
        leg.move(to: CGPoint(x: 211, y: 192))
        leg.addLine(to: CGPoint(x: 262, y: 243))
        leg.addLine(to: CGPoint(x: 424, y: 420))
        leg.addLine(to: CGPoint(x: 304, y: 420))
        leg.addLine(to: CGPoint(x: 183, y: 300))
        leg.addLine(to: CGPoint(x: 183, y: 220))
        leg.closeSubpath()
        fillGradient(
            leg,
            colors: [
                UIColor(red: 0.88, green: 0.91, blue: 0.93, alpha: 1),
                UIColor(red: 0.68, green: 0.73, blue: 0.78, alpha: 1),
            ],
            locations: [0, 1],
            start: CGPoint(x: 205, y: 198),
            end: CGPoint(x: 424, y: 420)
        )

        ctx.restoreGState()
    }
}

/// 原生曜石黑高定质感「工作台设置与合规中心」（覆盖连接管理、5.1.1(v) 注销清数、1.2 AI 内容安全举报、法律合规与关于信息）。
private final class KaiwuSettingsViewController: UITableViewController {
    private static let darkCanvas = UIColor(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0, alpha: 1.0)
    private static let cardSurface = UIColor(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0, alpha: 1.0)
    private static let emberAccent = UIColor(red: 1.0, green: 90.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)
    private static let primaryInk = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
    private static let secondaryInk = UIColor(white: 0.96, alpha: 0.56)

    private static let privacyURL = URL(string: "https://kaiwu.wujilabs.cn/docs/legal/privacy")!
    private static let termsURL = URL(string: "https://kaiwu.wujilabs.cn/docs/legal/terms")!
    private static let supportURL = URL(string: "https://kaiwu.wujilabs.cn/support")!
    private static let reportURL = URL(string: "https://kaiwu.wujilabs.cn/support#report")!
    private static let supportEmail = "wuji@wujilabs.cn"

    private let appVersion: String
    private let currentEndpoint: String

    var onScanQR: (() -> Void)?
    var onPasteKey: (() -> Void)?
    var onReloadPage: (() -> Void)?
    var onClearDataAndLogout: ((@escaping () -> Void) -> Void)?

    private enum Section: Int, CaseIterable {
        case connection
        case accountData
        case safetyLegal
        case about
    }

    init(appVersion: String, currentEndpoint: String) {
        self.appVersion = appVersion
        self.currentEndpoint = currentEndpoint
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        title = "关于与合规设置"

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "完成",
            style: .done,
            target: self,
            action: #selector(closeTapped)
        )
        navigationItem.rightBarButtonItem?.tintColor = Self.emberAccent

        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Self.darkCanvas
        appearance.titleTextAttributes = [.foregroundColor: Self.primaryInk]
        appearance.shadowColor = UIColor(white: 1.0, alpha: 0.08)
        navigationController?.navigationBar.standardAppearance = appearance
        navigationController?.navigationBar.scrollEdgeAppearance = appearance
        navigationController?.navigationBar.tintColor = Self.emberAccent

        tableView.backgroundColor = Self.darkCanvas
        tableView.separatorColor = UIColor(white: 1.0, alpha: 0.08)
        tableView.tableHeaderView = buildBrandHeader()
        tableView.tableFooterView = buildComplianceFooter()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let header = tableView.tableHeaderView, header.frame.width != tableView.bounds.width {
            header.frame.size.width = tableView.bounds.width
            tableView.tableHeaderView = header
        }
        if let footer = tableView.tableFooterView, footer.frame.width != tableView.bounds.width {
            footer.frame.size.width = tableView.bounds.width
            tableView.tableFooterView = footer
        }
    }

    private func buildBrandHeader() -> UIView {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 148))
        header.backgroundColor = .clear

        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = Self.cardSurface
        badge.layer.cornerRadius = 18
        badge.layer.cornerCurve = .continuous
        badge.layer.borderWidth = 0.75
        badge.layer.borderColor = UIColor(white: 1.0, alpha: 0.14).cgColor

        if let icon = UIImage(named: "LaunchIcon") {
            let iv = UIImageView(image: icon)
            iv.contentMode = .scaleAspectFit
            iv.translatesAutoresizingMaskIntoConstraints = false
            badge.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.topAnchor.constraint(equalTo: badge.topAnchor),
                iv.bottomAnchor.constraint(equalTo: badge.bottomAnchor),
                iv.leadingAnchor.constraint(equalTo: badge.leadingAnchor),
                iv.trailingAnchor.constraint(equalTo: badge.trailingAnchor),
            ])
        } else {
            let mark = KaiwuMarkView()
            mark.translatesAutoresizingMaskIntoConstraints = false
            badge.addSubview(mark)
            NSLayoutConstraint.activate([
                mark.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
                mark.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
                mark.widthAnchor.constraint(equalToConstant: 36),
                mark.heightAnchor.constraint(equalToConstant: 36),
            ])
        }

        let nameLabel = UILabel()
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.text = "无极开物 · Wuji Kaiwu"
        nameLabel.textColor = Self.primaryInk
        nameLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        nameLabel.textAlignment = .center

        let subLabel = UILabel()
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        subLabel.text = "AI 原生专属工作台 · v\(appVersion)"
        subLabel.textColor = Self.secondaryInk
        subLabel.font = .systemFont(ofSize: 13, weight: .regular)
        subLabel.textAlignment = .center

        header.addSubview(badge)
        header.addSubview(nameLabel)
        header.addSubview(subLabel)

        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: header.topAnchor, constant: 20),
            badge.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            badge.widthAnchor.constraint(equalToConstant: 60),
            badge.heightAnchor.constraint(equalToConstant: 60),

            nameLabel.topAnchor.constraint(equalTo: badge.bottomAnchor, constant: 12),
            nameLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor),

            subLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            subLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor),
        ])

        return header
    }

    private func buildComplianceFooter() -> UIView {
        let footer = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 64))
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "乾元执中（南京）科技有限公司 · WUJI-Labs\n苏ICP备2026038842号-5A"
        label.textColor = UIColor(white: 0.96, alpha: 0.36)
        label.font = .systemFont(ofSize: 11.5)
        label.textAlignment = .center
        label.numberOfLines = 2
        footer.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: footer.centerXAnchor),
            label.topAnchor.constraint(equalTo: footer.topAnchor, constant: 8),
        ])
        return footer
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .connection: return "工作台连接"
        case .accountData: return "席位与数据安全"
        case .safetyLegal: return "AI 内容安全与法律合规"
        case .about: return "关于无极开物"
        case .none: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .accountData:
            return "「清除数据并注销本机席位」将吊销本机在服务端的席位路由凭证，彻底清空本机缓存与站点存储，并恢复默认首屏。"
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .connection: return 3
        case .accountData: return 1
        case .safetyLegal: return 4
        case .about: return 4
        case .none: return 0
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SettingsCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "SettingsCell")
        cell.backgroundColor = Self.cardSurface
        let selectedBg = UIView()
        selectedBg.backgroundColor = UIColor(white: 1.0, alpha: 0.06)
        cell.selectedBackgroundView = selectedBg

        var cfg = cell.defaultContentConfiguration()
        cfg.textProperties.color = Self.primaryInk
        cfg.textProperties.font = .systemFont(ofSize: 15, weight: .medium)
        cfg.secondaryTextProperties.color = Self.secondaryInk
        cfg.secondaryTextProperties.font = .systemFont(ofSize: 12.5)
        cfg.imageProperties.tintColor = Self.emberAccent

        cell.accessoryType = .disclosureIndicator
        cell.selectionStyle = .default

        switch Section(rawValue: indexPath.section) {
        case .connection:
            switch indexPath.row {
            case 0:
                cfg.text = "扫码连接工作台"
                cfg.secondaryText = "扫描电脑端开物生成的专属通行二维码"
                cfg.image = UIImage(systemName: "qrcode.viewfinder")
            case 1:
                cfg.text = "粘贴通行钥匙 / 切换入口"
                cfg.secondaryText = "当前入口：\(currentEndpoint)"
                cfg.image = UIImage(systemName: "key.fill")
            default:
                cfg.text = "刷新当前工作台"
                cfg.secondaryText = "重新加载当前会话页面"
                cfg.image = UIImage(systemName: "arrow.clockwise")
            }

        case .accountData:
            cfg.text = "清除数据并注销本机席位"
            cfg.secondaryText = "吊销路由 Cookie、清空本地站点数据并重置入口"
            cfg.textProperties.color = .systemRed
            cfg.image = UIImage(systemName: "trash.fill")
            cfg.imageProperties.tintColor = .systemRed

        case .safetyLegal:
            switch indexPath.row {
            case 0:
                cfg.text = "AI 内容安全反馈与举报"
                cfg.secondaryText = "反馈不当生成内容或联系安全团队（24 小时内响应）"
                cfg.image = UIImage(systemName: "exclamationmark.shield.fill")
            case 1:
                cfg.text = "隐私政策"
                cfg.secondaryText = "kaiwu.wujilabs.cn/docs/legal/privacy"
                cfg.image = UIImage(systemName: "hand.raised.fill")
            case 2:
                cfg.text = "使用条款"
                cfg.secondaryText = "kaiwu.wujilabs.cn/docs/legal/terms"
                cfg.image = UIImage(systemName: "doc.text.fill")
            default:
                cfg.text = "技术支持与合规中心"
                cfg.secondaryText = "kaiwu.wujilabs.cn/support"
                cfg.image = UIImage(systemName: "questionmark.circle.fill")
            }

        case .about:
            cell.accessoryType = .none
            cell.selectionStyle = .none
            cfg.imageProperties.tintColor = Self.secondaryInk
            let buildNumber = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
            let versionDisplay = buildNumber.isEmpty ? "v\(appVersion)" : "v\(appVersion) (\(buildNumber))"
            switch indexPath.row {
            case 0:
                cfg.text = "应用版本"
                cfg.secondaryText = versionDisplay
                cfg.image = UIImage(systemName: "info.circle")
            case 1:
                cfg.text = "开发者主体"
                cfg.secondaryText = "乾元执中（南京）科技有限公司"
                cfg.image = UIImage(systemName: "building.2")
            case 2:
                cfg.text = "工信部 APP 备案号"
                cfg.secondaryText = "苏ICP备2026038842号-5A"
                cfg.image = UIImage(systemName: "checkmark.seal")
            default:
                cfg.text = "官方客服邮箱"
                cfg.secondaryText = Self.supportEmail
                cfg.image = UIImage(systemName: "envelope")
                cell.accessoryType = .disclosureIndicator
                cell.selectionStyle = .default
            }

        case .none:
            break
        }

        cell.contentConfiguration = cfg
        return cell
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        switch Section(rawValue: indexPath.section) {
        case .connection:
            switch indexPath.row {
            case 0:
                dismiss(animated: true) { [weak self] in self?.onScanQR?() }
            case 1:
                dismiss(animated: true) { [weak self] in self?.onPasteKey?() }
            default:
                dismiss(animated: true) { [weak self] in self?.onReloadPage?() }
            }

        case .accountData:
            confirmClearDataAndLogout()

        case .safetyLegal:
            switch indexPath.row {
            case 0:
                presentContentSafetyReportDialog()
            case 1:
                openInSafari(Self.privacyURL)
            case 2:
                openInSafari(Self.termsURL)
            default:
                openInSafari(Self.supportURL)
            }

        case .about:
            if indexPath.row == 3 {
                openSupportMailOrWeb(subject: "无极开物 v\(appVersion) 技术支持咨询", body: "")
            }

        case .none:
            break
        }
    }

    private func confirmClearDataAndLogout() {
        let alert = UIAlertController(
            title: "确认清除数据并注销本机席位？",
            message: "此操作将立即吊销本机在服务器上的席位路由凭证，彻底清空本机所有本地缓存、Cookies 与站点存储数据，并重置工作台入口至默认首屏。该操作不可撤销，之后需重新扫码或粘贴通行钥匙方可登录。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "确认清除并注销", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.onClearDataAndLogout? { [weak self] in
                self?.dismiss(animated: true)
            }
        })
        safePresentModal(alert)
    }

    private func presentContentSafetyReportDialog() {
        let alert = UIAlertController(
            title: "AI 内容安全反馈与举报",
            message: "如发现不当、违规或令人不适的 AI 生成内容，请填写简要说明。我们将在 24 小时内核实并处置。",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "请简述问题或粘贴相关摘要（选填）"
            tf.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "通过邮件发送举报", style: .default) { [weak self, weak alert] _ in
            let detail = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let body = detail.isEmpty
                ? "请在下方补充您遇到的问题、时间及对话截图说明：\n\n客户端版本：iOS v\(self?.appVersion ?? "0.4.0")\n"
                : "反馈内容：\n\(detail)\n\n客户端版本：iOS v\(self?.appVersion ?? "0.4.0")\n"
            self?.openSupportMailOrWeb(subject: "【AI 内容安全举报】无极开物 iOS v\(self?.appVersion ?? "0.4.0")", body: body)
        })
        alert.addAction(UIAlertAction(title: "前往在线举报中心", style: .default) { [weak self] _ in
            self?.openInSafari(Self.reportURL)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        safePresentModal(alert)
    }

    private func openSupportMailOrWeb(subject: String, body: String) {
        var comps = URLComponents()
        comps.scheme = "mailto"
        comps.path = Self.supportEmail
        comps.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        if let mailURL = comps.url {
            UIApplication.shared.open(mailURL, options: [:]) { [weak self] opened in
                if !opened {
                    DispatchQueue.main.async {
                        self?.openInSafari(Self.reportURL)
                    }
                }
            }
        } else {
            openInSafari(Self.reportURL)
        }
    }

    private func openInSafari(_ url: URL) {
        let safari = SFSafariViewController(url: url)
        safari.preferredBarTintColor = Self.darkCanvas
        safari.preferredControlTintColor = Self.emberAccent
        safari.dismissButtonStyle = .close
        safari.modalPresentationStyle = .pageSheet
        safePresentModal(safari)
    }

    private func safePresentModal(_ controller: UIViewController) {
        guard isViewLoaded, view.window != nil, presentedViewController == nil, !isBeingDismissed else { return }
        if let pop = controller.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        present(controller, animated: true)
    }
}

final class KaiwuViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler, UIScrollViewDelegate, NativeBridgeV2Host {
    private static let appVersion = "0.4.0"
    private static let defaultBaseURL = "https://kaiwu.wujilabs.cn/"
    private static let baseURLKey = "kaiwu_saved_base_url"
    private static let bridgeHandlerName = NativeBridgeV2.v1HandlerName
    private static let crashWindowSeconds: TimeInterval = 30.0
    private static let maxAutoReloadsInWindow = 3

    private static let darkCanvas = UIColor(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0, alpha: 1.0)
    private static let lightCanvas = UIColor(red: 246.0 / 255.0, green: 246.0 / 255.0, blue: 243.0 / 255.0, alpha: 1.0)
    private static let emberAccent = UIColor(red: 1.0, green: 90.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)

    private let initialURL: URL?
    private lazy var bridgeV2: NativeBridgeV2 = NativeBridgeV2(host: self)
    private var webView: WKWebView!
    private var progressView: UIProgressView!
    private var unauthSettingsButton: UIButton!
    private var splashView: UIView!
    private var errorView: UIView!
    private var errorDetailLabel: UILabel!
    private var crashRecoveryView: UIView!
    private var crashDetailLabel: UILabel!
    private var progressObservation: NSKeyValueObservation?
    private var splashDismissed = false
    private var currentStatusBarStyle: UIStatusBarStyle = .lightContent
    private var lastMainFrameHTTPStatus: Int = 0
    private var lastCommittedURL: URL?
    private var lastAttemptedURL: URL?
    private var webProcessCrashTimestamps: [TimeInterval] = []
    private var backgroundEnteredUptime: TimeInterval?
    private var pendingDownloadDestinations: [ObjectIdentifier: URL] = [:]

    override var preferredStatusBarStyle: UIStatusBarStyle { currentStatusBarStyle }
    override var canBecomeFirstResponder: Bool { true }

    init(initialURL: URL?) {
        self.initialURL = initialURL
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.darkCanvas
        setupWebView()
        setupOverlays()
        bindNativeEventSources()
        loadInitialTarget()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        progressObservation?.invalidate()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: Self.bridgeHandlerName)
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: NativeBridgeV2.v2HandlerName)
    }

    /// 摇一摇保底唤出原生连接与合规菜单（确保任意页面状态下都保留一道防失联与合规直达保险）。
    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            showQuickMenu()
        }
    }

    // MARK: - Safe Modal Presentation (Guideline 2.1 Deadlock & iPad Popover Guard)

    /// 统一弹窗安全闸：若当前已有模态视图或不在窗口层级，立即触发 fallback 回调，杜绝 WebKit JS 线程永久挂死；同时为 iPad 兜底 popover 锚点。
    @discardableResult
    private func safePresent(
        _ controller: UIViewController,
        animated: Bool = true,
        sourceView: UIView? = nil,
        onDismissedFallback: (() -> Void)? = nil
    ) -> Bool {
        guard isViewLoaded,
              view.window != nil,
              presentedViewController == nil,
              !isBeingDismissed,
              !isBeingPresented else {
            onDismissedFallback?()
            return false
        }
        if let pop = controller.popoverPresentationController {
            let anchor: UIView = sourceView ?? view
            pop.sourceView = anchor
            pop.sourceRect = CGRect(x: anchor.bounds.midX, y: anchor.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = sourceView == nil ? [] : [.up, .down]
        }
        present(controller, animated: animated)
        return true
    }

    // MARK: - Setup

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = "KaiwuIOS/\(Self.appVersion)"
        config.setURLSchemeHandler(KaiwuOfflineCache.shared, forURLScheme: KaiwuOfflineCache.scheme)

        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = prefs

        // 文档启动前注入统一桥接 v2（100% 保留 v1 同步方法 + v2 异步 invoke + 原生事件总线）。
        let userScript = NativeBridgeV2.makeBootstrapScript(version: Self.appVersion)
        config.userContentController.addUserScript(userScript)
        config.userContentController.add(KaiwuWeakScriptMessageHandler(self), name: Self.bridgeHandlerName)
        config.userContentController.add(KaiwuWeakScriptMessageHandler(bridgeV2), name: NativeBridgeV2.v2HandlerName)

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.navigationDelegate = self
        wv.uiDelegate = self
        // 开物为单页应用，关闭系统边缘后退手势，避免抢占左边缘右滑拉出会话列表抽屉。
        wv.allowsBackForwardNavigationGestures = false
        wv.isOpaque = false
        wv.backgroundColor = Self.darkCanvas
        wv.scrollView.backgroundColor = Self.darkCanvas
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        // 开物为全屏内部自滚动 SPA：禁止外层回弹并在文档无纵向溢出时锁死外层偏移，阻止 iOS 弹软键盘把整页向上顶飞。
        wv.scrollView.delegate = self
        wv.scrollView.bounces = false
        view.addSubview(wv)
        webView = wv
        bridgeV2.attach(webView: wv)

        // Web 页面内部已处理 env(safe-area-inset-top/bottom)，铺满整屏实现真正沉浸式全面屏视觉。
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: view.topAnchor),
            wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        progressObservation = wv.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
            guard let self, let val = change.newValue else { return }
            DispatchQueue.main.async {
                self.progressView.isHidden = val >= 1.0
                self.progressView.setProgress(Float(val), animated: true)
            }
        }
    }

    private func setupOverlays() {
        // 顶部细微加载进度条（余烬橙）
        let pv = UIProgressView(progressViewStyle: .bar)
        pv.translatesAutoresizingMaskIntoConstraints = false
        pv.progressTintColor = Self.emberAccent
        pv.trackTintColor = .clear
        pv.isHidden = true
        view.addSubview(pv)
        progressView = pv

        // 未登录 / 401 拦截态右上角极克制半透明设置胶囊（审核员 1 秒直达合规设置，登录后自动隐藏不遮挡工作台）
        let settingsBtn = buildUnauthSettingsButton()
        settingsBtn.isHidden = true
        settingsBtn.alpha = 0
        view.addSubview(settingsBtn)
        unauthSettingsButton = settingsBtn

        // 高定曜石精钢 K 启动遮罩
        let splash = buildSplashOverlay()
        splash.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(splash)
        splashView = splash

        // 断网 / 入口切换遮罩
        let err = buildErrorOverlay()
        err.translatesAutoresizingMaskIntoConstraints = false
        err.isHidden = true
        view.addSubview(err)
        errorView = err

        // WebView 渲染进程连续崩溃超限后的原生恢复遮罩
        let crash = buildCrashRecoveryOverlay()
        crash.translatesAutoresizingMaskIntoConstraints = false
        crash.isHidden = true
        view.addSubview(crash)
        crashRecoveryView = crash

        NSLayoutConstraint.activate([
            pv.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pv.heightAnchor.constraint(equalToConstant: 2),

            settingsBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            settingsBtn.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            settingsBtn.heightAnchor.constraint(equalToConstant: 34),

            splash.topAnchor.constraint(equalTo: view.topAnchor),
            splash.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splash.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splash.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            err.topAnchor.constraint(equalTo: view.topAnchor),
            err.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            err.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            err.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            crash.topAnchor.constraint(equalTo: view.topAnchor),
            crash.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            crash.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            crash.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func buildUnauthSettingsButton() -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(
            systemName: "gearshape.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        )
        config.title = "设置"
        config.imagePadding = 5
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        config.baseForegroundColor = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 0.92)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 13, weight: .medium)
            return out
        }

        let btn = UIButton(configuration: config, primaryAction: nil)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.backgroundColor = UIColor(red: 14.0 / 255.0, green: 15.0 / 255.0, blue: 20.0 / 255.0, alpha: 0.78)
        btn.layer.cornerRadius = 17
        btn.layer.cornerCurve = .continuous
        btn.layer.borderWidth = 0.75
        btn.layer.borderColor = UIColor(white: 1.0, alpha: 0.16).cgColor
        btn.accessibilityLabel = "关于与合规设置"
        btn.addTarget(self, action: #selector(openSettingsCenter), for: .touchUpInside)
        return btn
    }

    private func setUnauthSettingsButtonVisible(_ visible: Bool) {
        if visible {
            if unauthSettingsButton.isHidden {
                unauthSettingsButton.alpha = 0
                unauthSettingsButton.isHidden = false
            }
            UIView.animate(withDuration: 0.2) {
                self.unauthSettingsButton.alpha = 1.0
            }
        } else {
            guard !unauthSettingsButton.isHidden else { return }
            UIView.animate(withDuration: 0.2, animations: {
                self.unauthSettingsButton.alpha = 0
            }, completion: { _ in
                if self.unauthSettingsButton.alpha == 0 {
                    self.unauthSettingsButton.isHidden = true
                }
            })
        }
    }

    private func buildBrandBadge(size: CGFloat = 72) -> UIView {
        let holder = UIView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.backgroundColor = UIColor(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0, alpha: 1.0)
        holder.layer.cornerRadius = size * 0.28
        holder.layer.cornerCurve = .continuous
        holder.layer.shadowColor = Self.emberAccent.cgColor
        holder.layer.shadowOpacity = 0.18
        holder.layer.shadowRadius = 22
        holder.layer.shadowOffset = CGSize(width: 0, height: 8)

        if let icon = UIImage(named: "LaunchIcon") {
            let iv = UIImageView(image: icon)
            iv.contentMode = .scaleAspectFit
            iv.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(iv)
            NSLayoutConstraint.activate([
                holder.widthAnchor.constraint(equalToConstant: size),
                holder.heightAnchor.constraint(equalToConstant: size),
                iv.topAnchor.constraint(equalTo: holder.topAnchor),
                iv.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
                iv.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
                iv.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            ])
        } else {
            holder.layer.borderWidth = 0.75
            holder.layer.borderColor = UIColor(white: 1.0, alpha: 0.14).cgColor
            let mark = KaiwuMarkView()
            mark.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(mark)
            NSLayoutConstraint.activate([
                holder.widthAnchor.constraint(equalToConstant: size),
                holder.heightAnchor.constraint(equalToConstant: size),
                mark.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
                mark.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
                mark.widthAnchor.constraint(equalToConstant: size * 0.56),
                mark.heightAnchor.constraint(equalToConstant: size * 0.56),
            ])
        }
        return holder
    }

    private func buildSplashOverlay() -> UIView {
        let container = UIView()
        container.backgroundColor = Self.darkCanvas

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        let badge = buildBrandBadge(size: 76)

        let title = UILabel()
        title.text = "无极开物"
        title.textColor = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
        title.font = .systemFont(ofSize: 26, weight: .semibold)

        let sub = UILabel()
        sub.text = "AI 原生专属工作台"
        sub.textColor = UIColor(white: 0.96, alpha: 0.48)
        sub.font = .systemFont(ofSize: 13, weight: .regular)

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = Self.emberAccent
        spinner.startAnimating()

        stack.addArrangedSubview(badge)
        stack.setCustomSpacing(20, after: badge)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)
        stack.setCustomSpacing(28, after: sub)
        stack.addArrangedSubview(spinner)
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -16),
        ])
        return container
    }

    private func buildErrorOverlay() -> UIView {
        let container = UIView()
        container.backgroundColor = Self.darkCanvas

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let badge = buildBrandBadge(size: 62)

        let title = UILabel()
        title.text = "暂未连接到工作台"
        title.textColor = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
        title.font = .systemFont(ofSize: 21, weight: .semibold)

        let detail = UILabel()
        detail.textColor = UIColor(white: 0.96, alpha: 0.56)
        detail.font = .systemFont(ofSize: 13)
        detail.textAlignment = .center
        detail.numberOfLines = 4
        errorDetailLabel = detail

        let retryBtn = makeActionButton(
            title: "重新连接",
            bg: UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0),
            fg: UIColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1.0),
            bordered: false
        )
        retryBtn.addTarget(self, action: #selector(retryConnection), for: .touchUpInside)

        let scanBtn = makeActionButton(
            title: "扫一扫接入",
            bg: UIColor(white: 1.0, alpha: 0.07),
            fg: UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0),
            bordered: true
        )
        scanBtn.addTarget(self, action: #selector(openQRScanner), for: .touchUpInside)

        let pasteBtn = makeActionButton(
            title: "粘贴通行钥匙 / 切换入口",
            bg: UIColor(white: 1.0, alpha: 0.04),
            fg: UIColor(white: 0.96, alpha: 0.82),
            bordered: true
        )
        pasteBtn.addTarget(self, action: #selector(showNodeDialog), for: .touchUpInside)

        let settingsBtn = makeActionButton(
            title: "关于与合规设置",
            bg: UIColor(white: 1.0, alpha: 0.03),
            fg: UIColor(white: 0.96, alpha: 0.72),
            bordered: true
        )
        settingsBtn.addTarget(self, action: #selector(openSettingsCenter), for: .touchUpInside)

        stack.addArrangedSubview(badge)
        stack.setCustomSpacing(18, after: badge)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(detail)
        stack.setCustomSpacing(24, after: detail)
        stack.addArrangedSubview(retryBtn)
        stack.addArrangedSubview(scanBtn)
        stack.addArrangedSubview(pasteBtn)
        stack.addArrangedSubview(settingsBtn)
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -28),
            retryBtn.widthAnchor.constraint(equalToConstant: 248),
            scanBtn.widthAnchor.constraint(equalToConstant: 248),
            pasteBtn.widthAnchor.constraint(equalToConstant: 248),
            settingsBtn.widthAnchor.constraint(equalToConstant: 248),
        ])
        return container
    }

    private func buildCrashRecoveryOverlay() -> UIView {
        let container = UIView()
        container.backgroundColor = Self.darkCanvas

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let badge = buildBrandBadge(size: 62)

        let title = UILabel()
        title.text = "工作台渲染进程已暂停"
        title.textColor = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
        title.font = .systemFont(ofSize: 21, weight: .semibold)

        let detail = UILabel()
        detail.text = "系统内存紧张或页面进程连续异常退出，已暂停自动重载以保护设备稳定性。"
        detail.textColor = UIColor(white: 0.96, alpha: 0.56)
        detail.font = .systemFont(ofSize: 13)
        detail.textAlignment = .center
        detail.numberOfLines = 4
        crashDetailLabel = detail

        let reloadBtn = makeActionButton(
            title: "重新加载",
            bg: UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0),
            fg: UIColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1.0),
            bordered: false
        )
        reloadBtn.addTarget(self, action: #selector(manualRecoverWebProcess), for: .touchUpInside)

        let switchBtn = makeActionButton(
            title: "切换入口 / 恢复主站",
            bg: UIColor(white: 1.0, alpha: 0.07),
            fg: UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0),
            bordered: true
        )
        switchBtn.addTarget(self, action: #selector(showNodeDialog), for: .touchUpInside)

        stack.addArrangedSubview(badge)
        stack.setCustomSpacing(18, after: badge)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(detail)
        stack.setCustomSpacing(24, after: detail)
        stack.addArrangedSubview(reloadBtn)
        stack.addArrangedSubview(switchBtn)
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -28),
            reloadBtn.widthAnchor.constraint(equalToConstant: 248),
            switchBtn.widthAnchor.constraint(equalToConstant: 248),
        ])
        return container
    }

    // MARK: - Native Event Sources & Lifecycle

    private func bindNativeEventSources() {
        KaiwuPushManager.shared.onEvent = { [weak self] type, payload in
            self?.bridgeV2.emitEvent(type: type, payload: payload)
        }
        KaiwuAudioSessionManager.shared.onEvent = { [weak self] type, payload in
            self?.bridgeV2.emitEvent(type: type, payload: payload)
        }

        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleAppDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleAppWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleIntentActionNotification(_:)),
            name: KaiwuIntentBridge.actionNotification,
            object: nil
        )
    }

    @objc private func handleAppDidEnterBackground() {
        backgroundEnteredUptime = ProcessInfo.processInfo.systemUptime
    }

    @objc private func handleAppWillEnterForeground() {
        let now = ProcessInfo.processInfo.systemUptime
        let durationMs: Int
        if let entered = backgroundEnteredUptime {
            durationMs = max(0, Int((now - entered) * 1000.0))
        } else {
            durationMs = 0
        }
        backgroundEnteredUptime = nil

        bridgeV2.emitEvent(
            type: "lifecycle.resume",
            payload: ["backgroundDurationMs": durationMs]
        )
        notifyPendingSharedInboxIfNeeded(source: "foreground")
    }

    @objc private func handleIntentActionNotification(_ notification: Notification) {
        if let pending = KaiwuIntentBridge.shared.consumePending() {
            dispatchIntentPayload(pending)
        } else if let info = notification.userInfo as? [String: Any] {
            dispatchIntentPayload(info)
        }
    }

    func handleSceneDidBecomeActive() {
        if let pending = KaiwuIntentBridge.shared.consumePending() {
            dispatchIntentPayload(pending)
        }
        notifyPendingSharedInboxIfNeeded(source: "sceneActive")
    }

    private func dispatchIntentPayload(_ payload: [String: Any]) {
        hideError()
        hideCrashRecovery()
        bridgeV2.emitEvent(type: "intent.action", payload: payload)
    }

    private func notifyPendingSharedInboxIfNeeded(source: String) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let count = KaiwuSharedInboxStore.shared.pendingCount()
            guard count > 0 else { return }
            DispatchQueue.main.async {
                self?.bridgeV2.emitEvent(
                    type: "share.incoming",
                    payload: [
                        "pendingCount": count,
                        "source": source,
                    ]
                )
            }
        }
    }

    // MARK: - NativeBridgeV2Host

    @discardableResult
    func nativeBridgePresent(_ controller: UIViewController, animated: Bool, onRejected: (() -> Void)?) -> Bool {
        safePresent(controller, animated: animated, onDismissedFallback: onRejected)
    }

    func nativeBridgeRequestQRScan(completion: @escaping (Result<String, Error>) -> Void) {
        let scanner = QRScannerViewController()
        scanner.modalPresentationStyle = .fullScreen
        scanner.showPasteFallbackButton = false
        var settled = false
        scanner.onScanned = { payload in
            guard !settled else { return }
            settled = true
            completion(.success(payload))
        }
        scanner.onCancelled = {
            guard !settled else { return }
            settled = true
            let err = NSError(
                domain: "com.wujilabs.kaiwu.scanner",
                code: 499,
                userInfo: [NSLocalizedDescriptionKey: "用户取消扫码"]
            )
            completion(.failure(err))
        }
        let presented = safePresent(scanner) {
            guard !settled else { return }
            settled = true
            let err = NSError(
                domain: "com.wujilabs.kaiwu.scanner",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: "当前已有模态界面正在展示，无法打开扫码器"]
            )
            completion(.failure(err))
        }
        if !presented && !settled {
            settled = true
            let err = NSError(
                domain: "com.wujilabs.kaiwu.scanner",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: "当前无法展示扫码器"]
            )
            completion(.failure(err))
        }
    }

    private func makeActionButton(title: String, bg: UIColor, fg: UIColor, bordered: Bool) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(fg, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        btn.backgroundColor = bg
        btn.layer.cornerRadius = 14
        btn.layer.cornerCurve = .continuous
        if bordered {
            btn.layer.borderWidth = 0.75
            btn.layer.borderColor = UIColor(white: 1.0, alpha: 0.14).cgColor
        }
        btn.heightAnchor.constraint(equalToConstant: 48).isActive = true
        return btn
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.bridgeHandlerName,
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch action {
            case "openScanner":
                self.openQRScanner()
            case "openConnectionSheet":
                self.showQuickMenu()
            case "openSettings":
                self.openSettingsCenter()
            case "setTheme":
                let mode = (body["payload"] as? String) ?? "dark"
                self.applyNativeTheme(isDark: mode != "light")
            case "authState":
                let state = (body["payload"] as? String) ?? ""
                if self.lastMainFrameHTTPStatus == 401 || self.lastMainFrameHTTPStatus == 403 {
                    self.setUnauthSettingsButtonVisible(true)
                } else {
                    self.setUnauthSettingsButtonVisible(state == "unauthenticated")
                }
            default:
                break
            }
        }
    }

    private func applyNativeTheme(isDark: Bool) {
        let nextStyle: UIStatusBarStyle = isDark ? .lightContent : .darkContent
        let nextBg = isDark ? Self.darkCanvas : Self.lightCanvas
        view.backgroundColor = nextBg
        webView.backgroundColor = nextBg
        webView.scrollView.backgroundColor = nextBg
        if currentStatusBarStyle != nextStyle {
            currentStatusBarStyle = nextStyle
            setNeedsStatusBarAppearanceUpdate()
        }
    }

    // MARK: - URL & Keylink Handling

    private func savedBaseURL() -> String {
        let v = UserDefaults.standard.string(forKey: Self.baseURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (v?.isEmpty == false) ? v! : Self.defaultBaseURL
    }

    private func currentOriginURL() -> URL {
        if let active = webView?.url,
           let scheme = active.scheme?.lowercased(), (scheme == "http" || scheme == "https"),
           let host = active.host, !host.isEmpty {
            var comps = URLComponents()
            comps.scheme = scheme
            comps.host = host
            comps.port = active.port
            comps.path = "/"
            if let origin = comps.url {
                return origin
            }
        }
        return URL(string: savedBaseURL()) ?? URL(string: Self.defaultBaseURL)!
    }

    private func persistOriginIfAllowed(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased(), isAllowedInternalHost(host) else { return }
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = host
        comps.port = url.port
        comps.path = "/"
        if let origin = comps.url?.absoluteString {
            UserDefaults.standard.set(origin, forKey: Self.baseURLKey)
        }
    }

    private func isAllowedInternalHost(_ host: String) -> Bool {
        if host == "kaiwu.wujilabs.cn" || host.hasSuffix(".kaiwu.wujilabs.cn")
            || host == "kaiwu.chengqiyun.com" || host == "dsh.wujilabs.cn"
            || host == "localhost" || host == "127.0.0.1" {
            return true
        }
        if host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasPrefix("100.") {
            return true
        }
        return false
    }

    private func loadInitialTarget() {
        if let incoming = initialURL {
            if handleSpecialKaiwuDeepLink(incoming, ensurePageLoaded: true) {
                return
            }
            if let resolved = resolveIncomingURL(incoming) {
                persistOriginIfAllowed(resolved)
                load(url: resolved)
                return
            }
        }
        if let url = URL(string: savedBaseURL()) {
            load(url: url)
        }
    }

    func handleIncomingURL(_ url: URL) {
        if handleSpecialKaiwuDeepLink(url, ensurePageLoaded: true) {
            return
        }
        guard let resolved = resolveIncomingURL(url) else { return }
        persistOriginIfAllowed(resolved)
        hideError()
        hideCrashRecovery()
        load(url: resolved)
    }

    /// 处理系统扩展与快捷指令唤起的专用 `kaiwu://` 深链（保留当前会话上下文并向 Web 派发事件）。
    @discardableResult
    private func handleSpecialKaiwuDeepLink(_ url: URL, ensurePageLoaded: Bool) -> Bool {
        guard url.scheme?.lowercased() == KaiwuDeepLink.scheme else { return false }
        let actionHost = (url.host ?? "").lowercased()
        let ensureLoadedIfNeeded: () -> Void = { [weak self] in
            guard let self, ensurePageLoaded else { return }
            let hasActiveWebPage = self.webView.url != nil && self.webView.url?.scheme?.lowercased() != KaiwuOfflineCache.scheme
            if !hasActiveWebPage, let base = URL(string: self.savedBaseURL()) {
                self.load(url: base)
            }
        }

        switch actionHost {
        case "share-inbox":
            ensureLoadedIfNeeded()
            hideError()
            hideCrashRecovery()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let count = KaiwuSharedInboxStore.shared.pendingCount()
                DispatchQueue.main.async {
                    self?.bridgeV2.emitEvent(
                        type: "share.incoming",
                        payload: [
                            "pendingCount": count,
                            "source": "deepLink",
                        ]
                    )
                }
            }
            return true

        case "voice":
            ensureLoadedIfNeeded()
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            var payload: [String: Any] = ["action": "voice_dispatch", "source": "deepLink"]
            if let prompt = comps?.queryItems?.first(where: { $0.name == "prompt" })?.value, !prompt.isEmpty {
                payload["prompt"] = prompt
            }
            dispatchIntentPayload(payload)
            return true

        case "approvals":
            ensureLoadedIfNeeded()
            dispatchIntentPayload(["action": "view_approvals", "source": "deepLink"])
            return true

        case "open":
            ensureLoadedIfNeeded()
            dispatchIntentPayload(["action": "open", "source": "deepLink"])
            return true

        default:
            return false
        }
    }

    private func resolveIncomingURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "http" || scheme == "https" {
            return url
        }
        if scheme == "kaiwu" {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let rawParam = comps.queryItems?.first(where: { $0.name == "url" })?.value,
               let parsed = URL(string: rawParam),
               let s = parsed.scheme?.lowercased(), (s == "http" || s == "https") {
                return parsed
            }
            if let frag = url.fragment, Self.is43CharSecret(frag) {
                return URL(string: savedBaseURL() + "kaiwu/connect#" + frag)
            }
            if let host = url.host, host.contains(".") {
                var str = "https://" + host + url.path
                if let q = url.query, !q.isEmpty { str += "?" + q }
                if let f = url.fragment, !f.isEmpty { str += "#" + f }
                return URL(string: str)
            }
        }
        return nil
    }

    private func resolveUserInput(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if Self.is43CharSecret(trimmed) {
            return URL(string: savedBaseURL() + "kaiwu/connect#" + trimmed)
        }
        if trimmed.lowercased().hasPrefix("kaiwu://"), let u = URL(string: trimmed) {
            return resolveIncomingURL(u)
        }
        let withScheme = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")) ? trimmed : "https://" + trimmed
        return URL(string: withScheme)
    }

    private static func is43CharSecret(_ s: String) -> Bool {
        guard s.count == 43 else { return false }
        return s.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) ||
            (scalar.value >= 65 && scalar.value <= 90) ||
            (scalar.value >= 97 && scalar.value <= 122) ||
            scalar == "_" || scalar == "-"
        }
    }

    private func load(url: URL) {
        if let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") {
            lastAttemptedURL = url
        }
        bridgeV2.markWebLoading()
        let req = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
        webView.load(req)
    }

    private func dismissSplashIfNeeded() {
        guard !splashDismissed else { return }
        splashDismissed = true
        UIView.animate(withDuration: 0.24, delay: 0.04, options: .curveEaseOut, animations: {
            self.splashView.alpha = 0
        }, completion: { _ in
            self.splashView.isHidden = true
        })
    }

    private func showError(message: String) {
        dismissSplashIfNeeded()
        applyNativeTheme(isDark: true)
        setUnauthSettingsButtonVisible(false)
        hideCrashRecovery()
        errorDetailLabel.text = message
        errorView.isHidden = false
    }

    private func hideError() {
        errorView.isHidden = true
    }

    private func showCrashRecovery(detail: String) {
        dismissSplashIfNeeded()
        applyNativeTheme(isDark: true)
        setUnauthSettingsButtonVisible(false)
        hideError()
        crashDetailLabel.text = detail
        crashRecoveryView.isHidden = false
    }

    private func hideCrashRecovery() {
        crashRecoveryView?.isHidden = true
    }

    @objc private func manualRecoverWebProcess() {
        webProcessCrashTimestamps.removeAll()
        hideCrashRecovery()
        hideError()
        let target = lastCommittedURL ?? lastAttemptedURL ?? URL(string: savedBaseURL())
        if let target {
            load(url: target)
        } else {
            webView.reload()
        }
    }

    // MARK: - Actions & Compliance Center

    @objc private func retryConnection() {
        hideError()
        hideCrashRecovery()
        if let url = URL(string: savedBaseURL()) {
            load(url: url)
        }
    }

    @objc private func openSettingsCenter() {
        let endpointDisplay = currentOriginURL().host ?? "kaiwu.wujilabs.cn"
        let settingsVC = KaiwuSettingsViewController(appVersion: Self.appVersion, currentEndpoint: endpointDisplay)
        settingsVC.onScanQR = { [weak self] in
            self?.openQRScanner()
        }
        settingsVC.onPasteKey = { [weak self] in
            self?.showNodeDialog()
        }
        settingsVC.onReloadPage = { [weak self] in
            self?.hideError()
            self?.webView.reload()
        }
        settingsVC.onClearDataAndLogout = { [weak self] done in
            self?.performClearDataAndLogout(completion: done)
        }
        let nav = UINavigationController(rootViewController: settingsVC)
        nav.overrideUserInterfaceStyle = .dark
        nav.modalPresentationStyle = UIDevice.current.userInterfaceIdiom == .pad ? .formSheet : .pageSheet
        safePresent(nav)
    }

    /// Guideline 5.1.1(v) 注销清数完整闭环：
    /// 1) 发送 POST /kaiwu/logout 吊销服务端路由 Cookie；
    /// 2) 清空 WKWebsiteDataStore.default() 全量站点数据（Cookies/LocalStorage/Cache）；
    /// 3) 重置 kaiwu_saved_base_url 并重载回到默认首屏。
    private func performClearDataAndLogout(completion: @escaping () -> Void) {
        let origin = currentOriginURL()
        let logoutURL = origin.appendingPathComponent("kaiwu").appendingPathComponent("logout")
        let dataStore = WKWebsiteDataStore.default()

        let finalizeLocalWipe: () -> Void = { [weak self] in
            DispatchQueue.main.async {
                guard let self else {
                    completion()
                    return
                }
                let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
                dataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast) { [weak self] in
                    DispatchQueue.main.async {
                        if let sharedCookies = HTTPCookieStorage.shared.cookies {
                            for cookie in sharedCookies {
                                HTTPCookieStorage.shared.deleteCookie(cookie)
                            }
                        }
                        URLCache.shared.removeAllCachedResponses()
                        KaiwuOfflineCache.shared.clear(includeWebKitCache: false) { _ in }
                        UserDefaults.standard.removeObject(forKey: Self.baseURLKey)
                        self?.lastMainFrameHTTPStatus = 0
                        self?.lastCommittedURL = nil
                        self?.webProcessCrashTimestamps.removeAll()
                        self?.hideError()
                        self?.hideCrashRecovery()
                        self?.webView.stopLoading()
                        if let defaultURL = URL(string: Self.defaultBaseURL) {
                            let req = URLRequest(url: defaultURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
                            self?.webView.load(req)
                        }
                        completion()
                    }
                }
            }
        }

        // 先读取当前 WebKit Cookie 并主动向网关发送 POST /kaiwu/logout 吊销路由凭证（设置短超时避免离线阻塞）。
        dataStore.httpCookieStore.getAllCookies { cookies in
            var req = URLRequest(url: logoutURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 4.0
            req.setValue("application/json", forHTTPHeaderField: "Accept")

            let host = origin.host?.lowercased() ?? ""
            let matched = cookies.filter { cookie in
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return !domain.isEmpty && (host == domain || host.hasSuffix("." + domain))
            }
            if !matched.isEmpty {
                let headerFields = HTTPCookie.requestHeaderFields(with: matched)
                if let cookieHeader = headerFields["Cookie"] {
                    req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
                }
            }

            let task = URLSession.shared.dataTask(with: req) { _, _, _ in
                finalizeLocalWipe()
            }
            task.resume()
        }
    }

    @objc private func showQuickMenu() {
        let sheet = UIAlertController(
            title: "无极开物 · 连接与合规设置",
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "关于与合规设置", style: .default) { [weak self] _ in
            self?.openSettingsCenter()
        })
        sheet.addAction(UIAlertAction(title: "扫一扫接入工作台", style: .default) { [weak self] _ in
            self?.openQRScanner()
        })
        sheet.addAction(UIAlertAction(title: "粘贴通行钥匙 / 切换入口", style: .default) { [weak self] _ in
            self?.showNodeDialog()
        })
        sheet.addAction(UIAlertAction(title: "刷新当前页面", style: .default) { [weak self] _ in
            self?.hideError()
            self?.webView.reload()
        })
        sheet.addAction(UIAlertAction(title: "恢复默认主入口", style: .default) { [weak self] _ in
            UserDefaults.standard.set(Self.defaultBaseURL, forKey: Self.baseURLKey)
            self?.hideError()
            if let u = URL(string: Self.defaultBaseURL) { self?.load(url: u) }
        })
        sheet.addAction(UIAlertAction(title: "清除数据并注销本机席位", style: .destructive) { [weak self] _ in
            self?.confirmQuickLogout()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        safePresent(sheet)
    }

    private func confirmQuickLogout() {
        let alert = UIAlertController(
            title: "确认清除数据并注销本机席位？",
            message: "将吊销服务端路由 Cookie、清空本机所有站点数据并重置默认入口。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "确认清除并注销", style: .destructive) { [weak self] _ in
            self?.performClearDataAndLogout {}
        })
        safePresent(alert)
    }

    @objc private func openQRScanner() {
        let scanner = QRScannerViewController()
        scanner.modalPresentationStyle = .fullScreen
        scanner.onPasteFallback = { [weak self] in
            self?.showNodeDialog()
        }
        scanner.onScanned = { [weak self] payload in
            guard let self else { return }
            if let target = self.resolveUserInput(payload) {
                self.persistOriginIfAllowed(target)
                self.hideError()
                self.hideCrashRecovery()
                self.load(url: target)
            } else {
                self.showAlert(title: "未识别为开物通行码", message: "请扫描电脑端开物「设置 → 远程连接」生成的通行二维码。")
            }
        }
        safePresent(scanner)
    }

    @objc private func showNodeDialog() {
        let alert = UIAlertController(
            title: "通行钥匙直连 / 切换入口",
            message: "直接粘贴专属通行链接或钥匙码即可自动进入您的工作台",
            preferredStyle: .alert
        )
        alert.addTextField { [weak self] tf in
            tf.placeholder = "粘贴专属通行链接或入口地址"
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.clearButtonMode = .whileEditing
            if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               (clip.contains("kaiwu/connect#") || clip.contains("kaiwu.wujilabs.cn") || Self.is43CharSecret(clip)) {
                tf.text = clip
            } else {
                tf.text = self?.savedBaseURL()
            }
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "立即进入", style: .default) { [weak self, weak alert] _ in
            guard let self, let raw = alert?.textFields?.first?.text else { return }
            guard let target = self.resolveUserInput(raw) else {
                self.showAlert(title: "通行信息有误", message: "请粘贴完整的通行链接或有效工作台地址。")
                return
            }
            self.persistOriginIfAllowed(target)
            self.hideError()
            self.hideCrashRecovery()
            self.load(url: target)
        })
        safePresent(alert)
    }

    private func showAlert(title: String, message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "确定", style: .default))
        safePresent(a)
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == KaiwuOfflineCache.scheme {
            decisionHandler(.allow)
            return
        }
        if scheme == "kaiwu" {
            handleIncomingURL(url)
            decisionHandler(.cancel)
            return
        }
        if scheme == "http" || scheme == "https" {
            let host = url.host?.lowercased() ?? ""
            if navigationAction.targetFrame == nil || !isAllowedInternalHost(host) {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           let httpResp = navigationResponse.response as? HTTPURLResponse {
            lastMainFrameHTTPStatus = httpResp.statusCode
            let path = httpResp.url?.path.lowercased() ?? ""
            let isUnauthenticated = (httpResp.statusCode == 401 || httpResp.statusCode == 403 || path.hasPrefix("/kaiwu/connect"))
            DispatchQueue.main.async { [weak self] in
                self?.setUnauthSettingsButtonVisible(isUnauthenticated)
            }
        }
        if navigationResponse.canShowMIMEType {
            decisionHandler(.allow)
        } else {
            decisionHandler(.download)
        }
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        bridgeV2.markWebLoading()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let url = webView.url,
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https") {
            lastCommittedURL = url
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url,
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https") {
            lastCommittedURL = url
        }
        dismissSplashIfNeeded()
        hideError()
        hideCrashRecovery()
        bridgeV2.markWebReady()

        if let pendingIntent = KaiwuIntentBridge.shared.consumePending() {
            dispatchIntentPayload(pendingIntent)
        }
        notifyPendingSharedInboxIfNeeded(source: "didFinish")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let now = ProcessInfo.processInfo.systemUptime
        webProcessCrashTimestamps = webProcessCrashTimestamps.filter { (now - $0) <= Self.crashWindowSeconds }
        webProcessCrashTimestamps.append(now)

        let recoveryURL = lastCommittedURL ?? lastAttemptedURL ?? webView.url ?? URL(string: savedBaseURL())
        let crashCount = webProcessCrashTimestamps.count

        if crashCount <= Self.maxAutoReloadsInWindow {
            bridgeV2.markWebLoading()
            bridgeV2.emitEvent(
                type: "webview.recovered",
                payload: [
                    "crashCountInWindow": crashCount,
                    "url": recoveryURL?.absoluteString ?? savedBaseURL(),
                ]
            )
            if let recoveryURL,
               let scheme = recoveryURL.scheme?.lowercased(),
               (scheme == "http" || scheme == "https") {
                load(url: recoveryURL)
            } else if let fallback = URL(string: savedBaseURL()) {
                load(url: fallback)
            } else {
                webView.reload()
            }
        } else {
            showCrashRecovery(
                detail: "页面渲染进程在 30 秒内连续异常退出 \(crashCount) 次，已暂停自动刷新以防死循环。请点击下方「重新加载」恢复当前工作台。"
            )
        }
    }

    private func handleLoadError(_ error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        if nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102 { return }

        let isOfflinePage = webView.url?.scheme?.lowercased() == KaiwuOfflineCache.scheme
        let isNetworkDrop = nsErr.domain == NSURLErrorDomain && [
            NSURLErrorNotConnectedToInternet,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorCannotFindHost,
            NSURLErrorCannotConnectToHost,
            NSURLErrorTimedOut,
            NSURLErrorDNSLookupFailed,
        ].contains(nsErr.code)

        if isNetworkDrop && !isOfflinePage {
            let target = (lastAttemptedURL ?? lastCommittedURL)?.absoluteString ?? savedBaseURL()
            let fallbackURL = KaiwuOfflineCache.offlineFallbackURL(targetURL: target, reason: error.localizedDescription)
            hideError()
            webView.load(URLRequest(url: fallbackURL))
            return
        }

        showError(message: error.localizedDescription)
    }

    // MARK: - WKDownloadDelegate

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let safeName = suggestedFilename.isEmpty ? "kaiwu-download" : suggestedFilename
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        try? FileManager.default.removeItem(at: dest)
        pendingDownloadDestinations[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let dest = pendingDownloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let activity = UIActivityViewController(activityItems: [dest], applicationActivities: nil)
            self.safePresent(activity)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        pendingDownloadDestinations.removeValue(forKey: ObjectIdentifier(download))
    }

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if let host = url.host?.lowercased(), isAllowedInternalHost(host) {
                webView.load(navigationAction.request)
            } else {
                UIApplication.shared.open(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        if isAllowedInternalHost(origin.host.lowercased()) {
            decisionHandler(.grant)
        } else {
            decisionHandler(.prompt)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let a = UIAlertController(title: "无极开物", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
        safePresent(a, onDismissedFallback: { completionHandler() })
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let a = UIAlertController(title: "无极开物", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        safePresent(a, onDismissedFallback: { completionHandler(false) })
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let a = UIAlertController(title: "无极开物", message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "确定", style: .default) { [weak a] _ in completionHandler(a?.textFields?.first?.text) })
        safePresent(a, onDismissedFallback: { completionHandler(nil) })
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === webView?.scrollView
            && scrollView.zoomScale <= 1.01
            && scrollView.contentSize.height <= scrollView.bounds.height + 1
            && scrollView.contentOffset != .zero {
            scrollView.contentOffset = .zero
        }
    }
}
