// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import UniformTypeIdentifiers
import WebKit

/// 双层离线静态包加速与自定义 scheme（`kaiwu-asset://`）拦截器：
/// 1) 全局共享 128MB 磁盘 + 32MB 内存 URLCache；
/// 2) 版本化本地静态包目录（Application Support/KaiwuStaticBundle/<version>/）与内置离线降级页。
final class KaiwuOfflineCache: NSObject, WKURLSchemeHandler {
    static let shared = KaiwuOfflineCache()

    static let scheme = "kaiwu-asset"
    static let memoryCapacityBytes = 32 * 1024 * 1024
    static let diskCapacityBytes = 128 * 1024 * 1024
    static let defaultBundleVersion = "0.4.0"

    private let lock = NSLock()
    private var stoppedTasks: Set<ObjectIdentifier> = []
    private var currentBundleVersion: String = defaultBundleVersion

    private override init() {
        super.init()
        ensureVersionedBundleDirectory()
    }

    /// 配置全局 URLCache（32MB 内存 + 128MB 磁盘），建议在 App 启动首帧调用。
    static func configureSharedURLCache() {
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let urlCacheDir = cachesDir.appendingPathComponent("KaiwuURLCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: urlCacheDir, withIntermediateDirectories: true, attributes: nil)

        let cache = URLCache(
            memoryCapacity: memoryCapacityBytes,
            diskCapacity: diskCapacityBytes,
            directory: urlCacheDir
        )
        URLCache.shared = cache
    }

    // MARK: - Versioned Local Static Bundle Directory

    private func staticBundleRootURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("KaiwuStaticBundle", isDirectory: true)
    }

    func activeBundleDirectoryURL() -> URL {
        lock.lock()
        let version = currentBundleVersion
        lock.unlock()
        return staticBundleRootURL().appendingPathComponent(version, isDirectory: true)
    }

    @discardableResult
    private func ensureVersionedBundleDirectory() -> URL {
        let dir = activeBundleDirectoryURL()
        let cacheSubdir = dir.appendingPathComponent("cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheSubdir, withIntermediateDirectories: true, attributes: nil)

        let manifestURL = dir.appendingPathComponent("manifest.json", isDirectory: false)
        if !FileManager.default.fileExists(atPath: manifestURL.path) {
            let manifest: [String: Any] = [
                "version": currentBundleVersion,
                "createdAt": ISO8601DateFormatter().string(from: Date()),
                "scheme": Self.scheme,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]) {
                try? data.write(to: manifestURL, options: [.atomic])
            }
        }
        return dir
    }

    /// 写入版本化磁盘资产（可用于静态资源增量预热）。
    func storeAsset(relativePath: String, data: Data) throws {
        guard let cleanPath = sanitizeRelativePath(relativePath) else {
            throw NSError(
                domain: "com.wujilabs.kaiwu.offlineCache",
                code: 400,
                userInfo: [NSLocalizedDescriptionKey: "非法的缓存资产路径"]
            )
        }
        let target = ensureVersionedBundleDirectory().appendingPathComponent(cleanPath, isDirectory: false)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
        try data.write(to: target, options: [.atomic])
    }

    // MARK: - Cache Status & Clear

    func status() -> [String: Any] {
        let urlCache = URLCache.shared
        let bundleDir = ensureVersionedBundleDirectory()
        let (staticBytes, fileCount) = computeDirectoryStats(at: bundleDir)

        lock.lock()
        let version = currentBundleVersion
        lock.unlock()

        return [
            "scheme": Self.scheme,
            "bundleVersion": version,
            "urlCacheMemoryUsageBytes": urlCache.currentMemoryUsage,
            "urlCacheMemoryCapacityBytes": urlCache.memoryCapacity,
            "urlCacheDiskUsageBytes": urlCache.currentDiskUsage,
            "urlCacheDiskCapacityBytes": urlCache.diskCapacity,
            "staticBundleBytes": staticBytes,
            "cachedAssetCount": fileCount,
            "totalDiskUsageBytes": Int64(urlCache.currentDiskUsage) + staticBytes,
        ]
    }

    func clear(includeWebKitCache: Bool = true, completion: @escaping ([String: Any]) -> Void) {
        let before = status()
        URLCache.shared.removeAllCachedResponses()

        let root = staticBundleRootURL()
        try? FileManager.default.removeItem(at: root)
        ensureVersionedBundleDirectory()

        let finish: () -> Void = { [weak self] in
            let after = self?.status() ?? [:]
            DispatchQueue.main.async {
                completion([
                    "cleared": true,
                    "before": before,
                    "after": after,
                ])
            }
        }

        if includeWebKitCache {
            // 仅清理 WebKit 磁盘/内存缓存与离线应用缓存，不清除 Cookies / LocalStorage，避免误踢登录态。
            let cacheTypes: Set<String> = [
                WKWebsiteDataTypeDiskCache,
                WKWebsiteDataTypeMemoryCache,
                WKWebsiteDataTypeOfflineWebApplicationCache,
                WKWebsiteDataTypeFetchCache,
            ]
            DispatchQueue.main.async {
                WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) {
                    finish()
                }
            }
        } else {
            finish()
        }
    }

    // MARK: - WKURLSchemeHandler

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let taskKey = ObjectIdentifier(urlSchemeTask as AnyObject)
        guard let url = urlSchemeTask.request.url else {
            completeTaskWithError(urlSchemeTask, taskKey: taskKey, statusCode: 400, message: "无效的资源请求地址")
            return
        }

        let host = (url.host ?? "").lowercased()
        let rawPath = url.path

        if host == "offline" || rawPath == "/offline" || rawPath == "/offline.html" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let target = comps?.queryItems?.first(where: { $0.name == "target" })?.value
            let reason = comps?.queryItems?.first(where: { $0.name == "reason" })?.value
            let html = Self.buildOfflineHTML(targetURL: target, reason: reason)
            let data = Data(html.utf8)
            deliverResponse(
                urlSchemeTask,
                taskKey: taskKey,
                url: url,
                statusCode: 200,
                mimeType: "text/html; charset=utf-8",
                cacheControl: "no-store",
                data: data
            )
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let lookupPath: String
            if host == "cache" {
                lookupPath = "cache/" + rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            } else {
                lookupPath = rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }

            if let asset = self.resolveAsset(relativePath: lookupPath) {
                self.deliverResponse(
                    urlSchemeTask,
                    taskKey: taskKey,
                    url: url,
                    statusCode: 200,
                    mimeType: asset.mimeType,
                    cacheControl: "public, max-age=31536000, immutable",
                    data: asset.data
                )
            } else {
                let notFoundPayload: [String: String] = ["error": "asset_not_found", "path": lookupPath]
                let notFoundBody = (try? JSONSerialization.data(withJSONObject: notFoundPayload, options: []))
                    ?? Data("{\"error\":\"asset_not_found\"}".utf8)
                self.deliverResponse(
                    urlSchemeTask,
                    taskKey: taskKey,
                    url: url,
                    statusCode: 404,
                    mimeType: "application/json; charset=utf-8",
                    cacheControl: "no-store",
                    data: notFoundBody
                )
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let taskKey = ObjectIdentifier(urlSchemeTask as AnyObject)
        lock.lock()
        stoppedTasks.insert(taskKey)
        lock.unlock()
    }

    private func isTaskStopped(_ taskKey: ObjectIdentifier) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stoppedTasks.contains(taskKey)
    }

    private func clearStoppedFlag(_ taskKey: ObjectIdentifier) {
        lock.lock()
        stoppedTasks.remove(taskKey)
        lock.unlock()
    }

    private func deliverResponse(
        _ task: WKURLSchemeTask,
        taskKey: ObjectIdentifier,
        url: URL,
        statusCode: Int,
        mimeType: String,
        cacheControl: String,
        data: Data
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.isTaskStopped(taskKey) {
                self.clearStoppedFlag(taskKey)
                return
            }
            let headers: [String: String] = [
                "Content-Type": mimeType,
                "Content-Length": String(data.count),
                "Cache-Control": cacheControl,
                "Access-Control-Allow-Origin": "*",
            ]
            if let response = HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            ) {
                task.didReceive(response)
                task.didReceive(data)
                task.didFinish()
            } else {
                task.didFailWithError(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotParseResponse))
            }
            self.clearStoppedFlag(taskKey)
        }
    }

    private func completeTaskWithError(
        _ task: WKURLSchemeTask,
        taskKey: ObjectIdentifier,
        statusCode: Int,
        message: String
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.isTaskStopped(taskKey) {
                self.clearStoppedFlag(taskKey)
                return
            }
            let err = NSError(
                domain: "com.wujilabs.kaiwu.offlineCache",
                code: statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
            task.didFailWithError(err)
            self.clearStoppedFlag(taskKey)
        }
    }

    // MARK: - Asset Lookup

    private func resolveAsset(relativePath: String) -> (data: Data, mimeType: String)? {
        guard let cleanPath = sanitizeRelativePath(relativePath) else { return nil }

        // 1. 优先命中磁盘版本化静态包目录
        let diskURL = activeBundleDirectoryURL().appendingPathComponent(cleanPath, isDirectory: false)
        if FileManager.default.fileExists(atPath: diskURL.path),
           let data = try? Data(contentsOf: diskURL) {
            return (data, Self.mimeType(forPathExtension: diskURL.pathExtension))
        }

        // 2. 回退查找 App Bundle 预置静态资源（Resources/WebBundle/...）
        if let bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("WebBundle", isDirectory: true) {
            let bundledURL = bundleRoot.appendingPathComponent(cleanPath, isDirectory: false)
            if FileManager.default.fileExists(atPath: bundledURL.path),
               let data = try? Data(contentsOf: bundledURL) {
                return (data, Self.mimeType(forPathExtension: bundledURL.pathExtension))
            }
        }

        return nil
    }

    private func sanitizeRelativePath(_ raw: String) -> String? {
        let components = raw
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !components.isEmpty else { return nil }
        for comp in components {
            if comp == "." || comp == ".." || comp.contains("\\") || comp.contains("\0") {
                return nil
            }
        }
        return components.joined(separator: "/")
    }

    private func computeDirectoryStats(at url: URL) -> (bytes: Int64, fileCount: Int) {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }
        var totalBytes: Int64 = 0
        var count = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            if fileURL.lastPathComponent == "manifest.json" {
                continue
            }
            totalBytes += Int64(values.fileSize ?? 0)
            count += 1
        }
        return (totalBytes, count)
    }

    private static func mimeType(forPathExtension ext: String) -> String {
        let lower = ext.lowercased()
        switch lower {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "wasm": return "application/wasm"
        default:
            if let utType = UTType(filenameExtension: lower),
               let mime = utType.preferredMIMEType {
                return mime
            }
            return "application/octet-stream"
        }
    }

    // MARK: - Offline Fallback HTML

    /// 生成离线降级页面 URL（`kaiwu-asset://offline?target=...&reason=...`）。
    static func offlineFallbackURL(targetURL: String?, reason: String?) -> URL {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "offline"
        var items: [URLQueryItem] = []
        if let targetURL, !targetURL.isEmpty {
            items.append(URLQueryItem(name: "target", value: targetURL))
        }
        if let reason, !reason.isEmpty {
            items.append(URLQueryItem(name: "reason", value: reason))
        }
        if !items.isEmpty {
            comps.queryItems = items
        }
        return comps.url ?? URL(string: "\(scheme)://offline")!
    }

    /// 精美中文离线降级 HTML（与开物曜石黑 + 余烬橙视觉体系同源，支持一键重试、切换主机与扫码接入）。
    static func buildOfflineHTML(targetURL: String?, reason: String?) -> String {
        let escapedTarget = escapeHTML(targetURL ?? "https://kaiwu.wujilabs.cn/")
        let escapedReason = escapeHTML(reason ?? "当前网络不可用或目标工作台服务暂未响应，请检查网络连接或切换工作台主机。")
        let jsTarget = escapeJSString(targetURL ?? "https://kaiwu.wujilabs.cn/")
        return """
        <!DOCTYPE html>
        <html lang="zh-Hans">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
          <meta name="color-scheme" content="dark" />
          <title>无极开物 · 离线恢复</title>
          <style>
            :root {
              color-scheme: dark;
              --bg: #050507;
              --surface: #13141a;
              --surface-2: rgba(255, 255, 255, 0.05);
              --border: rgba(255, 255, 255, 0.11);
              --ink: #f5f6f9;
              --muted: rgba(245, 246, 249, 0.58);
              --ember: #ff5a26;
              --ember-soft: rgba(255, 90, 38, 0.16);
            }
            * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
            html, body {
              margin: 0;
              padding: 0;
              width: 100%;
              min-height: 100%;
              background: radial-gradient(circle at 50% 18%, rgba(255, 90, 38, 0.12), transparent 52%), var(--bg);
              color: var(--ink);
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
            }
            body {
              display: flex;
              align-items: center;
              justify-content: center;
              padding: calc(env(safe-area-inset-top) + 28px) 22px calc(env(safe-area-inset-bottom) + 28px);
            }
            .card {
              width: 100%;
              max-width: 390px;
              background: linear-gradient(180deg, rgba(25, 27, 35, 0.96), rgba(15, 16, 22, 0.98));
              border: 1px solid var(--border);
              border-radius: 24px;
              padding: 28px 22px 24px;
              box-shadow: 0 24px 64px rgba(0, 0, 0, 0.55);
              text-align: center;
            }
            .badge {
              width: 64px;
              height: 64px;
              margin: 0 auto 18px;
              border-radius: 18px;
              background: var(--surface);
              border: 1px solid rgba(255, 255, 255, 0.14);
              display: flex;
              align-items: center;
              justify-content: center;
              box-shadow: 0 10px 26px rgba(255, 90, 38, 0.18);
            }
            .status-pill {
              display: inline-flex;
              align-items: center;
              gap: 6px;
              padding: 5px 11px;
              border-radius: 999px;
              background: var(--ember-soft);
              border: 1px solid rgba(255, 90, 38, 0.34);
              color: #ff9c7a;
              font-size: 12px;
              font-weight: 600;
              margin-bottom: 14px;
            }
            .dot {
              width: 7px;
              height: 7px;
              border-radius: 50%;
              background: var(--ember);
            }
            h1 {
              margin: 0 0 10px;
              font-size: 21px;
              font-weight: 650;
              letter-spacing: -0.01em;
            }
            p.desc {
              margin: 0 0 18px;
              font-size: 13.5px;
              line-height: 1.58;
              color: var(--muted);
              word-break: break-word;
            }
            .endpoint {
              margin: 0 0 22px;
              padding: 10px 12px;
              border-radius: 12px;
              background: rgba(0, 0, 0, 0.34);
              border: 1px solid rgba(255, 255, 255, 0.08);
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 12px;
              color: rgba(245, 246, 249, 0.78);
              overflow: hidden;
              text-overflow: ellipsis;
              white-space: nowrap;
            }
            .actions {
              display: flex;
              flex-direction: column;
              gap: 10px;
            }
            button {
              width: 100%;
              height: 48px;
              border-radius: 14px;
              font-size: 15px;
              font-weight: 600;
              cursor: pointer;
              border: 1px solid transparent;
              transition: transform 0.12s ease, opacity 0.15s ease;
            }
            button:active { transform: scale(0.985); opacity: 0.9; }
            .btn-primary {
              background: #f5f6f9;
              color: #090a0e;
            }
            .btn-secondary {
              background: var(--surface-2);
              color: var(--ink);
              border-color: var(--border);
            }
            .btn-subtle {
              background: transparent;
              color: var(--muted);
              border-color: rgba(255, 255, 255, 0.09);
            }
            .footer {
              margin-top: 18px;
              font-size: 11.5px;
              color: rgba(245, 246, 249, 0.36);
            }
          </style>
        </head>
        <body>
          <main class="card">
            <div class="badge" aria-hidden="true">
              <svg width="34" height="34" viewBox="60 60 392 392" fill="none">
                <defs>
                  <linearGradient id="kwStem" x1="90" y1="92" x2="183" y2="420" gradientUnits="userSpaceOnUse">
                    <stop offset="0" stop-color="#f5f9fc"/>
                    <stop offset="0.55" stop-color="#ccd6e0"/>
                    <stop offset="1" stop-color="#8c99a8"/>
                  </linearGradient>
                  <linearGradient id="kwArm" x1="413" y1="92" x2="211" y2="243" gradientUnits="userSpaceOnUse">
                    <stop offset="0" stop-color="#ffffff"/>
                    <stop offset="1" stop-color="#c7d1db"/>
                  </linearGradient>
                  <linearGradient id="kwLeg" x1="205" y1="198" x2="424" y2="420" gradientUnits="userSpaceOnUse">
                    <stop offset="0" stop-color="#e0e8ed"/>
                    <stop offset="1" stop-color="#adbac7"/>
                  </linearGradient>
                </defs>
                <path d="M90 92H183V420H90Z" fill="url(#kwStem)"/>
                <path d="M311 92H413L262 243L211 192Z" fill="url(#kwArm)"/>
                <path d="M211 192L262 243L424 420H304L183 300V220Z" fill="url(#kwLeg)"/>
                <circle cx="214" cy="298" r="37" fill="#13141a"/>
              </svg>
            </div>
            <div class="status-pill"><span class="dot"></span>离线降级保护</div>
            <h1>暂时无法连接工作台</h1>
            <p class="desc">\(escapedReason)</p>
            <div class="endpoint" title="\(escapedTarget)">\(escapedTarget)</div>
            <div class="actions">
              <button class="btn-primary" type="button" onclick="kaiwuRetry()">立即重试连接</button>
              <button class="btn-secondary" type="button" onclick="kaiwuSwitchHost()">切换主机 / 粘贴通行钥匙</button>
              <button class="btn-secondary" type="button" onclick="kaiwuScan()">扫一扫接入工作台</button>
              <button class="btn-subtle" type="button" onclick="kaiwuSettings()">关于与合规设置</button>
            </div>
            <div class="footer">无极开物 · 离线静态缓存守护已就绪</div>
          </main>
          <script>
            var __target = '\(jsTarget)';
            function kaiwuHaptic() {
              if (window.__KAIWU_NATIVE__ && typeof window.__KAIWU_NATIVE__.invoke === 'function') {
                window.__KAIWU_NATIVE__.invoke('haptics.impact', { style: 'light' }).catch(function(){});
              }
            }
            function kaiwuRetry() {
              kaiwuHaptic();
              window.location.href = __target;
            }
            function kaiwuSwitchHost() {
              kaiwuHaptic();
              if (window.__KAIWU_NATIVE__ && typeof window.__KAIWU_NATIVE__.openConnectionSheet === 'function') {
                window.__KAIWU_NATIVE__.openConnectionSheet();
              }
            }
            function kaiwuScan() {
              kaiwuHaptic();
              if (window.__KAIWU_NATIVE__ && typeof window.__KAIWU_NATIVE__.openScanner === 'function') {
                window.__KAIWU_NATIVE__.openScanner();
              }
            }
            function kaiwuSettings() {
              kaiwuHaptic();
              if (window.__KAIWU_NATIVE__ && typeof window.__KAIWU_NATIVE__.openSettings === 'function') {
                window.__KAIWU_NATIVE__.openSettings();
              }
            }
          </script>
        </body>
        </html>
        """
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func escapeJSString(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "<", with: "\\u003C")
    }
}
