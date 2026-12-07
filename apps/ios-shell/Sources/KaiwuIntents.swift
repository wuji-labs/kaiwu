// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation

/// App Intents 到主工作台视图控制器的轻量解耦通道（兼容冷启动暂存与热启动即时派发）。
final class KaiwuIntentBridge {
    static let shared = KaiwuIntentBridge()
    static let actionNotification = Notification.Name("com.wujilabs.kaiwu.intentAction")

    private let lock = NSLock()
    private var pendingPayload: [String: Any]?

    private init() {}

    func dispatch(action: String, extra: [String: Any] = [:]) {
        var payload = extra
        payload["action"] = action
        payload["timestamp"] = Int64(Date().timeIntervalSince1970 * 1000)

        lock.lock()
        pendingPayload = payload
        lock.unlock()

        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.actionNotification, object: nil, userInfo: payload)
        }
    }

    func consumePending() -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        let value = pendingPayload
        pendingPayload = nil
        return value
    }
}

#if canImport(AppIntents)
import AppIntents

@available(iOS 16.0, *)
struct OpenKaiwuIntent: AppIntent {
    static var title: LocalizedStringResource = "打开开物"
    static var description: IntentDescription? = IntentDescription("快速打开无极开物专属工作台。")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        KaiwuIntentBridge.shared.dispatch(action: "open")
        return .result(dialog: "正在打开无极开物工作台。")
    }
}

@available(iOS 16.0, *)
struct VoiceDispatchKaiwuIntent: AppIntent {
    static var title: LocalizedStringResource = "开物语音派活"
    static var description: IntentDescription? = IntentDescription("立即唤起无极开物语音派活入口，或直接携带指令进入对话。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "任务指令")
    var prompt: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var extra: [String: Any] = [:]
        if let prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            extra["prompt"] = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        KaiwuIntentBridge.shared.dispatch(action: "voice_dispatch", extra: extra)
        if let spoken = extra["prompt"] as? String {
            return .result(dialog: "已向无极开物派发语音指令：\(spoken)")
        }
        return .result(dialog: "已唤起无极开物语音派活。")
    }
}

@available(iOS 16.0, *)
struct ViewPendingApprovalsKaiwuIntent: AppIntent {
    static var title: LocalizedStringResource = "查看待审批"
    static var description: IntentDescription? = IntentDescription("打开无极开物并直达当前待审批任务队列。")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = KaiwuSharedSnapshotStore.load()
        KaiwuIntentBridge.shared.dispatch(
            action: "view_approvals",
            extra: ["pendingApprovals": snapshot.pendingApprovals]
        )
        if snapshot.pendingApprovals > 0 {
            return .result(dialog: "当前有 \(snapshot.pendingApprovals) 项待审批操作，正在为您打开。")
        }
        return .result(dialog: "正在为您打开无极开物审批中心。")
    }
}

@available(iOS 16.0, *)
struct KaiwuAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        return [
            AppShortcut(
                intent: OpenKaiwuIntent(),
                phrases: [
                    "打开 \(.applicationName)",
                    "启动 \(.applicationName)",
                    "进入 \(.applicationName) 工作台",
                ]
            ),
            AppShortcut(
                intent: VoiceDispatchKaiwuIntent(),
                phrases: [
                    "用 \(.applicationName) 语音派活",
                    "\(.applicationName) 语音派活",
                    "给 \(.applicationName) 派活",
                ]
            ),
            AppShortcut(
                intent: ViewPendingApprovalsKaiwuIntent(),
                phrases: [
                    "查看 \(.applicationName) 待审批",
                    "\(.applicationName) 待审批",
                    "在 \(.applicationName) 审批任务",
                ]
            ),
        ]
    }
}
#endif
