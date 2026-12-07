// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import SwiftUI
import WidgetKit

@main
struct KaiwuWidgetBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        KaiwuQuickStatusWidget()
        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            KaiwuLiveActivityWidget()
        }
        #endif
    }
}

// MARK: - Home Screen & Lock Screen Quick Status Widget

struct KaiwuQuickEntry: TimelineEntry {
    let date: Date
    let snapshot: KaiwuWorkspaceSnapshot
}

struct KaiwuQuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> KaiwuQuickEntry {
        KaiwuQuickEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (KaiwuQuickEntry) -> Void) {
        completion(KaiwuQuickEntry(date: Date(), snapshot: KaiwuSharedSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KaiwuQuickEntry>) -> Void) {
        let now = Date()
        let entry = KaiwuQuickEntry(date: now, snapshot: KaiwuSharedSnapshotStore.load())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct KaiwuQuickStatusWidget: Widget {
    static let kind = "com.wujilabs.kaiwu.quickStatus"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: KaiwuQuickProvider()) { entry in
            KaiwuQuickWidgetView(entry: entry)
        }
        .configurationDisplayName("无极开物快捷台")
        .description("实时查看工作台进展、子代理数与待审批状态，一键直达语音派活或审批中心。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryInline,
        ])
    }
}

private struct KaiwuQuickWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: KaiwuQuickEntry

    private static let obsidian = Color(red: 0.04, green: 0.045, blue: 0.065)
    private static let surface = Color(red: 0.10, green: 0.11, blue: 0.15)
    private static let ember = Color(red: 1.0, green: 0.353, blue: 0.149)
    private static let amber = Color(red: 1.0, green: 0.68, blue: 0.12)
    private static let emerald = Color(red: 0.19, green: 0.82, blue: 0.45)

    private var accentColor: Color {
        switch entry.snapshot.status {
        case "approval": return Self.amber
        case "completed": return Self.emerald
        case "failed": return Color(red: 1.0, green: 0.27, blue: 0.23)
        default: return Self.ember
        }
    }

    private var statusBadgeText: String {
        switch entry.snapshot.status {
        case "running": return "执行中"
        case "approval": return "待审批"
        case "completed": return "已完成"
        case "failed": return "异常"
        default: return "就绪"
        }
    }

    var body: some View {
        switch family {
        case .systemSmall:
            smallView
                .widgetURL(entry.snapshot.pendingApprovals > 0 ? KaiwuDeepLink.pendingApprovals : KaiwuDeepLink.openWorkspace)
                .kaiwuWidgetBackground { Self.obsidian }
        case .systemMedium:
            mediumView
                .kaiwuWidgetBackground { Self.obsidian }
        case .accessoryRectangular:
            accessoryRectangularView
                .widgetURL(entry.snapshot.pendingApprovals > 0 ? KaiwuDeepLink.pendingApprovals : KaiwuDeepLink.voiceDispatch)
                .kaiwuWidgetBackground { Color.clear }
        case .accessoryCircular:
            accessoryCircularView
                .widgetURL(entry.snapshot.pendingApprovals > 0 ? KaiwuDeepLink.pendingApprovals : KaiwuDeepLink.voiceDispatch)
                .kaiwuWidgetBackground { Color.clear }
        case .accessoryInline:
            accessoryInlineView
                .widgetURL(KaiwuDeepLink.openWorkspace)
                .kaiwuWidgetBackground { Color.clear }
        default:
            smallView
                .kaiwuWidgetBackground { Self.obsidian }
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 7, height: 7)
                    Text("无极开物")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.88))
                }
                Spacer()
                Text(statusBadgeText)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(accentColor)
            }

            Spacer(minLength: 2)

            Text(entry.snapshot.taskTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(2)

            Text(entry.snapshot.taskSubtitle)
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(2)

            Spacer(minLength: 2)

            HStack {
                Label("\(entry.snapshot.activeSubagents)", systemImage: "cpu")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.7))
                Spacer()
                if entry.snapshot.pendingApprovals > 0 {
                    Text("审批 \(entry.snapshot.pendingApprovals)")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundColor(Self.amber)
                }
            }
        }
        .padding(14)
    }

    private var mediumView: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 7, height: 7)
                    Text("无极开物 · \(statusBadgeText)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accentColor)
                }

                Text(entry.snapshot.taskTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(entry.snapshot.taskSubtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.68))
                    .lineLimit(2)

                Spacer(minLength: 2)

                if let progress = entry.snapshot.progress {
                    ProgressView(value: progress)
                        .tint(accentColor)
                }

                HStack(spacing: 10) {
                    Label("子代理 \(entry.snapshot.activeSubagents)", systemImage: "cpu")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundColor(.white.opacity(0.68))
                    if entry.snapshot.pendingApprovals > 0 {
                        Label("待审批 \(entry.snapshot.pendingApprovals)", systemImage: "exclamationmark.shield.fill")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundColor(Self.amber)
                    }
                }
            }

            VStack(spacing: 8) {
                Link(destination: KaiwuDeepLink.voiceDispatch) {
                    VStack(spacing: 4) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text("语音派活")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Self.ember)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Link(destination: KaiwuDeepLink.pendingApprovals) {
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(entry.snapshot.pendingApprovals > 0 ? "审批(\(entry.snapshot.pendingApprovals))" : "待审批")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(entry.snapshot.pendingApprovals > 0 ? Self.amber : .white.opacity(0.88))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Self.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .frame(width: 84)
        }
        .padding(14)
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: entry.snapshot.pendingApprovals > 0 ? "exclamationmark.shield.fill" : "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                Text("无极开物 · \(statusBadgeText)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            Text(entry.snapshot.taskTitle)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            if let progress = entry.snapshot.progress {
                ProgressView(value: progress)
            } else {
                Text(entry.snapshot.pendingApprovals > 0
                     ? "待审批 \(entry.snapshot.pendingApprovals) 项 · 子代理 \(entry.snapshot.activeSubagents)"
                     : "轻点语音派活 · 子代理 \(entry.snapshot.activeSubagents)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var accessoryCircularView: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.primary.opacity(0.28), lineWidth: 2)
            VStack(spacing: 2) {
                Image(systemName: entry.snapshot.pendingApprovals > 0 ? "exclamationmark.shield.fill" : "mic.fill")
                    .font(.system(size: 16, weight: .semibold))
                if entry.snapshot.pendingApprovals > 0 {
                    Text("\(entry.snapshot.pendingApprovals)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                } else {
                    Text("开物")
                        .font(.system(size: 9.5, weight: .semibold))
                }
            }
        }
    }

    private var accessoryInlineView: some View {
        if entry.snapshot.pendingApprovals > 0 {
            Label("开物 · 待审批 \(entry.snapshot.pendingApprovals)", systemImage: "exclamationmark.shield.fill")
        } else {
            Label("开物 · \(statusBadgeText)", systemImage: "sparkles")
        }
    }
}

private extension View {
    @ViewBuilder
    func kaiwuWidgetBackground<Background: View>(@ViewBuilder _ content: () -> Background) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) {
                content()
            }
        } else {
            self.background(content())
        }
    }
}
