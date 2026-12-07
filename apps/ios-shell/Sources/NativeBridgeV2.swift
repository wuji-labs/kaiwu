// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import UIKit
import UniformTypeIdentifiers
import WebKit

/// 桥接宿主协议：向 NativeBridgeV2 提供安全模态展示与扫码能力，保持解耦与零循环引用。
protocol NativeBridgeV2Host: AnyObject {
    @discardableResult
    func nativeBridgePresent(_ controller: UIViewController, animated: Bool, onRejected: (() -> Void)?) -> Bool
    func nativeBridgeRequestQRScan(completion: @escaping (Result<String, Error>) -> Void)
}

/// 避免 WKUserContentController 对代理对象形成强引用环。
final class KaiwuWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// 统一异步原生桥接协议 v2：
/// - 100% 保留 v1 同步方法（platform / version / openScanner / openConnectionSheet / openSettings / setTheme）
/// - 暴露 bridgeVersion: 2、capabilities 列表、invoke(method, params) Promise（30s 超时清理）
/// - 提供 Native → Web 统一事件总线 `kaiwu:native-event`（带就绪前缓冲防丢事件）
final class NativeBridgeV2: NSObject, WKScriptMessageHandler, UIDocumentPickerDelegate {
    static let v1HandlerName = "kaiwuNative"
    static let v2HandlerName = "kaiwuNativeV2"
    static let capabilities: [String] = [
        "haptics",
        "push",
        "liveActivity",
        "audioSession",
        "biometric",
        "secureStore",
        "scanner",
        "share",
        "saveBlob",
        "clipboardImage",
        "offlineCache",
    ]

    private static let maxBlobDecodeBytes = 100 * 1024 * 1024

    private weak var host: NativeBridgeV2Host?
    private weak var webView: WKWebView?
    private var isWebReady = false
    private var pendingEvents: [(type: String, payload: [String: Any])] = []

    private var activeExportCompletion: ((Result<[String: Any], Error>) -> Void)?
    private var activeExportMeta: (filename: String, sizeBytes: Int)?

    init(host: NativeBridgeV2Host) {
        self.host = host
        super.init()
    }

    func attach(webView: WKWebView) {
        self.webView = webView
    }

    func markWebLoading() {
        isWebReady = false
    }

    func markWebReady() {
        isWebReady = true
        flushPendingEvents()
    }

    // MARK: - UserScript Injection

    static func makeBootstrapScript(version: String) -> WKUserScript {
        let capsJSON = (try? String(
            data: JSONSerialization.data(withJSONObject: capabilities, options: []),
            encoding: .utf8
        )) ?? "[]"

        let source = """
        (function(){
          if (window.__KAIWU_NATIVE__ && window.__KAIWU_NATIVE__.bridgeVersion === 2) return;

          var postV1 = function(action, payload) {
            try {
              window.webkit.messageHandlers.\(v1HandlerName).postMessage({ action: action, payload: payload === undefined ? null : payload });
            } catch (_) {}
          };

          var pending = Object.create(null);
          var reqSeq = 0;
          var DEFAULT_TIMEOUT_MS = 30000;

          window.__KAIWU_NATIVE_RESOLVE__ = function(id, ok, payload) {
            var entry = pending[id];
            if (!entry) return;
            clearTimeout(entry.timer);
            delete pending[id];
            if (ok) {
              entry.resolve(payload);
            } else {
              var msg = (payload && typeof payload === 'object' && payload.message)
                ? String(payload.message)
                : String(payload || 'Native bridge invocation failed');
              var err = new Error(msg);
              if (payload && typeof payload === 'object') {
                if (payload.code !== undefined) err.code = payload.code;
                err.details = payload;
              }
              entry.reject(err);
            }
          };

          window.__KAIWU_NATIVE_EMIT__ = function(type, payload) {
            try {
              var detail = { type: String(type || ''), payload: payload === undefined ? null : payload };
              window.dispatchEvent(new CustomEvent('kaiwu:native-event', { detail: detail }));
            } catch (_) {}
          };

          var invoke = function(method, params) {
            return new Promise(function(resolve, reject) {
              if (!method || typeof method !== 'string') {
                reject(new Error('Invalid bridge method name'));
                return;
              }
              var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(v2HandlerName);
              if (!handler || typeof handler.postMessage !== 'function') {
                reject(new Error('Native bridge v2 channel unavailable'));
                return;
              }
              var id = 'kw_' + (++reqSeq) + '_' + Date.now().toString(36);
              var timer = setTimeout(function() {
                if (!pending[id]) return;
                delete pending[id];
                var err = new Error('Native bridge timeout (30s): ' + method);
                err.code = 'TIMEOUT';
                reject(err);
              }, DEFAULT_TIMEOUT_MS);
              pending[id] = { resolve: resolve, reject: reject, timer: timer };
              try {
                handler.postMessage({
                  id: id,
                  method: method,
                  params: (params && typeof params === 'object') ? params : {}
                });
              } catch (postErr) {
                clearTimeout(timer);
                delete pending[id];
                reject(postErr);
              }
            });
          };

          var onNativeEvent = function(type, listener) {
            if (typeof listener !== 'function') return function() {};
            var wrapped = function(ev) {
              var detail = ev && ev.detail;
              if (!detail) return;
              if (!type || type === '*' || detail.type === type) {
                listener(detail.payload, detail);
              }
            };
            window.addEventListener('kaiwu:native-event', wrapped);
            return function() {
              window.removeEventListener('kaiwu:native-event', wrapped);
            };
          };

          window.__KAIWU_NATIVE__ = {
            platform: 'ios',
            version: '\(version)',
            bridgeVersion: 2,
            capabilities: \(capsJSON),
            openScanner: function() { postV1('openScanner'); },
            openConnectionSheet: function() { postV1('openConnectionSheet'); },
            openSettings: function() { postV1('openSettings'); },
            setTheme: function(mode) { postV1('setTheme', mode === 'light' ? 'light' : 'dark'); },
            invoke: invoke,
            on: onNativeEvent
          };

          var syncTheme = function() {
            if (!document.body) return;
            var isDark = document.body.hasAttribute('data-ds-dark-theme')
              || (!document.documentElement.dataset.dsThemeSource && window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
            postV1('setTheme', isDark ? 'dark' : 'light');
          };

          var syncAuthState = function() {
            try {
              var path = (window.location && window.location.pathname) ? window.location.pathname.toLowerCase() : '';
              var hasTokenInput = !!document.querySelector('input[name="token"], input[data-kaiwu-login], [data-kaiwu-login-screen]');
              var isConnectPage = path.indexOf('/kaiwu/connect') === 0;
              var unauth = hasTokenInput || isConnectPage;
              postV1('authState', unauth ? 'unauthenticated' : 'authenticated');
            } catch (_) {}
          };

          var onReady = function() {
            syncTheme();
            syncAuthState();
            if (document.body) {
              var observer = new MutationObserver(syncTheme);
              observer.observe(document.body, { attributes: true, attributeFilter: ['data-ds-dark-theme'] });
            }
          };

          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', onReady, { once: true });
          } else {
            onReady();
          }

          if (window.matchMedia) {
            var mq = window.matchMedia('(prefers-color-scheme: dark)');
            if (mq.addEventListener) mq.addEventListener('change', syncTheme);
          }
        })();
        """

        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    // MARK: - Event Bus (Native -> Web)

    func emitEvent(type: String, payload: [String: Any] = [:]) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.isWebReady, let webView = self.webView else {
                self.pendingEvents.append((type, payload))
                if self.pendingEvents.count > 64 {
                    self.pendingEvents.removeFirst(self.pendingEvents.count - 64)
                }
                return
            }
            self.evaluateEmit(on: webView, type: type, payload: payload)
        }
    }

    private func flushPendingEvents() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isWebReady, let webView = self.webView else { return }
            let batch = self.pendingEvents
            self.pendingEvents.removeAll()
            for item in batch {
                self.evaluateEmit(on: webView, type: item.type, payload: item.payload)
            }
        }
    }

    private func evaluateEmit(on webView: WKWebView, type: String, payload: [String: Any]) {
        let typeJSON = Self.encodeJSONLiteral(type)
        let payloadJSON = Self.encodeJSONLiteral(payload)
        let js = """
        (function(){
          if (typeof window.__KAIWU_NATIVE_EMIT__ === 'function') {
            window.__KAIWU_NATIVE_EMIT__(\(typeJSON), \(payloadJSON));
          } else {
            window.dispatchEvent(new CustomEvent('kaiwu:native-event', { detail: { type: \(typeJSON), payload: \(payloadJSON) } }));
          }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - WKScriptMessageHandler (v2 invoke)

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.v2HandlerName,
              let body = message.body as? [String: Any],
              let requestId = body["id"] as? String,
              let method = body["method"] as? String else {
            return
        }
        let params = (body["params"] as? [String: Any]) ?? [:]
        DispatchQueue.main.async { [weak self] in
            self?.dispatch(requestId: requestId, method: method, params: params)
        }
    }

    private func dispatch(requestId: String, method: String, params: [String: Any]) {
        switch method {
        // MARK: Haptics
        case "haptics.impact":
            handleHapticsImpact(requestId: requestId, params: params)
        case "haptics.notification":
            handleHapticsNotification(requestId: requestId, params: params)
        case "haptics.selection":
            handleHapticsSelection(requestId: requestId)

        // MARK: Push Notifications
        case "push.register":
            KaiwuPushManager.shared.register { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }
        case "push.setBadge":
            let count = Self.parseInt(params["count"] ?? params["badge"]) ?? 0
            KaiwuPushManager.shared.setBadge(count: count) { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }
        case "push.showLocal":
            KaiwuPushManager.shared.showLocal(params: params) { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }

        // MARK: Live Activity
        case "liveActivity.start":
            KaiwuLiveActivityManager.shared.start(params: params) { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }
        case "liveActivity.update":
            KaiwuLiveActivityManager.shared.update(params: params) { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }
        case "liveActivity.end":
            KaiwuLiveActivityManager.shared.end(params: params) { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }

        // MARK: Audio Session
        case "audioSession.configure":
            let modeRaw = (params["mode"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "idle"
            guard let mode = KaiwuAudioSessionManager.Mode(rawValue: modeRaw) else {
                reject(requestId: requestId, code: "INVALID_PARAMS", message: "不支持的音频模式：\(modeRaw)")
                return
            }
            let preferSpeaker = (params["preferSpeaker"] as? Bool) ?? true
            let allowBluetooth = (params["allowBluetooth"] as? Bool) ?? true
            KaiwuAudioSessionManager.shared.configure(
                mode: mode,
                preferSpeaker: preferSpeaker,
                allowBluetooth: allowBluetooth
            ) { [weak self] result in
                self?.finish(requestId: requestId, result: result)
            }

        // MARK: Biometric & Keychain SecureStore
        case "biometric.authenticate":
            let reason = (params["reason"] as? String) ?? "请验证身份以继续安全操作"
            let allowPasscode = (params["allowDevicePasscode"] as? Bool) ?? true
            let fallbackTitle = params["fallbackTitle"] as? String
            KaiwuSecurityStore.shared.authenticate(
                reason: reason,
                allowDevicePasscode: allowPasscode,
                fallbackTitle: fallbackTitle
            ) { [weak self] payload in
                self?.resolve(requestId: requestId, payload: payload)
            }

        case "secureStore.set":
            guard let key = params["key"] as? String,
                  let value = params["value"] as? String else {
                reject(requestId: requestId, code: "INVALID_PARAMS", message: "secureStore.set 需要提供字符串类型的 key 与 value")
                return
            }
            let requireBiometric = (params["requireBiometric"] as? Bool) ?? false
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                do {
                    try KaiwuSecurityStore.shared.set(key: key, value: value, requireBiometric: requireBiometric)
                    self?.resolve(requestId: requestId, payload: ["saved": true, "key": key])
                } catch {
                    self?.reject(requestId: requestId, code: "KEYCHAIN_ERROR", message: error.localizedDescription)
                }
            }

        case "secureStore.get":
            guard let key = params["key"] as? String else {
                reject(requestId: requestId, code: "INVALID_PARAMS", message: "secureStore.get 需要提供 key")
                return
            }
            let prompt = params["prompt"] as? String
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                do {
                    if let value = try KaiwuSecurityStore.shared.get(key: key, prompt: prompt) {
                        self?.resolve(requestId: requestId, payload: ["key": key, "found": true, "value": value])
                    } else {
                        self?.resolve(requestId: requestId, payload: ["key": key, "found": false, "value": NSNull()])
                    }
                } catch {
                    self?.reject(requestId: requestId, code: "KEYCHAIN_ERROR", message: error.localizedDescription)
                }
            }

        case "secureStore.delete":
            guard let key = params["key"] as? String else {
                reject(requestId: requestId, code: "INVALID_PARAMS", message: "secureStore.delete 需要提供 key")
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                do {
                    let deleted = try KaiwuSecurityStore.shared.delete(key: key)
                    self?.resolve(requestId: requestId, payload: ["key": key, "deleted": deleted])
                } catch {
                    self?.reject(requestId: requestId, code: "KEYCHAIN_ERROR", message: error.localizedDescription)
                }
            }

        // MARK: File / Share / Clipboard / Scanner
        case "file.saveBlob":
            handleSaveBlob(requestId: requestId, params: params)

        case "share.present":
            handleSharePresent(requestId: requestId, params: params)

        case "share.consumePending":
            let clear = (params["clear"] as? Bool) ?? true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let items = KaiwuSharedInboxStore.shared.consumeAll(clear: clear)
                self?.resolve(requestId: requestId, payload: [
                    "items": items,
                    "count": items.count,
                ])
            }

        case "clipboard.readImage":
            handleClipboardReadImage(requestId: requestId)

        case "clipboard.writeImage":
            handleClipboardWriteImage(requestId: requestId, params: params)

        case "scanner.scan":
            guard let host else {
                reject(requestId: requestId, code: "HOST_UNAVAILABLE", message: "扫码容器暂不可用")
                return
            }
            host.nativeBridgeRequestQRScan { [weak self] result in
                switch result {
                case .success(let text):
                    self?.resolve(requestId: requestId, payload: ["text": text])
                case .failure(let error):
                    let nsErr = error as NSError
                    let code = nsErr.code == 499 ? "CANCELLED" : "SCANNER_ERROR"
                    self?.reject(requestId: requestId, code: code, message: error.localizedDescription)
                }
            }

        // MARK: Offline Cache
        case "offlineCache.status":
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let stats = KaiwuOfflineCache.shared.status()
                self?.resolve(requestId: requestId, payload: stats)
            }

        case "offlineCache.clear":
            let includeWebKit = (params["includeWebKitCache"] as? Bool) ?? true
            KaiwuOfflineCache.shared.clear(includeWebKitCache: includeWebKit) { [weak self] payload in
                self?.resolve(requestId: requestId, payload: payload)
            }

        default:
            reject(requestId: requestId, code: "UNSUPPORTED_METHOD", message: "未实现的桥接方法：\(method)")
        }
    }

    // MARK: - Haptics Handlers

    private func handleHapticsImpact(requestId: String, params: [String: Any]) {
        let styleRaw = (params["style"] as? String)?.lowercased() ?? "medium"
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        switch styleRaw {
        case "light": style = .light
        case "medium": style = .medium
        case "heavy": style = .heavy
        case "soft": style = .soft
        case "rigid": style = .rigid
        default: style = .medium
        }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        if let intensity = Self.parseDouble(params["intensity"]), intensity.isFinite {
            generator.impactOccurred(intensity: CGFloat(min(max(intensity, 0.0), 1.0)))
        } else {
            generator.impactOccurred()
        }
        resolve(requestId: requestId, payload: ["ok": true, "style": styleRaw])
    }

    private func handleHapticsNotification(requestId: String, params: [String: Any]) {
        let typeRaw = (params["type"] as? String)?.lowercased() ?? "success"
        let feedbackType: UINotificationFeedbackGenerator.FeedbackType
        switch typeRaw {
        case "success": feedbackType = .success
        case "warning": feedbackType = .warning
        case "error": feedbackType = .error
        default: feedbackType = .success
        }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(feedbackType)
        resolve(requestId: requestId, payload: ["ok": true, "type": typeRaw])
    }

    private func handleHapticsSelection(requestId: String) {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
        resolve(requestId: requestId, payload: ["ok": true])
    }

    // MARK: - File Save & Share Handlers

    private func handleSaveBlob(requestId: String, params: [String: Any]) {
        guard let rawBase64 = params["base64"] as? String, !rawBase64.isEmpty else {
            reject(requestId: requestId, code: "INVALID_PARAMS", message: "file.saveBlob 需要提供非空 base64 数据")
            return
        }
        let rawFilename = (params["filename"] as? String) ?? "kaiwu-export.bin"
        let mimeType = (params["mimeType"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = ((params["mode"] as? String)?.lowercased() == "files") ? "files" : "share"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            guard let data = Self.decodeBase64Payload(rawBase64), !data.isEmpty else {
                self.reject(requestId: requestId, code: "INVALID_BASE64", message: "base64 数据解码失败")
                return
            }
            guard data.count <= Self.maxBlobDecodeBytes else {
                self.reject(requestId: requestId, code: "PAYLOAD_TOO_LARGE", message: "文件体积超出单次保存上限（100MB）")
                return
            }

            var safeName = KaiwuSharedInboxStore.sanitizedFilename(rawFilename, fallback: "kaiwu-export.bin")
            if (safeName as NSString).pathExtension.isEmpty,
               let mimeType,
               let utType = UTType(mimeType: mimeType),
               let ext = utType.preferredFilenameExtension {
                safeName += ".\(ext)"
            }

            let exportDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("KaiwuExports", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true, attributes: nil)
                let fileURL = exportDir.appendingPathComponent(safeName, isDirectory: false)
                try? FileManager.default.removeItem(at: fileURL)
                try data.write(to: fileURL, options: [.atomic])

                DispatchQueue.main.async { [weak self] in
                    guard let self, let host = self.host else {
                        self?.reject(requestId: requestId, code: "HOST_UNAVAILABLE", message: "当前页面无法弹出导出面板")
                        return
                    }

                    if mode == "files" {
                        let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
                        picker.delegate = self
                        self.activeExportMeta = (filename: safeName, sizeBytes: data.count)
                        self.activeExportCompletion = { [weak self] result in
                            self?.finish(requestId: requestId, result: result)
                        }
                        let presented = host.nativeBridgePresent(picker, animated: true) { [weak self] in
                            self?.activeExportCompletion = nil
                            self?.activeExportMeta = nil
                            self?.reject(requestId: requestId, code: "PRESENT_BUSY", message: "当前已有弹窗正在展示，请稍后重试")
                        }
                        if !presented {
                            self.activeExportCompletion = nil
                            self.activeExportMeta = nil
                        }
                    } else {
                        let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
                        activity.completionWithItemsHandler = { [weak self] activityType, completed, _, error in
                            if let error {
                                self?.reject(requestId: requestId, code: "SHARE_ERROR", message: error.localizedDescription)
                                return
                            }
                            self?.resolve(requestId: requestId, payload: [
                                "saved": completed,
                                "completed": completed,
                                "filename": safeName,
                                "sizeBytes": data.count,
                                "mode": "share",
                                "activityType": activityType?.rawValue ?? NSNull(),
                            ])
                        }
                        _ = host.nativeBridgePresent(activity, animated: true) { [weak self] in
                            self?.reject(requestId: requestId, code: "PRESENT_BUSY", message: "当前已有弹窗正在展示，请稍后重试")
                        }
                    }
                }
            } catch {
                self.reject(requestId: requestId, code: "IO_ERROR", message: "写入临时导出文件失败：\(error.localizedDescription)")
            }
        }
    }

    private func handleSharePresent(requestId: String, params: [String: Any]) {
        guard let host else {
            reject(requestId: requestId, code: "HOST_UNAVAILABLE", message: "当前页面无法弹出系统分享")
            return
        }

        var items: [Any] = []
        if let text = params["text"] as? String, !text.isEmpty {
            items.append(text)
        }
        if let urlStr = params["url"] as? String, let url = URL(string: urlStr) {
            items.append(url)
        }
        if let imgBase64 = params["imageBase64"] as? String,
           let imgData = Self.decodeBase64Payload(imgBase64),
           let image = UIImage(data: imgData) {
            items.append(image)
        }
        if let fileBase64 = params["base64"] as? String,
           let fileData = Self.decodeBase64Payload(fileBase64),
           !fileData.isEmpty {
            let safeName = KaiwuSharedInboxStore.sanitizedFilename(
                (params["filename"] as? String) ?? "kaiwu-share.bin",
                fallback: "kaiwu-share.bin"
            )
            let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("KaiwuExports", isDirectory: true)
            try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true, attributes: nil)
            let tempURL = exportDir.appendingPathComponent(safeName, isDirectory: false)
            try? fileData.write(to: tempURL, options: [.atomic])
            items.append(tempURL)
        }

        guard !items.isEmpty else {
            reject(requestId: requestId, code: "INVALID_PARAMS", message: "share.present 至少需要提供 text、url、imageBase64 或 base64 中的一项")
            return
        }

        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let title = params["title"] as? String, !title.isEmpty {
            activity.setValue(title, forKey: "subject")
        }
        activity.completionWithItemsHandler = { [weak self] activityType, completed, _, error in
            if let error {
                self?.reject(requestId: requestId, code: "SHARE_ERROR", message: error.localizedDescription)
                return
            }
            self?.resolve(requestId: requestId, payload: [
                "completed": completed,
                "activityType": activityType?.rawValue ?? NSNull(),
            ])
        }
        _ = host.nativeBridgePresent(activity, animated: true) { [weak self] in
            self?.reject(requestId: requestId, code: "PRESENT_BUSY", message: "当前已有弹窗正在展示，请稍后重试")
        }
    }

    // MARK: - UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let completion = activeExportCompletion
        let meta = activeExportMeta
        activeExportCompletion = nil
        activeExportMeta = nil
        completion?(.success([
            "saved": true,
            "completed": true,
            "filename": meta?.filename ?? (urls.first?.lastPathComponent ?? ""),
            "sizeBytes": meta?.sizeBytes ?? 0,
            "mode": "files",
            "destination": urls.first?.lastPathComponent ?? "",
        ]))
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let completion = activeExportCompletion
        let meta = activeExportMeta
        activeExportCompletion = nil
        activeExportMeta = nil
        completion?(.success([
            "saved": false,
            "completed": false,
            "cancelled": true,
            "filename": meta?.filename ?? "",
            "sizeBytes": meta?.sizeBytes ?? 0,
            "mode": "files",
        ]))
    }

    // MARK: - Clipboard Image Handlers

    private func handleClipboardReadImage(requestId: String) {
        guard let image = UIPasteboard.general.image else {
            resolve(requestId: requestId, payload: [
                "hasImage": false,
                "mimeType": "image/png",
                "base64": NSNull(),
                "width": 0,
                "height": 0,
            ])
            return
        }
        let width = Int(image.size.width * image.scale)
        let height = Int(image.size.height * image.scale)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let pngData = image.pngData() else {
                self?.reject(requestId: requestId, code: "ENCODE_ERROR", message: "剪贴板图片编码 PNG 失败")
                return
            }
            self?.resolve(requestId: requestId, payload: [
                "hasImage": true,
                "mimeType": "image/png",
                "base64": pngData.base64EncodedString(),
                "width": width,
                "height": height,
                "sizeBytes": pngData.count,
            ])
        }
    }

    private func handleClipboardWriteImage(requestId: String, params: [String: Any]) {
        guard let rawBase64 = params["base64"] as? String, !rawBase64.isEmpty else {
            reject(requestId: requestId, code: "INVALID_PARAMS", message: "clipboard.writeImage 需要提供 base64 图片数据")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = Self.decodeBase64Payload(rawBase64),
                  let image = UIImage(data: data) else {
                self?.reject(requestId: requestId, code: "INVALID_IMAGE", message: "无法解析 base64 图片数据")
                return
            }
            let width = Int(image.size.width * image.scale)
            let height = Int(image.size.height * image.scale)
            DispatchQueue.main.async { [weak self] in
                UIPasteboard.general.image = image
                self?.resolve(requestId: requestId, payload: [
                    "written": true,
                    "width": width,
                    "height": height,
                ])
            }
        }
    }

    // MARK: - Promise Resolution

    private func finish(requestId: String, result: Result<[String: Any], Error>) {
        switch result {
        case .success(let payload):
            resolve(requestId: requestId, payload: payload)
        case .failure(let error):
            let nsErr = error as NSError
            reject(requestId: requestId, code: "ERR_\(nsErr.code)", message: error.localizedDescription)
        }
    }

    private func resolve(requestId: String, payload: [String: Any]) {
        sendCallback(requestId: requestId, ok: true, payload: payload)
    }

    private func reject(requestId: String, code: String, message: String) {
        sendCallback(requestId: requestId, ok: false, payload: [
            "code": code,
            "message": message,
        ])
    }

    private func sendCallback(requestId: String, ok: Bool, payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            guard let webView = self?.webView else { return }
            let idJSON = Self.encodeJSONLiteral(requestId)
            let payloadJSON = Self.encodeJSONLiteral(payload)
            let okLiteral = ok ? "true" : "false"
            let js = "window.__KAIWU_NATIVE_RESOLVE__ && window.__KAIWU_NATIVE_RESOLVE__(\(idJSON), \(okLiteral), \(payloadJSON));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    // MARK: - Utilities

    private static func decodeBase64Payload(_ raw: String) -> Data? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pureBase64: String
        if let commaIdx = trimmed.firstIndex(of: ","), trimmed.hasPrefix("data:") {
            pureBase64 = String(trimmed[trimmed.index(after: commaIdx)...])
        } else {
            pureBase64 = trimmed
        }
        return Data(base64Encoded: pureBase64, options: [.ignoreUnknownCharacters])
    }

    private static func encodeJSONLiteral(_ value: Any) -> String {
        if let str = value as? String {
            if let data = try? JSONSerialization.data(withJSONObject: [str], options: []),
               let arrStr = String(data: data, encoding: .utf8),
               arrStr.count >= 2 {
                let inner = String(arrStr.dropFirst().dropLast())
                return sanitizeLineSeparators(inner)
            }
            return "\"\""
        }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: []),
           let str = String(data: data, encoding: .utf8) {
            return sanitizeLineSeparators(str)
        }
        return "null"
    }

    private static func sanitizeLineSeparators(_ json: String) -> String {
        json
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    private static func parseInt(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func parseDouble(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }
}
