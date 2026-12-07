// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import AVFoundation
import UIKit

final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScanned: ((String) -> Void)?
    var onPasteFallback: (() -> Void)?
    var onCancelled: (() -> Void)?
    var showPasteFallbackButton: Bool = true

    private static let obsidian = UIColor(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0, alpha: 1.0)
    private static let ember = UIColor(red: 1.0, green: 90.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let dimMaskLayer = CAShapeLayer()
    private let cornersLayer = CAShapeLayer()
    private let scanLine = CAGradientLayer()
    private let reticleBox = UIView()
    private var torchBtn: UIButton!
    private var didEmit = false
    private var torchOn = false

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.obsidian
        setupCamera()
        setupOverlay()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        updateCutoutGeometry()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didEmit = false
        startScanLineAnimation()
        if !session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        scanLine.removeAllAnimations()
        if session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.stopRunning()
            }
        }
    }

    private func setupCamera() {
        guard let device = AVCaptureDevice.default(for: .video) else {
            showFallback(message: "当前设备无可用摄像头，可改用「粘贴通行钥匙」登录。")
            return
        }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) { session.addInput(input) }
            let output = AVCaptureMetadataOutput()
            if session.canAddOutput(output) {
                session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.qr]
            }
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            previewLayer = layer
        } catch {
            showFallback(message: "无法访问摄像头（\(error.localizedDescription)），请在系统设置中允许相机权限或粘贴通行钥匙。")
        }
    }

    private func makeGlassPillButton(title: String, symbol: String? = nil) -> UIButton {
        let btn = UIButton(type: .system)
        if let symbol, let img = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)) {
            btn.setImage(img, for: .normal)
            btn.imageEdgeInsets = UIEdgeInsets(top: 0, left: -4, bottom: 0, right: 4)
        }
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0), for: .normal)
        btn.tintColor = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        btn.backgroundColor = UIColor(red: 12.0 / 255.0, green: 13.0 / 255.0, blue: 17.0 / 255.0, alpha: 0.72)
        btn.layer.cornerRadius = 18
        btn.layer.cornerCurve = .continuous
        btn.layer.borderWidth = 0.75
        btn.layer.borderColor = UIColor(white: 1.0, alpha: 0.16).cgColor
        btn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    private func setupOverlay() {
        // 半透明深曜石遮罩（中央镂空取景窗）
        dimMaskLayer.fillRule = .evenOdd
        dimMaskLayer.fillColor = UIColor(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0, alpha: 0.62).cgColor
        view.layer.addSublayer(dimMaskLayer)

        // 四角余烬橙取景标尺
        cornersLayer.fillColor = UIColor.clear.cgColor
        cornersLayer.strokeColor = Self.ember.cgColor
        cornersLayer.lineWidth = 3
        cornersLayer.lineCap = .round
        cornersLayer.lineJoin = .round
        view.layer.addSublayer(cornersLayer)

        // 不可交互的取景框锚点（供 Auto Layout 和扫光线复用）
        reticleBox.translatesAutoresizingMaskIntoConstraints = false
        reticleBox.backgroundColor = .clear
        reticleBox.isUserInteractionEnabled = false
        reticleBox.clipsToBounds = true
        reticleBox.layer.cornerRadius = 20
        reticleBox.layer.cornerCurve = .continuous
        reticleBox.layer.borderWidth = 0.75
        reticleBox.layer.borderColor = UIColor(white: 1.0, alpha: 0.16).cgColor
        view.addSubview(reticleBox)

        scanLine.colors = [
            Self.ember.withAlphaComponent(0.0).cgColor,
            Self.ember.withAlphaComponent(0.88).cgColor,
            Self.ember.withAlphaComponent(0.0).cgColor,
        ]
        scanLine.startPoint = CGPoint(x: 0, y: 0.5)
        scanLine.endPoint = CGPoint(x: 1, y: 0.5)
        reticleBox.layer.addSublayer(scanLine)

        let topBar = UIView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        let closeBtn = makeGlassPillButton(title: "取消", symbol: "xmark")
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        topBar.addSubview(closeBtn)

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "扫一扫接入"
        titleLabel.textColor = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        topBar.addSubview(titleLabel)

        torchBtn = makeGlassPillButton(title: "照明", symbol: "flashlight.off.fill")
        torchBtn.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)
        topBar.addSubview(torchBtn)

        let hint = UILabel()
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.text = "将电脑端开物的通行二维码放入框内，自动识别登录"
        hint.textColor = UIColor(white: 0.96, alpha: 0.82)
        hint.font = .systemFont(ofSize: 14, weight: .regular)
        hint.textAlignment = .center
        hint.numberOfLines = 2
        view.addSubview(hint)

        let pasteBtn = makeGlassPillButton(title: "改为粘贴通行钥匙", symbol: "link")
        pasteBtn.contentEdgeInsets = UIEdgeInsets(top: 11, left: 20, bottom: 11, right: 20)
        pasteBtn.layer.cornerRadius = 21
        pasteBtn.isHidden = !showPasteFallbackButton
        pasteBtn.addTarget(self, action: #selector(pasteFallbackTapped), for: .touchUpInside)
        view.addSubview(pasteBtn)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            topBar.heightAnchor.constraint(equalToConstant: 40),
            closeBtn.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            closeBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            titleLabel.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            torchBtn.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            torchBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            reticleBox.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            reticleBox.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -28),
            reticleBox.widthAnchor.constraint(equalToConstant: 256),
            reticleBox.heightAnchor.constraint(equalToConstant: 256),

            hint.topAnchor.constraint(equalTo: reticleBox.bottomAnchor, constant: 24),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),

            pasteBtn.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pasteBtn.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),
        ])
    }

    private func updateCutoutGeometry() {
        let holeRect = reticleBox.frame
        guard holeRect.width > 0 else { return }

        let outer = UIBezierPath(rect: view.bounds)
        let inner = UIBezierPath(roundedRect: holeRect, cornerRadius: 20)
        outer.append(inner)
        dimMaskLayer.path = outer.cgPath

        let r: CGFloat = 20
        let arm: CGFloat = 24
        let p = UIBezierPath()
        // 左上角
        p.move(to: CGPoint(x: holeRect.minX, y: holeRect.minY + r + arm))
        p.addLine(to: CGPoint(x: holeRect.minX, y: holeRect.minY + r))
        p.addArc(withCenter: CGPoint(x: holeRect.minX + r, y: holeRect.minY + r), radius: r, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        p.addLine(to: CGPoint(x: holeRect.minX + r + arm, y: holeRect.minY))
        // 右上角
        p.move(to: CGPoint(x: holeRect.maxX - r - arm, y: holeRect.minY))
        p.addLine(to: CGPoint(x: holeRect.maxX - r, y: holeRect.minY))
        p.addArc(withCenter: CGPoint(x: holeRect.maxX - r, y: holeRect.minY + r), radius: r, startAngle: 1.5 * .pi, endAngle: 0, clockwise: true)
        p.addLine(to: CGPoint(x: holeRect.maxX, y: holeRect.minY + r + arm))
        // 右下角
        p.move(to: CGPoint(x: holeRect.maxX, y: holeRect.maxY - r - arm))
        p.addLine(to: CGPoint(x: holeRect.maxX, y: holeRect.maxY - r))
        p.addArc(withCenter: CGPoint(x: holeRect.maxX - r, y: holeRect.maxY - r), radius: r, startAngle: 0, endAngle: 0.5 * .pi, clockwise: true)
        p.addLine(to: CGPoint(x: holeRect.maxX - r - arm, y: holeRect.maxY))
        // 左下角
        p.move(to: CGPoint(x: holeRect.minX + r + arm, y: holeRect.maxY))
        p.addLine(to: CGPoint(x: holeRect.minX + r, y: holeRect.maxY))
        p.addArc(withCenter: CGPoint(x: holeRect.minX + r, y: holeRect.maxY - r), radius: r, startAngle: 0.5 * .pi, endAngle: .pi, clockwise: true)
        p.addLine(to: CGPoint(x: holeRect.minX, y: holeRect.maxY - r - arm))
        cornersLayer.path = p.cgPath

        scanLine.frame = CGRect(x: 16, y: 18, width: holeRect.width - 32, height: 2.5)
    }

    private func startScanLineAnimation() {
        scanLine.removeAllAnimations()
        let anim = CABasicAnimation(keyPath: "position.y")
        anim.fromValue = 22.0
        anim.toValue = 234.0
        anim.duration = 2.1
        anim.autoreverses = true
        anim.repeatCount = .infinity
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        scanLine.add(anim, forKey: "kaiwuScanSweep")
    }

    private func showFallback(message: String) {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = message
        label.textColor = UIColor(white: 0.84, alpha: 1)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 14)
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -28),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 44),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -44),
        ])
    }

    @objc private func closeTapped() {
        dismiss(animated: true) { [weak self] in
            self?.onCancelled?()
        }
    }

    @objc private func pasteFallbackTapped() {
        dismiss(animated: true) { [weak self] in
            guard let self else { return }
            if let fallback = self.onPasteFallback {
                fallback()
            } else {
                self.onCancelled?()
            }
        }
    }

    @objc private func toggleTorch() {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            torchOn.toggle()
            device.torchMode = torchOn ? .on : .off
            device.unlockForConfiguration()
            let sym = torchOn ? "flashlight.on.fill" : "flashlight.off.fill"
            let cfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            torchBtn.setImage(UIImage(systemName: sym, withConfiguration: cfg), for: .normal)
            torchBtn.tintColor = torchOn ? Self.ember : UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
            torchBtn.layer.borderColor = (torchOn ? Self.ember.withAlphaComponent(0.55) : UIColor(white: 1.0, alpha: 0.16)).cgColor
        } catch {}
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didEmit,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return }
        didEmit = true
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.success)
        session.stopRunning()
        dismiss(animated: true) { [weak self] in
            self?.onScanned?(value)
        }
    }
}
