// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation

#if canImport(ActivityKit)
import ActivityKit

/// 灵动岛与锁屏实况窗共享任务属性模型（主 App 与 WidgetExtension 共用）。
@available(iOS 16.2, *)
struct KaiwuTaskAttributes: ActivityAttributes {
    enum TaskStatus: String, Codable, Hashable {
        case running
        case approval
        case completed
        case failed
        case idle

        var displayLabel: String {
            switch self {
            case .running: return "执行中"
            case .approval: return "待审批"
            case .completed: return "已完成"
            case .failed: return "异常"
            case .idle: return "待命"
            }
        }

        var sfSymbolName: String {
            switch self {
            case .running: return "sparkles"
            case .approval: return "exclamationmark.shield.fill"
            case .completed: return "checkmark.circle.fill"
            case .failed: return "xmark.octagon.fill"
            case .idle: return "circle.grid.2x2"
            }
        }

        var isApprovalRequired: Bool {
            self == .approval
        }
    }

    struct ContentState: Codable, Hashable {
        var title: String
        var subtitle: String
        var progress: Double?
        var activeSubagents: Int
        var status: TaskStatus
        var accentHex: String?
        var updatedAt: Date

        init(
            title: String,
            subtitle: String,
            progress: Double? = nil,
            activeSubagents: Int = 0,
            status: TaskStatus = .running,
            accentHex: String? = nil,
            updatedAt: Date = Date()
        ) {
            self.title = title
            self.subtitle = subtitle
            if let progress {
                self.progress = min(max(progress, 0.0), 1.0)
            } else {
                self.progress = nil
            }
            self.activeSubagents = max(0, activeSubagents)
            self.status = status
            self.accentHex = accentHex
            self.updatedAt = updatedAt
        }
    }

    var taskId: String
    var sessionId: String?
    var startedAt: Date
}
#endif
