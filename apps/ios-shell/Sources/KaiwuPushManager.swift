// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import UIKit
import UserNotifications

/// 统一管理 APNs 注册、Device Token 派发、通知角标、本地通知与审批快捷操作响应。
final class KaiwuPushManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = KaiwuPushManager()

    static let approvalCategoryId = "approval"
    static let allowOnceActionId = "allow_once"
    static let denyActionId = "deny"
    static let openActionId = "open"

    private let lock = NSLock()
    private var cachedDeviceToken: String?
    private var queuedEvents: [(type: String, payload: [String: Any])] = []

    var onEvent: ((_ type: String, _ payload: [String: Any]) -> Void)? {
        didSet {
            flushQueuedEventsIfPossible()
        }
    }

    private override init() {
        super.init()
    }

    /// 在 App 启动最早阶段安装通知代理并注册审批快捷操作分类。
    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerNotificationCategories(center: center)
    }

    private func registerNotificationCategories(center: UNUserNotificationCenter) {
        let allowOnce = UNNotificationAction(
            identifier: Self.allowOnceActionId,
            title: "允许一次",
            options: [.authenticationRequired]
        )
        let deny = UNNotificationAction(
            identifier: Self.denyActionId,
            title: "拒绝",
            options: [.destructive, .authenticationRequired]
        )
        let open = UNNotificationAction(
            identifier: Self.openActionId,
            title: "打开查看",
            options: [.foreground]
        )
        let approvalCategory = UNNotificationCategory(
            identifier: Self.approvalCategoryId,
            actions: [allowOnce, deny, open],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([approvalCategory])
    }

    // MARK: - Bridge Operations

    func register(completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let center = UNUserNotificationCenter.current()
        registerNotificationCategories(center: center)

        center.requestAuthorization(options: [.alert, .badge, .sound]) { [weak self] granted, error in
            if let error {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
                return
            }

            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }

            center.getNotificationSettings { settings in
                let statusString = Self.authorizationStatusString(settings.authorizationStatus)
                let token = self?.currentDeviceToken()
                var payload: [String: Any] = [
                    "granted": granted,
                    "authorizationStatus": statusString,
                ]
                if let token {
                    payload["deviceToken"] = token
                }
                DispatchQueue.main.async {
                    completion(.success(payload))
                }
            }
        }
    }

    func setBadge(count: Int, completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let safeCount = max(0, count)
        UNUserNotificationCenter.current().setBadgeCount(safeCount) { error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success(["badgeCount": safeCount]))
                }
            }
        }
    }

    func showLocal(params: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let center = UNUserNotificationCenter.current()
        registerNotificationCategories(center: center)

        let identifier = (params["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let notificationId = (identifier?.isEmpty == false) ? identifier! : UUID().uuidString.lowercased()

        let content = UNMutableNotificationContent()
        content.title = (params["title"] as? String) ?? "无极开物"
        if let subtitle = params["subtitle"] as? String, !subtitle.isEmpty {
            content.subtitle = subtitle
        }
        content.body = (params["body"] as? String) ?? ""

        let soundMode = (params["sound"] as? String)?.lowercased() ?? "default"
        if soundMode != "none" && soundMode != "silent" {
            content.sound = .default
        }

        if let badge = params["badge"] as? Int {
            content.badge = NSNumber(value: max(0, badge))
        } else if let badgeNum = params["badge"] as? NSNumber {
            content.badge = NSNumber(value: max(0, badgeNum.intValue))
        }

        if let category = (params["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !category.isEmpty {
            content.categoryIdentifier = category
        }

        if let threadId = (params["threadId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !threadId.isEmpty {
            content.threadIdentifier = threadId
        }

        if let userInfo = params["userInfo"] as? [String: Any] {
            content.userInfo = Self.sanitizeJSONDictionary(userInfo)
        }

        let delaySeconds: Double
        if let d = params["delaySeconds"] as? Double {
            delaySeconds = d
        } else if let n = params["delaySeconds"] as? NSNumber {
            delaySeconds = n.doubleValue
        } else {
            delaySeconds = 0
        }

        let trigger: UNNotificationTrigger? = delaySeconds > 0
            ? UNTimeIntervalNotificationTrigger(timeInterval: max(0.5, delaySeconds), repeats: false)
            : nil

        let request = UNNotificationRequest(identifier: notificationId, content: content, trigger: trigger)
        center.add(request) { error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success([
                        "scheduled": true,
                        "id": notificationId,
                        "category": content.categoryIdentifier,
                    ]))
                }
            }
        }
    }

    // MARK: - AppDelegate APNs Hooks

    func didRegisterForRemoteNotifications(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        lock.lock()
        cachedDeviceToken = hex
        lock.unlock()

        emitOrQueue(type: "push.token", payload: [
            "token": hex,
            "platform": "ios",
        ])
    }

    func didFailToRegisterForRemoteNotifications(error: Error) {
        emitOrQueue(type: "push.tokenError", payload: [
            "message": error.localizedDescription,
            "platform": "ios",
        ])
    }

    func didReceiveRemoteNotification(userInfo: [AnyHashable: Any]) {
        let sanitized = Self.sanitizeAnyHashableDictionary(userInfo)
        emitOrQueue(type: "push.remote", payload: [
            "userInfo": sanitized,
        ])
    }

    func currentDeviceToken() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return cachedDeviceToken
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionName: String
        switch response.actionIdentifier {
        case Self.allowOnceActionId:
            actionName = "allow_once"
        case Self.denyActionId:
            actionName = "deny"
        case Self.openActionId, UNNotificationDefaultActionIdentifier:
            actionName = "open"
        case UNNotificationDismissActionIdentifier:
            actionName = "dismiss"
        default:
            actionName = response.actionIdentifier
        }

        let req = response.notification.request
        let content = req.content
        let payload: [String: Any] = [
            "action": actionName,
            "notificationId": req.identifier,
            "category": content.categoryIdentifier,
            "title": content.title,
            "body": content.body,
            "userInfo": Self.sanitizeAnyHashableDictionary(content.userInfo),
        ]

        emitOrQueue(type: "push.action", payload: payload)
        completionHandler()
    }

    // MARK: - Event Queue & Helpers

    private func emitOrQueue(type: String, payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let handler = self.onEvent {
                handler(type, payload)
            } else {
                self.lock.lock()
                self.queuedEvents.append((type, payload))
                if self.queuedEvents.count > 32 {
                    self.queuedEvents.removeFirst(self.queuedEvents.count - 32)
                }
                self.lock.unlock()
            }
        }
    }

    private func flushQueuedEventsIfPossible() {
        guard let handler = onEvent else { return }
        lock.lock()
        let pending = queuedEvents
        queuedEvents.removeAll()
        let token = cachedDeviceToken
        lock.unlock()

        DispatchQueue.main.async {
            if let token {
                handler("push.token", ["token": token, "platform": "ios"])
            }
            for item in pending {
                handler(item.type, item.payload)
            }
        }
    }

    private static func authorizationStatusString(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "notDetermined"
        case .denied: return "denied"
        case .authorized: return "authorized"
        case .provisional: return "provisional"
        case .ephemeral: return "ephemeral"
        @unknown default: return "unknown"
        }
    }

    private static func sanitizeAnyHashableDictionary(_ input: [AnyHashable: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in input {
            let strKey = String(describing: key)
            if let sanitizedValue = sanitizeJSONValue(value) {
                out[strKey] = sanitizedValue
            }
        }
        return out
    }

    private static func sanitizeJSONDictionary(_ input: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in input {
            if let sanitizedValue = sanitizeJSONValue(value) {
                out[key] = sanitizedValue
            }
        }
        return out
    }

    private static func sanitizeJSONValue(_ value: Any) -> Any? {
        switch value {
        case let v as String: return v
        case let v as Bool: return v
        case let v as Int: return v
        case let v as Double: return v.isFinite ? v : nil
        case let v as NSNumber: return v
        case let v as [String: Any]: return sanitizeJSONDictionary(v)
        case let v as [AnyHashable: Any]: return sanitizeAnyHashableDictionary(v)
        case let v as [Any]: return v.compactMap { sanitizeJSONValue($0) }
        default: return String(describing: value)
        }
    }
}
