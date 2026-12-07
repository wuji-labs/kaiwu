// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import ObjectiveC
import UIKit
import UniformTypeIdentifiers

/// 系统分享扩展控制器：接收图片、文本、链接与文件，写入 App Group `SharedInbox/` 并唤起主 App `kaiwu://share-inbox`。
final class ShareViewController: UIViewController {
    private static let darkCanvas = UIColor(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0, alpha: 0.72)
    private static let cardSurface = UIColor(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0, alpha: 1.0)
    private static let fieldSurface = UIColor(red: 11.0 / 255.0, green: 12.0 / 255.0, blue: 16.0 / 255.0, alpha: 1.0)
    private static let emberAccent = UIColor(red: 1.0, green: 90.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)
    private static let primaryInk = UIColor(red: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
    private static let secondaryInk = UIColor(white: 0.96, alpha: 0.62)

    private let summaryLabel = UILabel()
    private let previewLabel = UILabel()
    private let noteTextView = UITextView()
    private let sendButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    private let stateLock = NSLock()
    private var extractedTexts: [String] = []
    private var extractedURLs: [String] = []
    private var extractedAttachments: [KaiwuSharedAttachment] = []
    private var isExtractionComplete = false
    private var isSubmitting = false

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = Self.darkCanvas
        setupUI()
        extractIncomingItems()
    }

    // MARK: - UI

    private func setupUI() {
        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = Self.cardSurface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.75
        card.layer.borderColor = UIColor(white: 1.0, alpha: 0.14).cgColor
        view.addSubview(card)

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "发送到无极开物"
        titleLabel.textColor = Self.primaryInk
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)

        let cancelBtn = UIButton(type: .system)
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        cancelBtn.setTitle("取消", for: .normal)
        cancelBtn.setTitleColor(Self.secondaryInk, for: .normal)
        cancelBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        cancelBtn.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.text = "正在解析分享内容..."
        summaryLabel.textColor = Self.emberAccent
        summaryLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        summaryLabel.numberOfLines = 2

        previewLabel.translatesAutoresizingMaskIntoConstraints = false
        previewLabel.text = "支持文本、链接、图片与常用文档，保存后将自动转交工作台。"
        previewLabel.textColor = Self.secondaryInk
        previewLabel.font = .systemFont(ofSize: 13)
        previewLabel.numberOfLines = 3

        let noteTitle = UILabel()
        noteTitle.translatesAutoresizingMaskIntoConstraints = false
        noteTitle.text = "补充派活说明（选填）"
        noteTitle.textColor = Self.secondaryInk
        noteTitle.font = .systemFont(ofSize: 12, weight: .medium)

        noteTextView.translatesAutoresizingMaskIntoConstraints = false
        noteTextView.backgroundColor = Self.fieldSurface
        noteTextView.textColor = Self.primaryInk
        noteTextView.tintColor = Self.emberAccent
        noteTextView.font = .systemFont(ofSize: 14)
        noteTextView.layer.cornerRadius = 12
        noteTextView.layer.cornerCurve = .continuous
        noteTextView.layer.borderWidth = 0.75
        noteTextView.layer.borderColor = UIColor(white: 1.0, alpha: 0.1).cgColor
        noteTextView.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.setTitle("发送到工作台", for: .normal)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        sendButton.backgroundColor = Self.emberAccent
        sendButton.layer.cornerRadius = 14
        sendButton.layer.cornerCurve = .continuous
        sendButton.isEnabled = false
        sendButton.alpha = 0.55
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = Self.emberAccent
        spinner.startAnimating()

        card.addSubview(titleLabel)
        card.addSubview(cancelBtn)
        card.addSubview(spinner)
        card.addSubview(summaryLabel)
        card.addSubview(previewLabel)
        card.addSubview(noteTitle)
        card.addSubview(noteTextView)
        card.addSubview(sendButton)

        NSLayoutConstraint.activate([
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -24),
            card.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),

            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),

            cancelBtn.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            cancelBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            spinner.centerYAnchor.constraint(equalTo: summaryLabel.centerYAnchor),
            spinner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),

            summaryLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
            summaryLabel.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: 8),
            summaryLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            previewLabel.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 8),
            previewLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            previewLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            noteTitle.topAnchor.constraint(equalTo: previewLabel.bottomAnchor, constant: 16),
            noteTitle.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),

            noteTextView.topAnchor.constraint(equalTo: noteTitle.bottomAnchor, constant: 8),
            noteTextView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            noteTextView.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            noteTextView.heightAnchor.constraint(equalToConstant: 84),

            sendButton.topAnchor.constraint(equalTo: noteTextView.bottomAnchor, constant: 18),
            sendButton.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            sendButton.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            sendButton.heightAnchor.constraint(equalToConstant: 48),
            sendButton.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
        ])
    }

    // MARK: - Item Extraction

    private func extractIncomingItems() {
        let inputItems = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = inputItems.flatMap { $0.attachments ?? [] }

        guard !providers.isEmpty else {
            finishExtractionUI(errorMessage: "未检测到可分享的内容")
            return
        }

        let group = DispatchGroup()
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                group.enter()
                extractImage(from: provider) { group.leave() }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                extractFileURL(from: provider) { group.leave() }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                extractURL(from: provider) { group.leave() }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                group.enter()
                extractPlainText(from: provider) { group.leave() }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) {
                group.enter()
                extractGenericData(from: provider) { group.leave() }
            }
        }

        group.notify(queue: .main) { [weak self] in
            self?.finishExtractionUI(errorMessage: nil)
        }
    }

    private func extractImage(from provider: NSItemProvider, done: @escaping () -> Void) {
        let typeId = UTType.image.identifier
        provider.loadItem(forTypeIdentifier: typeId, options: nil) { [weak self] item, _ in
            defer { done() }
            guard let self else { return }

            var imageData: Data?
            var filename = (provider.suggestedName ?? "shared-image") + ".png"
            var mimeType = "image/png"

            if let url = item as? URL {
                imageData = try? Data(contentsOf: url)
                if !url.lastPathComponent.isEmpty {
                    filename = url.lastPathComponent
                }
                if let ut = UTType(filenameExtension: url.pathExtension), let mime = ut.preferredMIMEType {
                    mimeType = mime
                }
            } else if let image = item as? UIImage {
                if let jpeg = image.jpegData(compressionQuality: 0.9) {
                    imageData = jpeg
                    filename = (provider.suggestedName ?? "shared-image") + ".jpg"
                    mimeType = "image/jpeg"
                } else {
                    imageData = image.pngData()
                }
            } else if let data = item as? Data {
                imageData = data
            }

            if let data = imageData,
               let stored = try? KaiwuSharedInboxStore.shared.storeAttachmentData(
                   data,
                   filename: filename,
                   mimeType: mimeType,
                   uti: typeId
               ) {
                self.appendAttachment(stored)
            }
        }
    }

    private func extractFileURL(from provider: NSItemProvider, done: @escaping () -> Void) {
        let typeId = UTType.fileURL.identifier
        provider.loadFileRepresentation(forTypeIdentifier: typeId) { [weak self] tempURL, _ in
            defer { done() }
            guard let self, let tempURL, let data = try? Data(contentsOf: tempURL) else { return }
            let ext = tempURL.pathExtension
            let ut = UTType(filenameExtension: ext)
            let mimeType = ut?.preferredMIMEType ?? "application/octet-stream"
            let filename = tempURL.lastPathComponent.isEmpty
                ? (provider.suggestedName ?? "shared-file.bin")
                : tempURL.lastPathComponent

            if let stored = try? KaiwuSharedInboxStore.shared.storeAttachmentData(
                data,
                filename: filename,
                mimeType: mimeType,
                uti: ut?.identifier ?? typeId
            ) {
                self.appendAttachment(stored)
            }
        }
    }

    private func extractURL(from provider: NSItemProvider, done: @escaping () -> Void) {
        let typeId = UTType.url.identifier
        provider.loadItem(forTypeIdentifier: typeId, options: nil) { [weak self] item, _ in
            defer { done() }
            guard let self else { return }

            let resolvedURL: URL?
            if let u = item as? URL {
                resolvedURL = u
            } else if let s = item as? String {
                resolvedURL = URL(string: s)
            } else if let data = item as? Data, let s = String(data: data, encoding: .utf8) {
                resolvedURL = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                resolvedURL = nil
            }

            guard let url = resolvedURL else { return }
            if url.isFileURL, let data = try? Data(contentsOf: url) {
                let ut = UTType(filenameExtension: url.pathExtension)
                if let stored = try? KaiwuSharedInboxStore.shared.storeAttachmentData(
                    data,
                    filename: url.lastPathComponent,
                    mimeType: ut?.preferredMIMEType ?? "application/octet-stream",
                    uti: ut?.identifier ?? UTType.data.identifier
                ) {
                    self.appendAttachment(stored)
                }
            } else {
                self.appendURL(url.absoluteString)
            }
        }
    }

    private func extractPlainText(from provider: NSItemProvider, done: @escaping () -> Void) {
        let typeId = UTType.plainText.identifier
        provider.loadItem(forTypeIdentifier: typeId, options: nil) { [weak self] item, _ in
            defer { done() }
            guard let self else { return }

            if let text = item as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    self.appendText(trimmed)
                }
            } else if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    self.appendText(trimmed)
                }
            }
        }
    }

    private func extractGenericData(from provider: NSItemProvider, done: @escaping () -> Void) {
        let typeId = provider.registeredTypeIdentifiers.first ?? UTType.data.identifier
        provider.loadDataRepresentation(forTypeIdentifier: typeId) { [weak self] data, _ in
            defer { done() }
            guard let self, let data, !data.isEmpty else { return }
            let ut = UTType(typeId)
            let ext = ut?.preferredFilenameExtension ?? "bin"
            let base = provider.suggestedName ?? "shared-item"
            let filename = (base as NSString).pathExtension.isEmpty ? "\(base).\(ext)" : base
            if let stored = try? KaiwuSharedInboxStore.shared.storeAttachmentData(
                data,
                filename: filename,
                mimeType: ut?.preferredMIMEType ?? "application/octet-stream",
                uti: typeId
            ) {
                self.appendAttachment(stored)
            }
        }
    }

    private func appendText(_ text: String) {
        stateLock.lock()
        extractedTexts.append(text)
        stateLock.unlock()
    }

    private func appendURL(_ url: String) {
        stateLock.lock()
        extractedURLs.append(url)
        stateLock.unlock()
    }

    private func appendAttachment(_ attachment: KaiwuSharedAttachment) {
        stateLock.lock()
        extractedAttachments.append(attachment)
        stateLock.unlock()
    }

    private func finishExtractionUI(errorMessage: String?) {
        spinner.stopAnimating()
        spinner.isHidden = true

        stateLock.lock()
        let texts = extractedTexts
        let urls = extractedURLs
        let attachments = extractedAttachments
        isExtractionComplete = true
        stateLock.unlock()

        if let errorMessage {
            summaryLabel.text = errorMessage
            previewLabel.text = "请返回重新选择需要分享的内容。"
            sendButton.isEnabled = false
            sendButton.alpha = 0.45
            return
        }

        let totalParts = texts.count + urls.count + attachments.count
        guard totalParts > 0 else {
            summaryLabel.text = "未能提取有效内容"
            previewLabel.text = "当前分享项格式不受支持或内容为空。"
            sendButton.isEnabled = false
            sendButton.alpha = 0.45
            return
        }

        var segments: [String] = []
        if !attachments.isEmpty { segments.append("\(attachments.count) 个文件/图片") }
        if !urls.isEmpty { segments.append("\(urls.count) 条链接") }
        if !texts.isEmpty { segments.append("\(texts.count) 段文本") }
        summaryLabel.text = "已就绪：" + segments.joined(separator: " · ")

        if let firstFile = attachments.first {
            previewLabel.text = "附件：\(firstFile.filename)（\(ByteCountFormatter.string(fromByteCount: Int64(firstFile.sizeBytes), countStyle: .file))）"
        } else if let firstURL = urls.first {
            previewLabel.text = firstURL
        } else if let firstText = texts.first {
            previewLabel.text = firstText
        }

        sendButton.isEnabled = true
        sendButton.alpha = 1.0
    }

    // MARK: - Actions

    @objc private func sendTapped() {
        guard isExtractionComplete, !isSubmitting else { return }
        isSubmitting = true
        sendButton.isEnabled = false
        sendButton.setTitle("正在保存并打开无极开物...", for: .normal)

        stateLock.lock()
        let combinedText = extractedTexts.joined(separator: "\n\n")
        let primaryURL = extractedURLs.first
        let extraURLs = extractedURLs.dropFirst().joined(separator: "\n")
        let attachments = extractedAttachments
        stateLock.unlock()

        let mergedText: String? = {
            let parts = [combinedText, extraURLs].filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        }()
        let userNote = noteTextView.text.trimmingCharacters(in: .whitespacesAndNewlines)

        let item = KaiwuSharedInboxItem(
            id: UUID().uuidString.lowercased(),
            createdAtEpochMs: Int64(Date().timeIntervalSince1970 * 1000),
            text: mergedText,
            url: primaryURL,
            note: userNote.isEmpty ? nil : userNote,
            attachments: attachments
        )

        do {
            _ = try KaiwuSharedInboxStore.shared.enqueue(item)
            openHostApp(url: KaiwuDeepLink.shareInbox) { [weak self] _ in
                self?.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
            }
        } catch {
            isSubmitting = false
            sendButton.isEnabled = true
            sendButton.setTitle("重试发送到工作台", for: .normal)
            summaryLabel.text = "写入共享收件箱失败"
            previewLabel.text = error.localizedDescription
        }
    }

    @objc private func cancelTapped() {
        cleanupUncommittedAttachments()
        let err = NSError(
            domain: "com.wujilabs.kaiwu.share",
            code: NSUserCancelledError,
            userInfo: [NSLocalizedDescriptionKey: "用户取消分享"]
        )
        extensionContext?.cancelRequest(withError: err)
    }

    private func cleanupUncommittedAttachments() {
        stateLock.lock()
        let attachments = extractedAttachments
        extractedAttachments.removeAll()
        stateLock.unlock()

        guard let inboxDir = try? KaiwuSharedInboxStore.shared.inboxDirectoryURL().url else { return }
        for attachment in attachments {
            let fileURL = inboxDir.appendingPathComponent(attachment.relativePath, isDirectory: false)
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// 兼容 APPLICATION_EXTENSION_API_ONLY 与 iOS 16–18 的主 App 深链唤起方案。
    private func openHostApp(url: URL, completion: @escaping (Bool) -> Void) {
        let modernSelector = sel_registerName("openURL:options:completionHandler:")
        let legacySelector = sel_registerName("openURL:")

        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: modernSelector),
               let cls = object_getClass(current),
               let imp = class_getMethodImplementation(cls, modernSelector) {
                typealias OpenURLFunc = @convention(c) (
                    AnyObject,
                    Selector,
                    NSURL,
                    NSDictionary,
                    (@convention(block) (Bool) -> Void)?
                ) -> Void
                let fn = unsafeBitCast(imp, to: OpenURLFunc.self)
                fn(current, modernSelector, url as NSURL, NSDictionary()) { opened in
                    DispatchQueue.main.async { completion(opened) }
                }
                return
            }
            if current.responds(to: legacySelector) {
                _ = current.perform(legacySelector, with: url)
                DispatchQueue.main.async { completion(true) }
                return
            }
            responder = current.next
        }

        if let context = extensionContext {
            context.open(url) { opened in
                DispatchQueue.main.async { completion(opened) }
            }
        } else {
            DispatchQueue.main.async { completion(false) }
        }
    }
}
