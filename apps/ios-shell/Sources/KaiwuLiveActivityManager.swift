// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// 统一管理开物灵动岛与锁屏实况窗（ActivityKit iOS 16.2+），并同步刷新桌面/锁屏小组件快照。
final class KaiwuLiveActivityManager {
    static let shared = KaiwuLiveActivityManager()

    private static let errorDomain = "com.wujilabs.kaiwu.liveActivity"
    private let lock = NSLock()
    private var taskActivityIds: [String: String] = [:]

    private init() {}

    // MARK: - Public API

    func start(params: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let taskId = Self.nonEmptyString(params["taskId"]) ?? UUID().uuidString.lowercased()
        let sessionId = Self.nonEmptyString(params["sessionId"])
        let title = Self.nonEmptyString(params["title"]) ?? "无极开物任务"
        let subtitle = (params["subtitle"] as? String) ?? ""
        let progress = Self.parseProgress(params["progress"])
        let activeSubagents = max(0, Self.parseInt(params["activeSubagents"]) ?? 0)
        let statusRaw = Self.nonEmptyString(params["status"]) ?? "running"
        let accentHex = Self.nonEmptyString(params["accentHex"])
        let staleAfterSeconds = Self.parseDouble(params["staleAfterSeconds"])
        let pendingApprovals = Self.parseInt(params["pendingApprovals"])

        syncWidgetSnapshot(
            title: title,
            subtitle: subtitle,
            status: statusRaw,
            progress: progress,
            activeSubagents: activeSubagents,
            pendingApprovals: pendingApprovals
        )

        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                completion(.failure(Self.makeError(
                    code: 403,
                    message: "系统未开启「实时活动」权限，请在 iOS 设置 → 无极开物 中允许实时活动"
                )))
                return
            }

            let status = KaiwuTaskAttributes.TaskStatus(rawValue: statusRaw) ?? .running
            let attributes = KaiwuTaskAttributes(
                taskId: taskId,
                sessionId: sessionId,
                startedAt: Date()
            )
            let state = KaiwuTaskAttributes.ContentState(
                title: title,
                subtitle: subtitle,
                progress: progress,
                activeSubagents: activeSubagents,
                status: status,
                accentHex: accentHex,
                updatedAt: Date()
            )
            let staleDate = staleAfterSeconds.map { Date().addingTimeInterval(max(30, $0)) }
            let content = ActivityContent(state: state, staleDate: staleDate)

            Task {
                // 若同 taskId 已有正在运行的实况窗，先就地更新避免重复堆叠。
                if let existing = self.findActivity(taskId: taskId, activityId: nil) {
                    await existing.update(content)
                    self.recordMapping(taskId: taskId, activityId: existing.id)
                    await MainActor.run {
                        completion(.success([
                            "started": true,
                            "reused": true,
                            "taskId": taskId,
                            "activityId": existing.id,
                            "status": status.rawValue,
                        ]))
                    }
                    return
                }

                do {
                    let activity = try Activity<KaiwuTaskAttributes>.request(
                        attributes: attributes,
                        content: content,
                        pushType: nil
                    )
                    self.recordMapping(taskId: taskId, activityId: activity.id)
                    await MainActor.run {
                        completion(.success([
                            "started": true,
                            "reused": false,
                            "taskId": taskId,
                            "activityId": activity.id,
                            "status": status.rawValue,
                        ]))
                    }
                } catch {
                    await MainActor.run {
                        completion(.failure(error))
                    }
                }
            }
            return
        }
        #endif

        completion(.failure(Self.makeError(code: 501, message: "当前系统版本不支持实时活动（需要 iOS 16.2 及以上）")))
    }

    func update(params: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let taskId = Self.nonEmptyString(params["taskId"])
        let activityId = Self.nonEmptyString(params["activityId"])
        let title = Self.nonEmptyString(params["title"])
        let subtitle = params["subtitle"] as? String
        let progress = Self.parseProgress(params["progress"])
        let hasExplicitProgress = params.keys.contains("progress")
        let activeSubagents = Self.parseInt(params["activeSubagents"])
        let statusRaw = Self.nonEmptyString(params["status"])
        let accentHex = Self.nonEmptyString(params["accentHex"])
        let staleAfterSeconds = Self.parseDouble(params["staleAfterSeconds"])
        let pendingApprovals = Self.parseInt(params["pendingApprovals"])

        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            Task {
                guard let activity = self.findActivity(taskId: taskId, activityId: activityId) else {
                    await MainActor.run {
                        completion(.failure(Self.makeError(code: 404, message: "未找到对应的活跃实况窗")))
                    }
                    return
                }

                let prev = activity.content.state
                let nextTitle = title ?? prev.title
                let nextSubtitle = subtitle ?? prev.subtitle
                let nextProgress: Double? = hasExplicitProgress ? progress : prev.progress
                let nextSubagents = max(0, activeSubagents ?? prev.activeSubagents)
                let nextStatus = statusRaw.flatMap(KaiwuTaskAttributes.TaskStatus.init(rawValue:)) ?? prev.status
                let nextAccent = accentHex ?? prev.accentHex

                let nextState = KaiwuTaskAttributes.ContentState(
                    title: nextTitle,
                    subtitle: nextSubtitle,
                    progress: nextProgress,
                    activeSubagents: nextSubagents,
                    status: nextStatus,
                    accentHex: nextAccent,
                    updatedAt: Date()
                )
                let staleDate = staleAfterSeconds.map { Date().addingTimeInterval(max(30, $0)) }
                let content = ActivityContent(state: nextState, staleDate: staleDate)
                await activity.update(content)

                self.syncWidgetSnapshot(
                    title: nextTitle,
                    subtitle: nextSubtitle,
                    status: nextStatus.rawValue,
                    progress: nextProgress,
                    activeSubagents: nextSubagents,
                    pendingApprovals: pendingApprovals
                )

                await MainActor.run {
                    completion(.success([
                        "updated": true,
                        "taskId": activity.attributes.taskId,
                        "activityId": activity.id,
                        "status": nextStatus.rawValue,
                    ]))
                }
            }
            return
        }
        #endif

        completion(.failure(Self.makeError(code: 501, message: "当前系统版本不支持实时活动（需要 iOS 16.2 及以上）")))
    }

    func end(params: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let taskId = Self.nonEmptyString(params["taskId"])
        let activityId = Self.nonEmptyString(params["activityId"])
        let endAll = (params["all"] as? Bool) ?? false
        let finalTitle = Self.nonEmptyString(params["title"])
        let finalSubtitle = params["subtitle"] as? String
        let finalStatusRaw = Self.nonEmptyString(params["status"]) ?? "completed"
        let dismissalMode = Self.nonEmptyString(params["dismissalPolicy"]) ?? "default"
        let dismissAfterSeconds = Self.parseDouble(params["dismissAfterSeconds"]) ?? 10.0

        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            Task {
                let targets: [Activity<KaiwuTaskAttributes>]
                if endAll {
                    targets = Activity<KaiwuTaskAttributes>.activities
                } else if let single = self.findActivity(taskId: taskId, activityId: activityId) {
                    targets = [single]
                } else {
                    targets = []
                }

                let policy: ActivityUIDismissalPolicy
                switch dismissalMode {
                case "immediate":
                    policy = .immediate
                case "after":
                    policy = .after(Date().addingTimeInterval(max(1, dismissAfterSeconds)))
                default:
                    policy = .default
                }

                let finalStatus = KaiwuTaskAttributes.TaskStatus(rawValue: finalStatusRaw) ?? .completed
                var endedIds: [String] = []
                for activity in targets {
                    let prev = activity.content.state
                    let finalState = KaiwuTaskAttributes.ContentState(
                        title: finalTitle ?? prev.title,
                        subtitle: finalSubtitle ?? prev.subtitle,
                        progress: finalStatus == .completed ? 1.0 : prev.progress,
                        activeSubagents: 0,
                        status: finalStatus,
                        accentHex: prev.accentHex,
                        updatedAt: Date()
                    )
                    await activity.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: policy)
                    self.removeMapping(taskId: activity.attributes.taskId)
                    endedIds.append(activity.id)
                }

                self.syncWidgetSnapshot(
                    title: finalTitle ?? "无极开物工作台",
                    subtitle: finalSubtitle ?? (finalStatus == .completed ? "最近任务已完成" : "轻点查看工作台"),
                    status: finalStatus.rawValue,
                    progress: finalStatus == .completed ? 1.0 : nil,
                    activeSubagents: 0,
                    pendingApprovals: 0
                )

                await MainActor.run {
                    completion(.success([
                        "ended": true,
                        "endedCount": endedIds.count,
                        "activityIds": endedIds,
                    ]))
                }
            }
            return
        }
        #endif

        completion(.failure(Self.makeError(code: 501, message: "当前系统版本不支持实时活动（需要 iOS 16.2 及以上）")))
    }

    // MARK: - Helpers

    #if canImport(ActivityKit)
    @available(iOS 16.2, *)
    private func findActivity(taskId: String?, activityId: String?) -> Activity<KaiwuTaskAttributes>? {
        let all = Activity<KaiwuTaskAttributes>.activities
        if let activityId, let hit = all.first(where: { $0.id == activityId }) {
            return hit
        }
        if let taskId {
            lock.lock()
            let mappedId = taskActivityIds[taskId]
            lock.unlock()
            if let mappedId, let hit = all.first(where: { $0.id == mappedId }) {
                return hit
            }
            if let hit = all.first(where: { $0.attributes.taskId == taskId }) {
                return hit
            }
        }
        if taskId == nil && activityId == nil {
            return all.first
        }
        return nil
    }
    #endif

    private func recordMapping(taskId: String, activityId: String) {
        lock.lock()
        taskActivityIds[taskId] = activityId
        lock.unlock()
    }

    private func removeMapping(taskId: String) {
        lock.lock()
        taskActivityIds.removeValue(forKey: taskId)
        lock.unlock()
    }

    private func syncWidgetSnapshot(
        title: String,
        subtitle: String,
        status: String,
        progress: Double?,
        activeSubagents: Int,
        pendingApprovals: Int?
    ) {
        var current = KaiwuSharedSnapshotStore.load()
        current.taskTitle = title
        current.taskSubtitle = subtitle
        current.status = status
        current.progress = progress
        current.activeSubagents = activeSubagents
        if let pendingApprovals {
            current.pendingApprovals = max(0, pendingApprovals)
        } else if status == "approval" {
            current.pendingApprovals = max(1, current.pendingApprovals)
        } else if status == "completed" || status == "idle" {
            current.pendingApprovals = 0
        }
        current.updatedAtEpochMs = Int64(Date().timeIntervalSince1970 * 1000)
        KaiwuSharedSnapshotStore.save(current)

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private static func nonEmptyString(_ raw: Any?) -> String? {
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseDouble(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func parseInt(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func parseProgress(_ raw: Any?) -> Double? {
        guard let value = parseDouble(raw), value.isFinite else { return nil }
        if value > 1.0 && value <= 100.0 {
            return value / 100.0
        }
        return min(max(value, 0.0), 1.0)
    }

    private static func makeError(code: Int, message: String) -> NSError {
        NSError(domain: errorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
