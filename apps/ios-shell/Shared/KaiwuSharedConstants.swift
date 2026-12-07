// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation

/// 主 App 与 Share Extension / Widget Extension 共享常量定义。
enum KaiwuAppGroup {
    static let identifier = "group.com.wujilabs.kaiwu"
    static let sharedInboxDirectoryName = "SharedInbox"
    static let attachmentsDirectoryName = "attachments"
    static let snapshotDefaultsKey = "kaiwu_workspace_snapshot_v1"
    static let maxSingleAttachmentBytes = 50 * 1024 * 1024
    static let inlineBase64LimitBytes = 8 * 1024 * 1024

    static func containerURL() -> (url: URL, isAppGroup: Bool) {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return (groupURL, true)
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return (fallback.appendingPathComponent("KaiwuAppGroupFallback", isDirectory: true), false)
    }

    static func sharedDefaults() -> UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }
}

/// 跨进程与系统入口统一深链常量。
enum KaiwuDeepLink {
    static let scheme = "kaiwu"
    static let shareInbox = URL(string: "kaiwu://share-inbox")!
    static let voiceDispatch = URL(string: "kaiwu://voice")!
    static let pendingApprovals = URL(string: "kaiwu://approvals")!
    static let openWorkspace = URL(string: "kaiwu://open")!
}

/// 系统分享附件元信息。
struct KaiwuSharedAttachment: Codable, Hashable {
    let id: String
    let filename: String
    let relativePath: String
    let mimeType: String
    let uti: String
    let sizeBytes: Int
}

/// 写入 App Group `SharedInbox/` 的单条分享负载。
struct KaiwuSharedInboxItem: Codable, Hashable {
    let id: String
    let createdAtEpochMs: Int64
    let text: String?
    let url: String?
    let note: String?
    let attachments: [KaiwuSharedAttachment]
}

/// App Group 共享收件箱读写器（线程安全、原子落盘）。
final class KaiwuSharedInboxStore {
    static let shared = KaiwuSharedInboxStore()

    private let lock = NSLock()
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return enc
    }()
    private let decoder = JSONDecoder()

    private init() {}

    func inboxDirectoryURL() throws -> (url: URL, isAppGroup: Bool) {
        let base = KaiwuAppGroup.containerURL()
        let dir = base.url.appendingPathComponent(KaiwuAppGroup.sharedInboxDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return (dir, base.isAppGroup)
    }

    func attachmentsDirectoryURL() throws -> URL {
        let inbox = try inboxDirectoryURL().url
        let dir = inbox.appendingPathComponent(KaiwuAppGroup.attachmentsDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir
    }

    /// 净化文件名，防止路径穿越和非法字符。
    static func sanitizedFilename(_ raw: String, fallback: String = "shared-file.bin") -> String {
        let baseName = (raw as NSString).lastPathComponent
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let cleaned = baseName.unicodeScalars.map { scalar -> Character in
            if allowed.contains(scalar) {
                return Character(scalar)
            }
            return "_"
        }
        let result = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        if result.isEmpty {
            return fallback
        }
        return String(result.prefix(120))
    }

    /// 将二进制附件安全写入 `SharedInbox/attachments/`。
    func storeAttachmentData(
        _ data: Data,
        filename: String,
        mimeType: String,
        uti: String
    ) throws -> KaiwuSharedAttachment {
        guard data.count <= KaiwuAppGroup.maxSingleAttachmentBytes else {
            throw NSError(
                domain: "com.wujilabs.kaiwu.share",
                code: 413,
                userInfo: [NSLocalizedDescriptionKey: "单个分享文件不能超过 50MB"]
            )
        }
        lock.lock()
        defer { lock.unlock() }

        let attachDir = try attachmentsDirectoryURL()
        let id = UUID().uuidString.lowercased()
        let safeName = Self.sanitizedFilename(filename, fallback: "attachment-\(id.prefix(8)).bin")
        let storedName = "\(id)-\(safeName)"
        let targetURL = attachDir.appendingPathComponent(storedName, isDirectory: false)
        try data.write(to: targetURL, options: [.atomic])

        let relativePath = "\(KaiwuAppGroup.attachmentsDirectoryName)/\(storedName)"
        return KaiwuSharedAttachment(
            id: id,
            filename: safeName,
            relativePath: relativePath,
            mimeType: mimeType,
            uti: uti,
            sizeBytes: data.count
        )
    }

    /// 原子写入一条收件箱 JSON 记录。
    @discardableResult
    func enqueue(_ item: KaiwuSharedInboxItem) throws -> URL {
        lock.lock()
        defer { lock.unlock() }

        let inboxDir = try inboxDirectoryURL().url
        let filename = "\(item.createdAtEpochMs)-\(item.id).json"
        let fileURL = inboxDir.appendingPathComponent(filename, isDirectory: false)
        let data = try encoder.encode(item)
        try data.write(to: fileURL, options: [.atomic])
        return fileURL
    }

    /// 返回当前未消费分享条目数。
    func pendingCount() -> Int {
        lock.lock()
        defer { lock.unlock() }

        guard let inboxDir = try? inboxDirectoryURL().url,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: inboxDir,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return 0
        }
        return files.filter { $0.pathExtension.lowercased() == "json" }.count
    }

    /// 消费全部待处理分享条目，转为适合通过 Native Bridge 派发给 Web 的字典数组。
    func consumeAll(
        clear: Bool = true,
        inlineBase64LimitBytes: Int = KaiwuAppGroup.inlineBase64LimitBytes
    ) -> [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }

        guard let inboxDir = try? inboxDirectoryURL().url,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: inboxDir,
                  includingPropertiesForKeys: [.creationDateKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        let jsonFiles = files
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        var results: [[String: Any]] = []
        for fileURL in jsonFiles {
            guard let raw = try? Data(contentsOf: fileURL),
                  let item = try? decoder.decode(KaiwuSharedInboxItem.self, from: raw) else {
                if clear {
                    try? FileManager.default.removeItem(at: fileURL)
                }
                continue
            }

            var attachmentDicts: [[String: Any]] = []
            for attachment in item.attachments {
                let attachmentURL = inboxDir.appendingPathComponent(attachment.relativePath, isDirectory: false)
                var dict: [String: Any] = [
                    "id": attachment.id,
                    "filename": attachment.filename,
                    "mimeType": attachment.mimeType,
                    "uti": attachment.uti,
                    "sizeBytes": attachment.sizeBytes,
                ]
                if attachment.sizeBytes <= inlineBase64LimitBytes,
                   let fileData = try? Data(contentsOf: attachmentURL) {
                    dict["base64"] = fileData.base64EncodedString()
                } else {
                    dict["omittedReason"] = "exceeds_inline_limit"
                }
                attachmentDicts.append(dict)
                if clear {
                    try? FileManager.default.removeItem(at: attachmentURL)
                }
            }

            var entry: [String: Any] = [
                "id": item.id,
                "createdAt": item.createdAtEpochMs,
                "attachments": attachmentDicts,
            ]
            if let text = item.text, !text.isEmpty { entry["text"] = text }
            if let url = item.url, !url.isEmpty { entry["url"] = url }
            if let note = item.note, !note.isEmpty { entry["note"] = note }

            results.append(entry)
            if clear {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }

        return results
    }
}

/// 供桌面小组件与锁屏快捷小组件读取的轻量工作台状态快照。
struct KaiwuWorkspaceSnapshot: Codable, Hashable {
    var taskTitle: String
    var taskSubtitle: String
    var status: String
    var progress: Double?
    var activeSubagents: Int
    var pendingApprovals: Int
    var updatedAtEpochMs: Int64

    static var placeholder: KaiwuWorkspaceSnapshot {
        KaiwuWorkspaceSnapshot(
            taskTitle: "无极开物工作台",
            taskSubtitle: "轻点快速发起语音派活或查看进展",
            status: "idle",
            progress: nil,
            activeSubagents: 0,
            pendingApprovals: 0,
            updatedAtEpochMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }
}

enum KaiwuSharedSnapshotStore {
    static func save(_ snapshot: KaiwuWorkspaceSnapshot) {
        let defaults = KaiwuAppGroup.sharedDefaults()
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: KaiwuAppGroup.snapshotDefaultsKey)
        }
    }

    static func load() -> KaiwuWorkspaceSnapshot {
        let defaults = KaiwuAppGroup.sharedDefaults()
        guard let data = defaults.data(forKey: KaiwuAppGroup.snapshotDefaultsKey),
              let snapshot = try? JSONDecoder().decode(KaiwuWorkspaceSnapshot.self, from: data) else {
            return .placeholder
        }
        return snapshot
    }
}
